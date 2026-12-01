// Cases for src/services/declared.ms, the shared writer, and ipwho.is as services/ipwhois.grfon
// declares it: the canned Fort Worth reply as the writer reads it.
//
// No request leaves the program: a client stand-in answers get with the JSON below.

run = function(declared, ipwhois, apiClient, triples, uid, h)
	decl = ipwhois

	// The map these cases read; a refused document is failed by name in run.ms and counted here.
	if not h.documents("declared.ms", [["ipwho.is", decl]]) then return

	// One answer, as ipwho.is answers this machine.
	fortWorth = {
		"ip": "2607:fb91:4080:a72e:6fb9:c94a:f32a:7f70",
		"success": true,
		"type": "IPv6",
		"continent": "North America",
		"continent_code": "NA",
		"country": "United States",
		"country_code": "US",
		"region": "Texas",
		"region_code": "TX",
		"city": "Fort Worth",
		"latitude": 32.7254134,
		"longitude": -97.3208492,
		"is_eu": 0,
		"postal": "76127",
		"calling_code": "1",
		"capital": "Washington D.C.",
		"borders": "CA,MX",
		"flag": {"img": "https://cdn.ipwhois.io/flags/us.svg", "emoji": "🇺🇸",
			"emoji_unicode": "U+1F1FA U+1F1F8"},
		"connection": {"asn": 21928, "org": "T-Mobile USA, Inc.", "isp": "T-Mobile USA, Inc.",
			"domain": "t-mobile.com"},
		"timezone": {"id": "America/Chicago", "abbr": "CST", "is_dst": 0, "offset": -21600,
			"utc": "-06:00"},
	}

	// The replies the service can send when a field is missing or it says no.
	noRegion = {"success": true, "continent": "North America", "country": "United States",
		"city": "Fort Worth", "latitude": 32.7254134, "longitude": -97.3208492}
	nullRegion = {"success": true, "continent": "North America", "country": "United States",
		"region": null, "city": "Fort Worth", "latitude": 32.7254134, "longitude": -97.3208492}
	blankRegion = {"success": true, "country": "United States", "region": "  ",
		"city": "Fort Worth", "latitude": 32.7254134, "longitude": -97.3208492}
	noCity = {"success": true, "continent": "North America", "country": "United States",
		"region": "Texas", "latitude": 32.7254134, "longitude": -97.3208492}
	noCoordinates = {"success": true, "continent": "North America", "country": "United States",
		"region": "Texas", "city": "Fort Worth"}
	blankCity = {"success": true, "country": "United States", "city": "   ",
		"longitude": -97.3208492}
	refused = {"success": false, "message": "404 not found"}
	narrowed = {"success": true, "city": "Fort Worth", "country": "United States"}

	// A fact with this predicate, or null when the reply wrote none.
	factAbout = function(facts, predicate)
		for fact in facts
			if fact.predicate == predicate then return fact
		end for
		return null
	end function

	// Whether two fact lists are the same lines in the same order.
	sameFacts = function(a, b)
		if a.len != b.len then return false
		for i in a.indexes
			if a[i].text != b[i].text then return false
		end for
		return true
	end function

	// The client's own checks, with get answering canned JSON: nothing leaves the program.
	stubFor = function(json)
		fake = {}
		for name in apiClient.indexes
			fake[name] = apiClient[name]
		end for
		fake.canned = json
		fake.seenTimeout = null
		fake.get = function(url, timeout=null)
			self.seenTimeout = timeout
			return {"ok": 1, "status": 200, "body": "", "json": self.canned, "url": url,
				"error": null}
		end function
		return fake
	end function

	// ── The full reply, both ways ───────────────────────────────────────

	reading = declared.read(triples, uid, decl, "lookup", fortWorth)
	h.check("a declared lookup is ok", reading.ok)
	h.check("and writes the eight facts the reply supports", reading.facts.len == 8)
	h.check("the place is named by the id its fields generate",
		reading.subject == "place-f1d6b283a52a28dc")
	h.check("has-location puts the place under the session",
		reading.facts[0].text == "has-location(session, place-f1d6b283a52a28dc)")
	others = 0
	for fact in reading.facts
		if fact.predicate != "has-location" and fact.subject != reading.subject and
				fact.predicate != "has-utc-offset" then
			others = others + 1
		end if
	end for
	h.check("and every other fact hangs off the place, but the machine's own clock offset", others == 0)
	h.check("the coordinates stay numbers, as the reply sent them",
		factAbout(reading.facts, "has-latitude").object isa number)
	unread = 0
	for fact in reading.facts
		back = triples.SpoTriple.parse(fact.text)
		if back isa error or back.text != fact.text then unread = unread + 1
	end for
	h.check("every fact reads back as the line it printed", unread == 0)

	// ── A reply that declares no require ────────────────────────────────
	// document.ms accepts one, so the reader treats it as requiring nothing rather than failing.

	bareReply = decl.endpoints.lookup.reply + {}
	bareReply.remove "require"
	bare = {"service": decl.service, "base": decl.base,
		"endpoints": {"lookup": decl.endpoints.lookup + {"reply": bareReply}}}
	bareReading = declared.read(triples, uid, bare, "lookup", fortWorth)
	h.check("a reply with no require reads as one that requires nothing",
		bareReading.ok and bareReading.facts.len == reading.facts.len)

	// ── A field the reply did not carry ─────────────────────────────────

	noRegionReading = declared.read(triples, uid, decl, "lookup", noRegion)
	h.check("a reply with no region writes one fact fewer",
		noRegionReading.facts.len == 6 and factAbout(noRegionReading.facts, "has-region") == null)
	h.check("and says which facts it left out",
		noRegionReading.skipped.len == 2 and
			noRegionReading.skipped[0].indexOf("has-region") != null and
			noRegionReading.skipped[1].indexOf("has-utc-offset") != null)
	h.check("and writes the six facts the reply supports",
		noRegionReading.facts.len == 6 and factAbout(noRegionReading.facts, "has-city") != null)
	nullRegionReading = declared.read(triples, uid, decl, "lookup", nullRegion)
	h.check("a null region is dropped exactly as an absent one",
		sameFacts(noRegionReading.facts, nullRegionReading.facts))
	blankRegionReading = declared.read(triples, uid, decl, "lookup", blankRegion)
	h.check("a region of spaces is no region either",
		blankRegionReading.facts.len == 5 and factAbout(blankRegionReading.facts, "has-region") == null)
	h.check("and writes the five facts the reply supports",
		blankRegionReading.facts.len == 5 and factAbout(blankRegionReading.facts, "has-city") != null)

	// ── An answer there is nothing to name ──────────────────────────────

	noCityReading = declared.read(triples, uid, decl, "lookup", noCity)
	h.check("a reply with no city has no place to hang facts on",
		not noCityReading.ok and noCityReading.facts.len == 0)
	h.check("and says which field it needed", noCityReading.error == "the reply named no city")
	noCoordinatesReading = declared.read(triples, uid, decl, "lookup", noCoordinates)
	h.check("nor does a reply with no coordinates",
		not noCoordinatesReading.ok and noCoordinatesReading.facts.len == 0)
	blankCityReading = declared.read(triples, uid, decl, "lookup", blankCity)
	h.check("and a city of spaces is no city",
		not blankCityReading.ok and blankCityReading.facts.len == 0)

	// ── A refused lookup ────────────────────────────────────────────────

	refusedReading = declared.read(triples, uid, decl, "lookup", refused)
	h.check("a refusal is read before any fact is",
		not refusedReading.ok and refusedReading.facts.len == 0)
	h.check("and carries the service's own message",
		refusedReading.error == "the service refused the request: 404 not found")
	h.check("a body that is not an object is refused",
		declared.read(triples, uid, decl, "lookup", "not json").error ==
			"the service did not answer with an object")
	narrowedReading = declared.read(triples, uid, decl, "lookup", narrowed)
	h.check("a reply narrowed to city and country writes no place",
		not narrowedReading.ok and narrowedReading.facts.len == 0)

	// ── The request half ────────────────────────────────────────────────

	h.check("the map names the service's own base", decl.base == "https://ipwho.is")
	h.check("and the same two parameters its table declares",
		decl.endpoints.lookup.params.len == 2 and
			decl.endpoints.lookup.params[0].name == "lang" and
			decl.endpoints.lookup.params[1].name == "fields")

	newStub = stubFor(fortWorth)
	newResult = declared.fetch(newStub, decl, "lookup", {"fields": ["city", "country"]}, 10)
	h.check("the declared fetch builds the url the service's table says",
		newResult.url == "https://ipwho.is/?fields=city%2Ccountry")
	h.check("and hands the transport the deadline it was given", newStub.seenTimeout == 10)
	h.check("an endpoint the map does not name is refused by name",
		declared.fetch(newStub, decl, "bulk").error ==
			"Unknown endpoint " + apiClient.quote("bulk") + ".")
	badResult = declared.fetch(stubFor(fortWorth), decl, "lookup", {"fields": ""})
	h.check("and a parameter the table refuses never leaves the program",
		not badResult.ok and badResult.url == "" and badResult.error.indexOf("fields") != null)

	// ── A parameter in the path ─────────────────────────────────────────
	// A REST service names the thing asked for in its path - /issue/AXS-4579 - so <name> in a path is
	// that parameter, encoded, and the query no longer carries it.

	pathEndpoint = decl.endpoints.lookup + {"path": "/<lang>/x"}
	pathDecl = decl + {"endpoints": {"lookup": pathEndpoint}}
	pathResult = declared.fetch(stubFor(fortWorth), pathDecl, "lookup", {"lang": "fr", "fields": "city"}, 10)
	h.check("a path's <name> is filled from that parameter, and the query drops it",
		pathResult.url == "https://ipwho.is/fr/x?fields=city")
	missingPath = declared.fetch(stubFor(fortWorth), pathDecl, "lookup", {"fields": "city"}, 10)
	h.check("and a request without it is refused before it goes out",
		not missingPath.ok and missingPath.error == "Invalid lookup request: the path needs lang")
	h.check("the value is url-encoded inside the path",
		declared.pathFor("/issue/<key>", {"key": "A B/1"}) == "/issue/A%20B%2F1")

	// The same <name> inside another parameter's value - a JQL that names the account searched for -
	// is written in as text, and the parameter it came from leaves the query. A < that names no
	// parameter is JQL's own and stays as written.
	searchEndpoint = {"path": "/search", "params": [{"name": "account", "type": "text"},
		{"name": "jql", "type": "text"}], "reply": decl.endpoints.lookup.reply}
	searchDecl = decl + {"endpoints": {"search": searchEndpoint}}
	searched = declared.fetch(stubFor(fortWorth), searchDecl, "search",
		{"account": "abc", "jql": "assignee = <account> AND created < -1d"}, 10)
	h.check("a parameter's value is filled from the parameter it names, which leaves the query",
		searched.url == "https://ipwho.is/search?jql=" +
			"assignee = abc AND created < -1d".urlEncode)
	unfilled = declared.fetch(stubFor(fortWorth), searchDecl, "search", {"jql": "assignee = <account>"}, 10)
	h.check("and a value that names one the request does not carry is refused",
		not unfilled.ok and unfilled.error == "Invalid search request: the jql needs account")
	bareEndpoint = {"path": "/me", "reply": decl.endpoints.lookup.reply}
	h.check("an endpoint that declares no parameters is asked with none",
		declared.fetch(stubFor(fortWorth), decl + {"endpoints": {"me": bareEndpoint}}, "me", {}, 10).url ==
			"https://ipwho.is/me")

	// ── A term generated beside the subject ─────────────────────────────
	// An entity the reply names beside its subject - an issue's assignee - is a term generated from
	// its own fields, the same one wherever a reply names it.
	issueReply = {"each": "$.issues", "require": ["key"],
		"subject": {"name": "issue", "from": ["key"], "join": "/"},
		"facts": [["has-assignee", "?issue", {"kind": "person", "from": ["$.assignee.id"]}],
			["has-person-name", {"kind": "person", "from": ["$.assignee.id"]}, "$.assignee.name"]]}
	issueDecl = {"service": "tracker", "base": "https://t", "endpoints": {"s": {"path": "/s",
		"reply": issueReply}}}
	issueReading = declared.read(triples, uid, issueDecl, "s", {"issues": [
		{"key": "T-1", "assignee": {"id": "acc-1", "name": "Ada"}},
		{"key": "T-2", "assignee": {"id": "acc-1", "name": "Ada"}},
		{"key": "T-3"}]})
	person = uid.of("person", ["acc-1"])
	h.check("a generated term is the one uid makes of those fields",
		issueReading.facts[0].text == "has-assignee(T-1, " + person + ")" and
			issueReading.facts[1].text == "has-person-name(" + person + ", Ada)")
	h.check("and every entry that names the same account names the same person",
		issueReading.facts[2].text == "has-assignee(T-2, " + person + ")")
	h.check("an entry with nothing to generate it from writes no fact for it",
		issueReading.facts.len == 4 and issueReading.skipped.len == 2)

	// ── Who is asking, in a header ──────────────────────────────────────
	// An auth clause names variables, and the header is built from what they hold as the request
	// goes out: never in the url, and never sent with half a credential.

	h.check("base64 is RFC 4648's, padding included",
		apiClient.base64("") == "" and apiClient.base64("f") == "Zg==" and
			apiClient.base64("fo") == "Zm8=" and apiClient.base64("foo") == "Zm9v" and
			apiClient.base64("foobar") == "Zm9vYmFy")
	h.check("and encodes text past ASCII as its UTF-8 bytes", apiClient.base64("é") == "w6k=")
	h.check("Basic authorization is the user and secret joined by a colon",
		apiClient.basicAuthorization("Aladdin", "open sesame") == "Basic QWxhZGRpbjpvcGVuIHNlc2FtZQ==")

	headerStub = function(json)
		fake = stubFor(json)
		fake.calls = 0
		fake.seenHeaders = null
		fake.get = function(url, timeout=null, headers=null)
			self.calls = self.calls + 1
			self.seenHeaders = headers
			return {"ok": 1, "status": 200, "body": "", "json": self.canned, "url": url,
				"error": null}
		end function
		return fake
	end function

	keptAuth = {}
	for name in ["TEST_AUTH_USER", "TEST_AUTH_SECRET"]
		if env.hasIndex(name) then keptAuth[name] = env[name]
	end for
	basicDecl = decl + {"auth": {"scheme": "basic", "user": "TEST_AUTH_USER", "secret": "TEST_AUTH_SECRET"}}
	env["TEST_AUTH_USER"] = "Aladdin"
	env["TEST_AUTH_SECRET"] = " open sesame "
	basicStub = headerStub(fortWorth)
	basicResult = declared.fetch(basicStub, basicDecl, "lookup", {"fields": "city"}, 10)
	h.check("a document's basic auth is sent as the Authorization header",
		basicResult.ok and basicStub.seenHeaders == {"Authorization": "Basic QWxhZGRpbjpvcGVuIHNlc2FtZQ=="})
	h.check("and the url carries none of it",
		basicResult.url.indexOf("Aladdin") == null and basicResult.url.indexOf("sesame") == null)
	bearerEndpoint = decl.endpoints.lookup + {"auth": {"scheme": "bearer", "secret": "TEST_AUTH_SECRET"}}
	bearerDecl = basicDecl + {"endpoints": {"lookup": bearerEndpoint}}
	bearerStub = headerStub(fortWorth)
	declared.fetch(bearerStub, bearerDecl, "lookup", {"fields": "city"}, 10)
	h.check("an endpoint's own auth wins over the document's",
		bearerStub.seenHeaders == {"Authorization": "Bearer open sesame"})
	env["TEST_AUTH_USER"] = "  "
	unsetStub = headerStub(fortWorth)
	unsetResult = declared.fetch(unsetStub, basicDecl, "lookup", {"fields": "city"}, 10)
	h.check("a variable that holds nothing refuses the request before it goes out",
		not unsetResult.ok and unsetStub.calls == 0)
	h.check("and names the variable the way a missing key does",
		unsetResult.error == "ipwho.is needs a key: set TEST_AUTH_USER in the environment or in the .env beside the run")
	plainStub = stubFor(fortWorth)
	h.check("a service with no auth is asked with the two arguments a transport always took",
		declared.fetch(plainStub, decl, "lookup", {"fields": "city"}, 10).ok)
	for name in ["TEST_AUTH_USER", "TEST_AUTH_SECRET"]
		if keptAuth.hasIndex(name) then
			env[name] = keptAuth[name]
		else
			env.remove name
		end if
	end for

	// ── What the reply is known by ──────────────────────────────────────

	h.check("the label names the city",
		declared.label(decl, "lookup", fortWorth).indexOf("Fort Worth") != null)
	h.check("and the coordinates are the reply's",
		declared.coordinates(decl, "lookup", fortWorth) == "32.725413, -97.320849")
end function