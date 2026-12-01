// http_client.ms — what the API maps share: one HTTP request path, one set of parameter checks, and
// the cli library's declarations.
//
//   1. Transport        query strings, curl, the HTTP status, JSON
//   2. Parameters       names, types, ranges, required fields, one validator
//   3. Arguments        the cli library's declarations, and the split into options and words
//
// geocode.maps.co's three endpoints, Open-Meteo's twenty-three and ipwho.is's one are documents in
// services/geocode.grfon, services/openmeteo.grfon and services/ipwhois.grfon, read by
// src/services/loader.ms. A map cannot import this file - this interpreter discards the imports of an imported module - so a
// host imports both and hands the map this module's map, which it calls through: api.validate,
// api.get. The endpoint tables are still the whole surface of each service; validate passes a
// name a table does not list through untouched, for the parts the services extend without
// notice.
//
// The services answer with JSON by default, and every request returns the same map:
//
//   {"ok": 1, "status": 200, "body": "...", "json": {...}, "url": "...", "error": null}
//
// A refused request is ok: 0 with the HTTP status and, when the service sent one, its own
// "reason".


import "json"
import "stringUtil"


// ══ 1. Transport ════════════════════════════════════════════════════════════

defaultTimeout = 60
statusMarker = "__http_status__"
quoteMark = char(34)
newline = char(10)
quote = function(text)
	"Puts a pair of double quotes around text, so a shell reads it as one word."
	return quoteMark + text + quoteMark
end function


queryString = function(params)
	"Encodes an ordered parameter map as a query string. A list joins with commas."
	parts = []
	for kv in params
		value = kv.value
		if value == null then continue
		if value isa list then
			if value.len == 0 then continue
			value = value.join(",")
		end if
		value = str(value)
		if value == "" then continue
		parts.push kv.key.urlEncode + "=" + value.urlEncode
	end for
	return parts.join("&")
end function


urlFor = function(base, params)
	"base with the parameters appended, using whichever of ? or & it already needs."
	text = queryString(params)
	if text == "" then return base
	if base.indexOf("?") == null then return base + "?" + text
	return base + "&" + text
end function


redactUrl = function(url, names=[])
	"url with the values of the named parameters replaced, so a key can be shown."
	if names.len == 0 then return url
	cut = url.indexOf("?")
	if cut == null then return url
	pairs = url[cut + 1:].split("&")
	for i in pairs.indexes
		equals = pairs[i].indexOf("=")
		if equals == null then continue
		if names.indexOf(pairs[i][:equals]) != null then
			pairs[i] = pairs[i][:equals] + "=REDACTED"
		end if
	end for
	return url[:cut + 1] + pairs.join("&")
end function


// The base64 alphabet, for the one header that is spelled in it: Basic authorization.
base64Digits = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"


utf8Bytes = function(text)
	"The UTF-8 bytes of a text, in order."
	bytes = []
	for c in text
		point = code(c)
		if point < 128 then
			bytes.push point
		else if point < 2048 then
			bytes = bytes + [192 + floor(point / 64), 128 + point % 64]
		else if point < 65536 then
			bytes = bytes + [224 + floor(point / 4096), 128 + floor(point / 64) % 64, 128 + point % 64]
		else
			bytes = bytes + [240 + floor(point / 262144), 128 + floor(point / 4096) % 64,
				128 + floor(point / 64) % 64, 128 + point % 64]
		end if
	end for
	return bytes
end function


base64 = function(text)
	"The text's UTF-8 bytes in base64, padded with = as RFC 4648 writes it."
	bytes = utf8Bytes(text)
	out = []
	i = 0
	while i < bytes.len
		left = bytes.len - i
		b0 = bytes[i]
		b1 = 0
		b2 = 0
		if left > 1 then b1 = bytes[i + 1]
		if left > 2 then b2 = bytes[i + 2]
		triple = b0 * 65536 + b1 * 256 + b2
		out.push base64Digits[floor(triple / 262144) % 64]
		out.push base64Digits[floor(triple / 4096) % 64]
		third = "="
		if left > 1 then third = base64Digits[floor(triple / 64) % 64]
		fourth = "="
		if left > 2 then fourth = base64Digits[triple % 64]
		out.push third
		out.push fourth
		i = i + 3
	end while
	return out.join("")
end function


basicAuthorization = function(user, secret)
	"The Authorization header's value for HTTP Basic: the user and the secret, joined by a colon, in base64."
	return "Basic " + base64(user + ":" + secret)
end function


get = function(url, timeout=null, headers=null)
	"Runs one curl GET and answers ok, status, body, json, url and error. headers is a map of name to value, sent as they are."
	if timeout == null then timeout = defaultTimeout
	command = "curl -sS --max-time " + timeout
	// A header is one quoted word to the shell, so a value that would end the word early is refused
	// rather than sent as a different command.
	if headers != null then
		for kv in headers
			line = kv.key + ": " + kv.value
			if line.indexOf(quoteMark) != null or line.indexOf(newline) != null then
				result = failure("A header carries a quote or a line break, which curl cannot be sent.")
				result.url = url
				return result
			end if
			command = command + " -H " + quote(line)
		end for
	end if
	// curl writes the status after the body, marked so a body full of newlines is safe.
	command = command + " -w " + quote(newline + statusMarker + "%{http_code}") + " " + quote(url)
	reply = exec(command, timeout + 10)

	result = {"ok": 0, "status": null, "body": "", "json": null, "url": url, "error": null}
	if reply isa error then
		result.error = "Could not run curl: " + reply.message
		return result
	end if
	if reply.status != 0 then
		message = reply.errors.trim
		if message == "" then message = "no message from curl"
		result.error = "The request failed (curl exit " + reply.status + "): " + message
		return result
	end if

	output = reply.output
	body = output
	if output.indexOf(statusMarker) != null then
		parts = output.split(statusMarker)
		body = parts[:parts.len - 1].join(statusMarker)
		result.status = val(parts[parts.len - 1].trim)
	end if
	if body.len > 0 then
		if body[-1] == newline then body = body[:body.len - 1]
	end if
	result.body = body

	parsed = json.parse(body)
	if not (parsed isa error) then result.json = parsed

	if result.status == null then
		result.error = "The reply did not include an HTTP status."
		return result
	end if
	if result.status < 200 or result.status >= 300 then
		// Both services send {"error": true, "reason": "..."} for a refused request; the
		// rest of the body is a fallback for anything that is not their JSON.
		detail = ""
		if parsed isa map then
			if parsed.hasIndex("reason") then
				if parsed.reason isa string then detail = parsed.reason
			end if
			if detail == "" then
				if parsed.hasIndex("error") then
					if parsed.error isa string then detail = parsed.error
				end if
			end if
		end if
		if detail == "" then
			text = body.replace(char(13), "").trim
			if text != "" then detail = text[:200]
		end if
		message = "HTTP " + result.status
		if detail != "" then message = message + ": " + detail
		result.error = message
		return result
	end if

	result.ok = 1
	return result
end function


keyIn = function(options)
	"The caller's key, whichever spelling it was given under; null when none was."
	for candidate in ["apiKey", "api_key", "apikey"]
		if options.hasIndex(candidate) then
			value = options[candidate]
			if value != null then return value
		end if
	end for
	return null
end function


failure = function(message)
	"The map a request answers with when it never went out: nothing but the message."
	return {"ok": 0, "status": null, "body": "", "json": null, "url": "", "error": message}
end function


// ══ 2. Parameters ═══════════════════════════════════════════════════════════
// An endpoint is a map with "params", a list of parameter specs. A spec is a map with
// "name" and "type", and optionally "min", "max", "values", "required", "default",
// "allowNan" and "doc". The types are:
//
//   text         any string
//   int          a whole number, within min and max when given
//   number       any number, within min and max when given
//   enum         one of values
//   bool         true/false, 1/0, yes/no, on/off
//   coordinates  a number or a comma-separated list of numbers, each within min and max
//   csv          a comma-separated list, given as a string or as a list
//   date         yyyy-mm-dd
//   datetime     yyyy-mm-ddThh:mm
//
// validate() turns a caller's options map into the parameters to send, in the order the
// caller gave them, and says what is wrong with the ones it cannot use. A name the table
// does not list is passed through untouched, because both services promise to add optional
// parameters and a layer that dropped one would quietly hide it.

// Options that belong to this layer or the programs, not to the remote API.
reservedKeys = ["apikey", "customer"]


normalKey = function(key)
	"Parameter names compare without dashes, underscores or case."
	return str(key).replace("_", "").replace("-", "").lower
end function


matchParam = function(spec, key)
	"The parameter spec a caller's name refers to, or null when the table has no such name."
	normal = normalKey(key)
	if not spec.hasIndex("params") then return null
	for paramSpec in spec.params
		if normalKey(paramSpec.name) == normal then return paramSpec
	end for
	return null
end function


rangeProblem = function(paramSpec, number)
	"null when the number is inside the spec's range, otherwise what is wrong."
	if paramSpec.hasIndex("min") then
		if number < paramSpec.min then return "must be at least " + paramSpec.min
	end if
	if paramSpec.hasIndex("max") then
		if number > paramSpec.max then return "must be at most " + paramSpec.max
	end if
	return null
end function


isDate = function(text)
	"True for yyyy-mm-dd."
	if text.len != 10 then return false
	if text[4] != "-" or text[7] != "-" then return false
	for i in [0, 1, 2, 3, 5, 6, 8, 9]
		if "0123456789".indexOf(text[i]) == null then return false
	end for
	return true
end function


isHour = function(text)
	"True for yyyy-mm-ddThh:mm."
	if text.len != 16 then return false
	if text[4] != "-" or text[7] != "-" then return false
	if text[10] != "T" and text[10] != " " then return false
	if text[13] != ":" then return false
	for i in [0, 1, 2, 3, 5, 6, 8, 9, 11, 12, 14, 15]
		if "0123456789".indexOf(text[i]) == null then return false
	end for
	return true
end function


coerce = function(paramSpec, value)
	"One value checked against one spec: {ok, value} or {ok: 0, problem}."
	kind = paramSpec.type

	if kind == "bool" then
		if value isa number then
			if value == 0 then return {"ok": 1, "value": "false"}
			return {"ok": 1, "value": "true"}
		end if
		text = str(value).lower
		if ["1", "true", "yes", "on"].indexOf(text) != null then return {"ok": 1, "value": "true"}
		if ["0", "false", "no", "off"].indexOf(text) != null then return {"ok": 1, "value": "false"}
		return {"ok": 0, "problem": "must be true or false"}
	end if

	if kind == "int" or kind == "number" then
		text = str(value).trim
		// A number the table lets nan stand in for, such as a panel tilt, keeps the word.
		if text.lower == "nan" and paramSpec.hasIndex("allowNan") then return {"ok": 1, "value": "nan"}
		if not text.isNumeric then
			if kind == "int" then return {"ok": 0, "problem": "must be a whole number"}
			return {"ok": 0, "problem": "must be a number"}
		end if
		number = val(text)
		if kind == "int" then
			if floor(number) != number then return {"ok": 0, "problem": "must be a whole number"}
		end if
		problem = rangeProblem(paramSpec, number)
		if problem != null then return {"ok": 0, "problem": problem}
		return {"ok": 1, "value": str(number)}
	end if

	if kind == "enum" then
		text = str(value)
		if paramSpec.values.indexOf(text) == null then
			return {"ok": 0, "problem": "must be one of " + paramSpec.values.join(", ")}
		end if
		return {"ok": 1, "value": text}
	end if

	if kind == "coordinates" or kind == "csv" then
		items = value
		if not (value isa list) then items = str(value).split(",")
		if items.len == 0 then return {"ok": 0, "problem": "must not be empty"}
		clean = []
		for item in items
			text = str(item).trim
			if kind == "csv" then
				if text == "" then return {"ok": 0, "problem": "must not contain an empty value"}
				clean.push text
			else
				// A list option gives one value per occurrence, and each may still be a
				// comma-separated run, so both spellings of several coordinates arrive here.
				for part in text.split(",")
					part = part.trim
					if part == "" then
						return {"ok": 0, "problem": "must not contain an empty value"}
					end if
					if part.lower == "nan" and paramSpec.hasIndex("allowNan") then
						clean.push "nan"
						continue
					end if
					if not part.isNumeric then
						return {"ok": 0, "problem": "must be a number or a comma-separated list of numbers"}
					end if
					number = val(part)
					problem = rangeProblem(paramSpec, number)
					if problem != null then return {"ok": 0, "problem": problem}
					clean.push str(number)
				end for
			end if
		end for
		return {"ok": 1, "value": clean.join(",")}
	end if

	if kind == "date" then
		text = str(value).trim
		if not isDate(text) then return {"ok": 0, "problem": "must be a date like 2026-11-21"}
		return {"ok": 1, "value": text}
	end if

	if kind == "datetime" then
		text = str(value).trim
		if not isHour(text) then return {"ok": 0, "problem": "must be a date and hour like 2026-11-21T12:00"}
		return {"ok": 1, "value": text}
	end if

	// text, and any type a table names that this file does not know: sent as it came.
	text = str(value)
	if text == "" then return {"ok": 0, "problem": "must not be empty"}
	return {"ok": 1, "value": text}
end function


validate = function(spec, options={})
	"{ok, params, problems}: options checked against the endpoint's parameter specs."
	sent = {}
	problems = []
	found = {}

	for kv in options
		normal = normalKey(kv.key)
		if reservedKeys.indexOf(normal) != null then continue
		paramSpec = matchParam(spec, kv.key)
		if paramSpec == null then
			if kv.value != null then sent[kv.key] = kv.value
			continue
		end if
		if kv.value == null then continue
		// Provided, even if it turns out to be wrong: one complaint is enough.
		found[paramSpec.name] = 1
		checked = coerce(paramSpec, kv.value)
		if not checked.ok then
			problems.push paramSpec.name + " " + checked.problem
			continue
		end if
		if sent.hasIndex(paramSpec.name) then
			// The same parameter twice is how several values are given on a command line.
			sent[paramSpec.name] = str(sent[paramSpec.name]) + "," + str(checked.value)
		else
			sent[paramSpec.name] = checked.value
		end if
	end for

	// An endpoint that takes no parameters - Jira's /myself, which answers for the account asking -
	// declares none, and requires none.
	specs = []
	if spec.hasIndex("params") then specs = spec.params
	for paramSpec in specs
		if paramSpec.hasIndex("required") then
			if paramSpec.required then
				if not found.hasIndex(paramSpec.name) then
					problems.push paramSpec.name + " is required"
				end if
			end if
		end if
	end for

	return {"ok": problems.len == 0, "params": sent, "problems": problems}
end function


// ══ 3. Arguments ════════════════════════════════════════════════════════════════
// The command line is the cli library's. What is left here is the seam a host needs: one
// parameter surface from several tables, and the split between the options the library parses
// and the bare words a host reads itself, such as a query or a place. The library still
// generates --help and --version and names the mistake; validate still refuses a value the
// table cannot use before a request is made.


// ── One table from several ──────────────────────────────────────────────────

unionSpec = function(specs)
	"One parameter list holding every name the given tables name, once, in order."
	merged = {"params": []}
	for spec in specs
		for paramSpec in spec.params
			if matchParam(merged, paramSpec.name) == null then merged.params.push paramSpec
		end for
	end for
	return merged
end function


// ── Options and words ──────────────────────────────────────────────────────
// The library reads options and refuses anything else, while a host may also take words: a
// query, a place, an endpoint. The split happens before the library
// sees the arguments, so only the sorting is here; the library still rejoins the arguments
// the shell splits at a quote (normalizeArgs), answers which spelling means which option
// (aliasTable), and is told apart from a word by the one test below.

startsOption = function(token)
	"True for a token that can only be an option here, so a value is never swallowed."
	// A negative number such as reverse's -33.9 stays a word; the library would call it an
	// unknown option, and it is not this split's place to complain.
	if token[:2] == "--" then return true
	return token == "-h" or token == "-v"
end function


canonicalOption = function(token)
	"An option with its underscores spelled as dashes; a value after = is left alone."
	equals = token.indexOf("=")
	if equals == null then return token.replace("_", "-")
	return token[:equals].replace("_", "-") + token[equals:]
end function


booleanNames = function(spec)
	"The parameter names whose table entry takes true or false."
	names = []
	if spec == null then return names
	for paramSpec in spec.params
		if paramSpec.type == "bool" then names.push normalKey(paramSpec.name)
	end for
	return names
end function


splitArguments = function(cli, shellArgs, cmd, spec=null)
	"Options for cli.parse, and the bare words a program reads itself."
	tokens = cli.normalizeArgs(shellArgs)
	byAlias = cli.aliasTable(cmd)
	booleans = booleanNames(spec)
	options = []
	words = []
	index = 0
	while index < tokens.len
		index = takeArgument(tokens, index, byAlias, booleans, options, words)
	end while
	return {"options": options, "words": words}
end function


takeArgument = function(tokens, index, byAlias, booleans, options, words)
	"Sorts one argument, with the value it needs, into options or words: the next index."
	token = tokens[index]
	if not startsOption(token) then
		words.push token
		return index + 1
	end if
	// --no-name is how a false boolean is spelled; the library only knows --name.
	if token[:5] == "--no-" then
		name = canonicalOption("--" + token[5:])
		if booleans.indexOf(normalKey(name)) != null then
			options.push name
			options.push "false"
			return index + 1
		end if
	end if
	name = canonicalOption(token)
	options.push name
	if token.indexOf("=") != null then return index + 1
	if not byAlias.hasIndex(name) then return index + 1
	if byAlias[name].type == "flag" then return index + 1
	if index + 1 < tokens.len then
		if not startsOption(tokens[index + 1]) then
			options.push tokens[index + 1]
			return index + 2
		end if
	end if
	// A boolean with nothing after it means true; anything else is the library's to refuse.
	if booleans.indexOf(normalKey(name)) != null then options.push "true"
	return index + 1
end function


apiOptions = function(values, switches=[])
	"Only the values that were given: the library fills in a default for every option."
	options = {}
	for kv in values
		if switches.indexOf(kv.key) != null then continue
		if kv.value == null then continue
		if kv.value isa list then
			if kv.value.len == 0 then continue
		end if
		options[kv.key] = kv.value
	end for
	return options
end function
