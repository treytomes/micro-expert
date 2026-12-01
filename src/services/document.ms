// document.ms — a provider declaration as a file: GRFON text in, the map declared.ms reads out.
//
// A declaration is data, and src/services/declared.ms is what it means. This module is only how
// that data gets to and from a file, with the four things a document adds over a plain map:
//
//   groups: {name: {params|facts|once|series|provides|reply|endpoint|takes}}  a fragment, named
//   @name                    wherever a fragment belongs                     used as it is
//   {use: @name; ...}        in a reply or an endpoint                       used with changes
//   takes: {a; b}            with @name(x, y) at the reference               a group with arguments
//
// and the one thing a document has that a map does not: GRFON cannot say that a lone value is a
// list of one. `lists` below is the whole answer to that, and the only place the program keeps it.
//
//   import "services/document"
//   document = globals["services/document"]
//
//   decl  = document.resolve(document.read(file.loadRaw("geocode.grfon")))
//   again = document.resolve(document.read(document.text(decl)))
//
// read gives the document's data, resolve the declaration or the reason it is not one, and text
// the document again with every value escaped so that it reads back as itself: a colon stays a
// colon, a term that starts with @ stays a term, and a semicolon stays inside its value.
//
// What a document may hold is the schema below: every clause, at every level, the parts that are
// lists, and the values a parameter, a series kind or a reply mode may name. resolve() reads a
// document against it, so a misspelt clause is an error naming the level it was found at rather
// than a field nobody reads. describe() prints the same tables as Markdown, and
// docs/provider-schema.md is that page.

import "grfon"

backslash = char(92)
newline = char(10)

// ── The schema: what a document may hold, and which parts are lists ─────────

// Every map a document may write, and the clauses it may hold in it, alphabetically so a reader
// can find one. `use` is a clause of the file and is gone by the time an endpoint or a reply is
// checked: the reader splices the group it names first.
keys = {
	"declaration": ["auth", "base", "endpoints", "groups", "keyEnv", "rules", "schema", "service"],
	"group": ["endpoint", "facts", "once", "params", "provides", "reply", "series", "takes"],
	"endpoint": ["auth", "base", "boolAs", "key", "keyEnv", "method", "params", "path", "provides",
		"redact", "reply", "use"],
	"auth": ["scheme", "secret", "user"],
	"reply": ["confirm", "coordinates", "each", "eachMode", "facts", "label", "once", "refuse",
		"request", "require", "series", "subject", "use"],
	"refuse": ["is", "message", "present", "when"],
	"subject": ["from", "join", "kind", "name"],
	"label": ["also", "name"],
	"series": ["kind", "path", "variables"],
	"each": ["as", "path"],
	"provides": ["about", "fact", "from", "request", "timeout"],
	"param": ["allowNan", "default", "doc", "max", "min", "name", "required", "type", "values"],
	"annotation": ["at", "confidence"],
	"span": ["or", "span"],
	"term": ["from", "kind"],
}

// What each level is, for a message and for describe().
what = {
	"declaration": "the document itself",
	"group": "one entry in `groups:`",
	"endpoint": "one entry in `endpoints:`",
	"auth": "a document's or an endpoint's `auth:`",
	"reply": "an endpoint's `reply:`",
	"refuse": "a reply's `refuse:`",
	"subject": "a reply's `subject:`",
	"label": "a reply's `label:`",
	"series": "one entry in a reply's `series:`",
	"each": "a reply's `each:` written as a map",
	"provides": "one entry in an endpoint's `provides:`",
	"param": "one entry in an endpoint's `params:`",
	"annotation": "the fourth part of a fact line",
	"span": "an annotation's `at:` written as a map",
	"term": "a fact line's subject or value written as a map",
}

// The parts that are lists, by the thing holding them. GRFON cannot say that a lone value is a
// list of one, so a document writes `{city}` for either and the reader wraps what it finds; a
// level that is not here holds no list part. A provides entry's `from` is a list too, of the
// predicates that may fill one field, and src/providers.ms wraps it where it reads it.
lists = {
	"declaration": ["rules", "schema"],
	"group": ["takes"],
	"endpoint": ["params", "provides", "redact"],
	"reply": ["coordinates", "facts", "once", "require", "request", "series"],
	"subject": ["from"],
	"label": ["also", "name"],
	"series": ["variables"],
	"provides": ["fact"],
	"term": ["from"],
}

// What a parameter's type may be, and the sentence a refusal says them in.
paramTypes = ["text", "int", "number", "enum", "bool", "coordinates", "csv", "date", "datetime"]
paramTypesText = "text, int, number, enum, bool, coordinates, csv, date or datetime"

// What one table of a reply is: the kind of instant each row covers.
seriesKinds = ["instant", "hour", "minutely", "day", "week", "month"]
seriesKindsText = "instant, hour, minutely, day, week or month"

// What the entries of a reply are: one object, a list of them, or lists read by index.
replyModes = ["object", "objects", "array"]
replyModesText = "object, objects or array"

// ── Reading one value as what the document says it is ───────────────────────

unknown = function(value, level, whatItIs)
	"The first clause outside its level, as a refusal, or null when every clause is one."
	if not (value isa map) then return err(whatItIs + " is a map")
	for key in value.indexes
		if keys[level].indexOf(key) == null then return err(whatItIs + " has no " + key)
	end for
	return null
end function


asList = function(value)
	"A value where a list belongs: itself, an empty map as the empty list, anything else as one."
	if value isa list then return value
	if value isa map and value.len == 0 then return []
	return [value]
end function


trimmed = function(text)
	"Text without the spaces either end. GRFON keeps them, an argument list has none to spare."
	while text.len > 0 and text[:1] == " "
		text = text[1:]
	end while
	while text.len > 0 and text[-1:] == " "
		text = text[:-1]
	end while
	return text
end function

numberText = function(text)
	"Whether an argument's own spelling makes it a number: 16 does, temperature_2m does not."
	if text.len == 0 then return false
	digits = 0
	point = false
	for i in range(0, text.len - 1)
		ch = text[i]
		if ch >= "0" and ch <= "9" then
			digits = digits + 1
			continue
		end if
		if i == 0 and ch == "-" then continue
		if ch == "." and not point then
			point = true
			continue
		end if
		return false
	end for
	return digits > 0
end function

callOf = function(value)
	"The group a value names and its arguments, or null when it names no group."
	if not (value isa string) then return null
	if value.len == 0 or value[:1] != "@" then return null
	inner = value[1:]
	open = inner.indexOf("(")
	if open == null then return {"name": inner, "args": []}
	close = inner.indexOf(")")
	if close == null then return {"name": inner, "args": []}
	args = []
	for piece in inner[open + 1:close].split(",")
		piece = trimmed(piece)
		if piece == "" then continue
		if numberText(piece) then
			args.push val(piece)
		else
			args.push piece
		end if
	end for
	return {"name": inner[:open], "args": args}
end function

substitute = function(value, parameters, args)
	"Every <name> replaced: a whole value takes the argument's type, a text spells it out."
	if value isa string then
		for i in parameters.indexes
			token = "<" + parameters[i] + ">"
			if value == token then return args[i]
			value = value.replace(token, "" + args[i])
		end for
		return value
	end if
	if value isa list then
		out = []
		for item in value
			out.push substitute(item, parameters, args)
		end for
		return out
	end if
	if value isa map then
		out = {}
		for key in value.indexes
			out[key] = substitute(value[key], parameters, args)
		end for
		return out
	end if
	return value
end function

unfilled = function(value)
	"The <name> a text still carries, or null when every placeholder is filled."
	if value isa string then
		start = value.indexOf("<")
		if start == null then return null
		tail = value[start:]
		stop = tail.indexOf(">")
		if stop == null then return null
		return tail[1:stop]
	end if
	if value isa list then
		for item in value
			found = unfilled(item)
			if found != null then return found
		end for
	end if
	if value isa map then
		for key in value.indexes
			found = unfilled(value[key])
			if found != null then return found
		end for
	end if
	return null
end function

usesReference = function(value)
	"Whether a fragment names another group anywhere in it."
	if value isa string then return callOf(value) != null
	if value isa list then
		for item in value
			if usesReference(item) then return true
		end for
	end if
	if value isa map then
		for key in value.indexes
			if usesReference(value[key]) then return true
		end for
	end if
	return false
end function

// ── Groups ──────────────────────────────────────────────────────────────────

// The groups of the document being resolved. A map rather than a name assigned in resolve(),
// because a function here cannot assign a module-level name: it would make a local of it.
state = {"groups": {}}

fragmentFor = function(call, kind)
	"The reference's fragment of this kind, its arguments bound, or the reason there is none."
	if call == null then return err("a reference is @name")
	if not state.groups.hasIndex(call.name) then
		return err("the document uses a group it does not define: " + call.name)
	end if
	group = state.groups[call.name]
	if not (group isa map) then return err("the group " + call.name + " is not a map of fragments")
	parameters = []
	if group.hasIndex("takes") then parameters = asList(group.takes)
	body = {}
	if parameters.len > 0 then
		if call.args.len != parameters.len then
			plural = " arguments"
			if parameters.len == 1 then plural = " argument"
			return err(call.name + " takes " + parameters.len + plural + ", and was given " +
				call.args.len)
		end if
		for key in group.indexes
			if key == "takes" then continue
			body[key] = substitute(group[key], parameters, call.args)
		end for
		left = unfilled(body)
		if left != null then
			return err("the group " + call.name + " names <" + left + "> and no argument fills it")
		end if
		if usesReference(body) then
			return err("a group with arguments cannot use another group: " + call.name)
		end if
	else
		if call.args.len > 0 then return err("the group " + call.name + " takes no arguments")
		for key in group.indexes
			body[key] = group[key]
		end for
	end if
	if not body.hasIndex(kind) then
		return err(call.name + " holds " + body.indexes.join(" and ") + ", and a " + kind +
			" was expected")
	end if
	return body[kind]
end function

referenced = function(value, found)
	"Every group a fragment names, in the order they appear."
	if value isa string then
		call = callOf(value)
		if call != null then found.push call.name
	else if value isa list then
		for item in value
			referenced(item, found)
		end for
	else if value isa map then
		for key in value.indexes
			referenced(value[key], found)
		end for
	end if
	return found
end function

cycles = function()
	"Whether any group reaches itself, and which one does."
	reaches = {}
	for name in state.groups.indexes
		reaches[name] = referenced(state.groups[name], [])
	end for
	for name in state.groups.indexes
		seen = []
		queue = [name]
		while queue.len > 0
			at = queue.pop
			if at == name and seen.len > 0 then return err("the group " + name + " uses itself")
			if seen.indexOf(at) != null then continue
			seen.push at
			if reaches.hasIndex(at) then
				for next in reaches[at]
					queue.push next
				end for
			end if
		end while
	end for
	return null
end function

// ── A declaration, resolved ─────────────────────────────────────────────────

merge = function(base, local)
	"One map with another's keys on top: local wins, wholesale."
	if not (base isa map) then return base
	merged = {}
	for key in base.indexes
		merged[key] = base[key]
	end for
	for key in local.indexes
		if key == "use" then continue
		merged[key] = local[key]
	end for
	return merged
end function

expand = function(value, kind)
	"A reply or an endpoint: a reference, a plain map, or a group used with changes."
	call = callOf(value)
	if call != null then return fragmentFor(call, kind)
	if not (value isa map) then return value
	base = {}
	if value.hasIndex("use") then
		base = fragmentFor(callOf(value.use), kind)
		if base isa error then return base
	end if
	return merge(base, value)
end function

flatten = function(entries, kind)
	"One list with every reference replaced by the group it names."
	out = []
	for entry in asList(entries)
		call = callOf(entry)
		if call == null then
			out.push entry
			continue
		end if
		fragment = fragmentFor(call, kind)
		if fragment isa error then return fragment
		sub = flatten(fragment, kind)
		if sub isa error then return sub
		for item in sub
			out.push item
		end for
	end for
	return out
end function

mergeParams = function(entries)
	"Parameters keyed by name: a later one merges over an earlier one, in the earlier's place."
	out = []
	where = {}
	for entry in entries
		if not (entry isa map) or not entry.hasIndex("name") then
			out.push entry
			continue
		end if
		key = entry.name
		if not where.hasIndex(key) then
			where[key] = out.len
			out.push entry
			continue
		end if
		at = where[key]
		merged = {}
		for field in out[at].indexes
			merged[field] = out[at][field]
		end for
		for field in entry.indexes
			merged[field] = entry[field]
		end for
		out[at] = merged
	end for
	return out
end function

factLines = function(value, kind)
	"A reply's facts or once: lines of parts, whether the document wrote one line or many."
	lines = flatten(value, kind)
	if lines isa error then return lines
	lines = asList(lines)
	if lines.len > 0 and not (lines[0] isa list) then lines = [lines]
	for line in lines
		if not (line isa list) then
			return err("a fact line is a list of parts, and this one is not: " + line)
		end if
		problem = checkedLine(line)
		if problem != null then return problem
	end for
	return lines
end function


checkedLine = function(line)
	"A fact line of three parts or four, the fourth its annotations; null when it is one."
	if line.len < 3 or line.len > 4 then
		return err("a fact line is three parts or four, and this one is " + line.len)
	end if
	if not (line[0] isa string) then
		return err("a fact line begins with its predicate, and this one does not")
	end if
	// A subject or value written as a map is a term generated from the reply's own fields -
	// {kind: person; from: {$.fields.assignee.accountId}} - the way a reply's subject is.
	for part in [1, 2]
		if not (line[part] isa map) then continue
		stray = unknown(line[part], "term", "a fact line's generated term")
		if stray != null then return stray
		if not line[part].hasIndex("kind") or not line[part].hasIndex("from") then
			return err("a fact line's generated term names its kind and what it is from")
		end if
		line[part].from = asList(line[part].from)
	end for
	// Three parts is a line with nothing to say about when it holds or how sure it is.
	if line.len < 4 then return null
	annotations = line[3]
	stray = unknown(annotations, "annotation", "a fact line's annotations")
	if stray != null then return stray
	if not annotations.hasIndex("at") and not annotations.hasIndex("confidence") then
		return err("a fact line's annotations say at, confidence, or both")
	end if
	// 'at' is a term, or a range of two terms with the moment to fall back to.
	if annotations.hasIndex("at") and annotations.at isa map then
		stray = unknown(annotations.at, "span", "a fact line's at")
		if stray != null then return stray
		if not annotations.at.hasIndex("span") then return err("a fact line's at says span and or")
		if not (annotations.at.span isa list) or annotations.at.span.len != 2 then
			return err("a fact line's at spans two terms, the start and the end, and this one does not")
		end if
	end if
	return null
end function

replyOf = function(spec)
	"The reply declared.ms reads, or the reason there is none."
	spec = expand(spec, "reply")
	if spec isa error then return spec
	stray = unknown(spec, "reply", "a reply")
	if stray != null then return stray
	out = {}
	for key in spec.indexes
		if key == "use" then continue
		out[key] = spec[key]
	end for
	for key in lists.reply
		if not out.hasIndex(key) then continue
		if key == "facts" or key == "once" then
			// The kind it is replacing, so `once: @zoneOnce` finds the group's `once` fragment and
			// not a `facts` one it does not have.
			out[key] = factLines(out[key], key)
		else
			// A list part expands a reference too, the way params and provides do: series is how
			// one endpoint says {@hourSeries; @daySeries} without repeating either.
			out[key] = flatten(out[key], key)
		end if
		if out[key] isa error then return out[key]
	end for
	checked = checkedReply(out)
	if checked isa error then return checked
	return out
end function


checkedReply = function(reply)
	"A reply's own clauses, checked one at a time: null when every one of them is a clause it has."
	if reply.hasIndex("each") then
		if reply.each isa map then
			stray = unknown(reply.each, "each", "a reply's each")
			if stray != null then return stray
			if not reply.each.hasIndex("path") then return err("a reply's each names no path")
		else if not (reply.each isa string) then
			return err("a reply's each is a path or {path; as}")
		end if
	end if
	if reply.hasIndex("eachMode") then
		if replyModes.indexOf(reply.eachMode) == null then
			return err("a reply's eachMode is " + replyModesText + ", and this one is " +
				reply.eachMode)
		end if
	end if
	if reply.hasIndex("refuse") then
		stray = unknown(reply.refuse, "refuse", "a reply's refuse")
		if stray != null then return stray
		// A refusal is one field saying no, or a field whose presence is the refusal.
		if reply.refuse.hasIndex("when") then
			if not reply.refuse.hasIndex("is") then
				return err("a reply's refuse says when and is, or present")
			end if
		else if not reply.refuse.hasIndex("present") then
			return err("a reply's refuse says when and is, or present")
		end if
	end if
	if reply.hasIndex("subject") then
		subject = reply.subject
		stray = unknown(subject, "subject", "a reply's subject")
		if stray != null then return stray
		// The reading binds its facts to the subject's name, made of the parts in `from`.
		if not subject.hasIndex("name") then return err("a reply's subject names no name")
		if not subject.hasIndex("from") then
			return err("a reply's subject names nothing to identify it by")
		end if
		if subject.hasIndex("kind") and subject.hasIndex("join") then
			return err("a reply's subject says kind or join, and not both")
		end if
		for key in lists.subject
			if subject.hasIndex(key) then subject[key] = asList(subject[key])
		end for
	end if
	if reply.hasIndex("label") then
		label = reply.label
		stray = unknown(label, "label", "a reply's label")
		if stray != null then return stray
		for key in lists.label
			if label.hasIndex(key) then label[key] = asList(label[key])
		end for
	end if
	if reply.hasIndex("confirm") then
		if not (reply.confirm isa map) then
			return err("a reply's confirm is a map of predicates to paths")
		end if
		for predicate in reply.confirm.indexes
			value = reply.confirm[predicate]
			if not (value isa string) and not (value isa list) then
				return err("a reply's confirm names a path or a list of paths for " + predicate)
			end if
		end for
	end if
	if reply.hasIndex("series") then
		for i in reply.series.indexes
			one = reply.series[i]
			where = "a reply's series[" + i + "]"
			stray = unknown(one, "series", where)
			if stray != null then return stray
			if not one.hasIndex("path") then return err(where + " names no path")
			if str(one.path)[:2] != "$." then
				return err(where + "'s path is a reply path such as $.hourly")
			end if
			if one.hasIndex("kind") then
				if seriesKinds.indexOf(one.kind) == null then
					return err(where + "'s kind is " + seriesKindsText + ", and this one is " +
						one.kind)
				end if
			end if
			if one.hasIndex("variables") then one.variables = asList(one.variables)
		end for
	end if
	// The one rule a reply cannot break by misspelling a clause: a reply that declares neither
	// facts nor series maps nothing, and declared.read would fail on it the first time it was used.
	// An empty list is still a declaration, which is how a reply that says only `once` is written.
	if not reply.hasIndex("facts") and not reply.hasIndex("series") then
		return err("a reply declares facts or series, and this one declares neither")
	end if
	return null
end function

endpointOf = function(spec)
	"One endpoint declared.ms reads, or the reason there is none."
	spec = expand(spec, "endpoint")
	if spec isa error then return spec
	stray = unknown(spec, "endpoint", "an endpoint")
	if stray != null then return stray
	out = {}
	for key in spec.indexes
		if key == "use" then continue
		out[key] = spec[key]
	end for
	// A request has no path to send to without one.
	if not out.hasIndex("path") then return err("an endpoint names no path")
	// The one method declared.fetch sends. An endpoint naming another would be sent as a GET
	// whatever it said, so the word is refused here rather than read and quietly ignored.
	if out.hasIndex("method") then
		if str(out.method).upper != "GET" then
			return err("an endpoint's method is GET, and this one is " + out.method)
		end if
	end if
	if out.hasIndex("params") then
		params = flatten(out.params, "params")
		if params isa error then return params
		checked = checkedParams(params)
		if checked isa error then return checked
		out.params = mergeParams(checked)
	end if
	if out.hasIndex("auth") then
		problem = checkedAuth(out.auth, "an endpoint's auth")
		if problem != null then return problem
	end if
	if out.hasIndex("redact") then
		out.redact = asList(out.redact)
		for name in out.redact
			if not (name isa string) then
				return err("an endpoint's redact names parameters, and one is not text")
			end if
		end for
	end if
	if out.hasIndex("reply") then
		out.reply = replyOf(out.reply)
		if out.reply isa error then return out.reply
	end if
	if out.hasIndex("provides") then
		provides = flatten(out.provides, "provides")
		if provides isa error then return provides
		out.provides = asList(provides)
		for i in out.provides.indexes
			// Its clauses and its fact as a list first, then the promise the entry makes against
			// the request it fills and the reply it reads: what an endpoint says it answers has to
			// be something its reply can write.
			entry = checkedProvide(out.provides[i], i)
			if entry isa error then return entry
			problem = answerable(out, i)
			if problem != null then return problem
		end for
	end if
	return out
end function


// The ways a request may say who is asking, in a header rather than in the url.
authSchemes = ["basic", "bearer"]
authSchemesText = "basic or bearer"

checkedAuth = function(auth, where)
	"An auth clause's scheme and the variables it names, or the reason it is not one."
	stray = unknown(auth, "auth", where)
	if stray != null then return stray
	if not auth.hasIndex("scheme") then return err(where + " names no scheme")
	if authSchemes.indexOf(auth.scheme) == null then
		return err(where + "'s scheme is " + authSchemesText + ", and this one is " + auth.scheme)
	end if
	// The values are the names of environment variables, never the secrets themselves: a document
	// is a file that is shared, edited in a form and printed in an error, and a token is none of those.
	if not auth.hasIndex("secret") then return err(where + " names no secret")
	if auth.scheme == "basic" and not auth.hasIndex("user") then
		return err(where + " is basic, and names no user")
	end if
	if auth.scheme == "bearer" and auth.hasIndex("user") then
		return err(where + " is bearer, and a bearer has no user")
	end if
	for key in ["user", "secret"]
		if not auth.hasIndex(key) then continue
		if not (auth[key] isa string) or auth[key] == "" then
			return err(where + "'s " + key + " names the variable it is read from")
		end if
	end for
	return null
end function


checkedParams = function(entries)
	"Every parameter's clauses, its name and its type, or the reason one of them is not a parameter."
	for i in entries.indexes
		entry = entries[i]
		where = "an endpoint's params[" + i + "]"
		stray = unknown(entry, "param", where)
		if stray != null then return stray
		if not entry.hasIndex("name") then return err(where + " names no name")
		if not entry.hasIndex("type") then return err(where + " names no type")
		if paramTypes.indexOf(entry.type) == null then
			return err(where + " names the type " + entry.type + ", and a type is " +
				paramTypesText)
		end if
		if entry.hasIndex("values") then entry.values = asList(entry.values)
	end for
	return entries
end function


checkedProvide = function(entry, at)
	"One provides entry's clauses and its fact as a list, or the reason it is not an entry."
	where = "an endpoint's provides[" + at + "]"
	stray = unknown(entry, "provides", where)
	if stray != null then return stray
	if not entry.hasIndex("fact") then return err(where + " declares no fact")
	entry.fact = asList(entry.fact)
	if entry.fact.len < 3 then
		return err(where + " declares " + entry.fact.len + " parts of a fact, and a fact is three")
	end if
	if entry.hasIndex("from") then
		if not (entry.from isa map) then return err(where + "'s from fills fields from predicates")
		for field in entry.from.indexes
			entry.from[field] = asList(entry.from[field])
		end for
	end if
	return null
end function


named = function(endpoint, field)
	"Whether the endpoint takes this parameter, compared without underscores, dashes or case, as the request layer compares names."
	if not endpoint.hasIndex("params") then return false
	wanted = str(field).replace("_", "").replace("-", "").lower
	for spec in endpoint.params
		if not (spec isa map) or not spec.hasIndex("name") then continue
		if str(spec.name).replace("_", "").replace("-", "").lower == wanted then return true
	end for
	return false
end function


writtenFacts = function(reply)
	"What a reply writes: the predicates of its fact lines and its once, and whether a table writes has-<anything>."
	known = []
	anyHas = false
	for key in ["facts", "once"]
		if not reply.hasIndex(key) then continue
		if not (reply[key] isa list) then continue
		for line in reply[key]
			if line isa list and line.len > 0 then known.push line[0]
		end for
	end for
	// A table reads every variable it carries, or the ones the request names, so a series reply
	// writes has-<a variable> for any variable a caller asks about.
	if reply.hasIndex("series") and reply.series.len > 0 then anyHas = true
	return {"known": known, "anyHas": anyHas}
end function


answerable = function(endpoint, at)
	"One provides entry against its request and its reply: the fields it fills are parameters, and the fact is one the reply writes."
	entry = endpoint.provides[at]
	where = "an endpoint's provides[" + at + "]"
	if entry.hasIndex("from") then
		for field in entry.from.indexes
			if not named(endpoint, field) then
				return err(where + " fills " + field + " from a fact, and no parameter is " + field)
			end if
		end for
	end if
	// An endpoint that declares no reply has nothing to check the fact against; what a reading makes
	// of it is declared.read's business, and a map that declares no reply is a map that answers
	// nothing.
	if not endpoint.hasIndex("reply") then return null
	predicate = str(entry.fact[0])
	written = writtenFacts(endpoint.reply)
	if written.known.indexOf(predicate) != null then return null
	if written.anyHas and predicate[:4] == "has-" then return null
	return err(where + " declares " + predicate + ", and the reply writes no such fact")
end function

resolve = function(decl)
	"The declaration declared.ms reads, or the reason the document is not one."
	if not (decl isa map) then return err("a declaration is a map")
	stray = unknown(decl, "declaration", "a declaration")
	if stray != null then return stray
	state.groups = {}
	if decl.hasIndex("groups") then
		if not (decl.groups isa map) then return err("groups is a map of names to fragments")
		state.groups = decl.groups
	end if
	// Each group's keys once, rather than on every reference to it.
	for name in state.groups.indexes
		stray = unknown(state.groups[name], "group", "the group " + name)
		if stray != null then return stray
	end for
	same = cycles()
	if same != null then return same
	if not decl.hasIndex("endpoints") then return err("a declaration has endpoints")
	if not (decl.endpoints isa map) then return err("endpoints is a map of names")
	out = {}
	for key in ["service", "base", "keyEnv"]
		if decl.hasIndex(key) then out[key] = decl[key]
	end for
	if decl.hasIndex("auth") then
		problem = checkedAuth(decl.auth, "the document's auth")
		if problem != null then return problem
		out.auth = decl.auth
	end if
	// The predicates this service answers with, in the schema file's own form. Each line is read by
	// the schema's reader when the services are attached to a session (session.adoptServiceSchema);
	// here it only has to be a line of that shape.
	if decl.hasIndex("schema") then
		out.schema = asList(decl.schema)
		for line in out.schema
			if not (line isa string) or line.indexOf("(") == null or line[-1:] != ")" then
				return err("the document's schema holds lines written predicate(field type, field type)")
			end if
		end for
	end if
	// The rules that make the service's predicates answer a reader's questions, in the rules file's
	// own form; each is read by the rule reader when the services are attached
	// (session.adoptServiceRules), so here it only has to be a line with a head and a body.
	if decl.hasIndex("rules") then
		out.rules = asList(decl.rules)
		for line in out.rules
			if not (line isa string) or line.indexOf("=>") == null then
				return err("the document's rules hold lines written head => body")
			end if
		end for
	end if
	out.endpoints = {}
	for name in decl.endpoints.indexes
		one = endpointOf(decl.endpoints[name])
		if one isa error then return err(name + ": " + one.message)
		out.endpoints[name] = one
	end for
	return out
end function

// ── Reading a document, and writing one ─────────────────────────────────────

strayKey = function(value, path)
	"The path of a _ key, which a document never means: GRFON's own mark for the parts before a pair."
	if value isa list then
		for i in value.indexes
			found = strayKey(value[i], path + "[" + i + "]")
			if found != null then return found
		end for
	else if value isa map then
		for key in value.indexes
			if key == "_" then return path
			found = strayKey(value[key], path + "." + key)
			if found != null then return found
		end for
	end if
	return null
end function

read = function(text)
	"A document's data, or the reason it is not a document: unescaped text reads as structure."
	if text isa RawData then text = text.utf8
	if not (text isa string) then return err("a document is text")
	value = grfon.parse(text)
	stray = strayKey(value, "the document")
	if stray != null then
		return err("a _ key at " + stray + ": a colon or a semicolon in a value went unescaped")
	end if
	return value
end function

// grfon's own escaping covers every character that would read as structure, the :// of a url
// included. What it does not cover is the first character: @ names a group, a digit or a dot
// starts a number (1/0 is 1, 15-minutely variables. is 15, 50% is 50), and a leading space is
// trimmed away - so a value that begins with one says so with a leading escape.
escaped = function(text)
	"A value's text as a document spells it, so that it reads back as itself."
	if text.len == 0 then return ""
	out = grfon.escape(text)
	if "@ .-0123456789".indexOf(out[:1]) != null then out = backslash + out
	return out
end function

write = function(value)
	"A value as a document spells it: a value that is a list stays a list, even a list of one."
	if value isa map then
		parts = []
		for key in value.indexes
			parts.push write(key) + ": " + write(value[key])
		end for
		return "{" + parts.join("; ") + "}"
	end if
	if value isa list then
		if value.len == 0 then return "{}"
		if value.len == 1 then return "{" + write(value[0]) + "; }"
		parts = []
		for item in value
			parts.push write(item)
		end for
		return "{" + parts.join("; ") + "}"
	end if
	if value isa string then return escaped(value)
	return "" + value
end function

text = function(decl)
	"A declaration as a document: what read() takes, with every value spelled so it stays itself."
	return write(decl) + newline
end function


describe = function()
	"The schema as Markdown, one row per level: its clauses in backticks, a list part marked *."
	lines = ["| level | what it is | may hold |", "| --- | --- | --- |"]
	for level in keys.indexes
		clauses = []
		held = []
		if lists.hasIndex(level) then held = lists[level]
		for name in keys[level]
			clause = "`" + name + "`"
			if held.indexOf(name) != null then clause = clause + " *"
			clauses.push clause
		end for
		lines.push "| `" + level + "` | " + what[level] + " | " + clauses.join(", ") + " |"
	end for
	return lines.join(newline)
end function
