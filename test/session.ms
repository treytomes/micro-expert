// Cases for the session at the prompt: a rule line read back as a rule, and a session driven by
// script, through the prompt library it is handed.

run = function(t, rules, host, h, schema, knowledge, library, rete)
	"Checks rule-line parsing, a session's transcript, and saving its components."
	spo = function(s, p, o)
		return t.SpoTriple.make(s, p, o)
	end function
	v = function(name)
		return t.var(name)
	end function
	readable = function(result)
		return not (result isa error)
	end function
	printed = function(lines, text)
		"Whether a transcript holds this line exactly."
		return lines.indexOf(text) != null
	end function
	holds = function(lines, piece)
		"Whether any transcript line holds this piece of text."
		for line in lines
			if line.indexOf(piece) != null then return true
		end for
		return false
	end function

	// ── A rule line is the line Rule.text prints ─────────────────────────────

	line = "is-grandparent-of(?x, ?y) => is-parent-of(?x, ?p), is-parent-of(?p, ?y)"
	parsed = t.parseRule(line)
	h.check("a rule line parses", readable(parsed))
	h.check("the head is the triple before the arrow",
		parsed.head.text == "is-grandparent-of(?x, ?y)")
	h.check("the body takes one condition per comma", parsed.body.len == 2)
	h.check("a condition reads back as it was written",
		parsed.body[1].text == "is-parent-of(?p, ?y)")
	h.check("Rule.text gets its own line back",
		rules.Rule.make(parsed.head, parsed.body).text == line)

	constrained = t.parseRule("is-sibling-of(?x, ?y) => is-parent-of(?p, ?x), not-equal(?x, ?y)")
	h.check("a constraint in a body is read as a constraint",
		readable(constrained) and constrained.body[1].text == "not-equal(?x, ?y)")
	h.check("a line without an arrow is refused", t.parseRule("is-parent-of(?x, susan)") isa error)
	h.check("a rule with no conditions is refused", t.parseRule("is-parent-of(?x, ?y) => ") isa error)
	h.check("a broken condition refuses the whole line",
		t.parseRule("is-grandparent-of(?x, ?y) => is-parent-of(?x, ?p") isa error)

	// The line data/rules.kb prints for is-in-law-of, so a rule the session shows can be
	// typed back in: or(...) around two and(...) alternatives.
	choice = "is-in-law-of(?x, ?y) => or(and(married-to(?x, ?p), is-sibling-of(?p, ?y)), and(is-sibling-of(?x, ?p), married-to(?p, ?y)))"
	chosen = t.parseRule(choice)
	h.check("a rule line with or(...) parses", readable(chosen))
	h.check("or(...) is one condition holding two and(...) alternatives",
		readable(chosen) and chosen.body.len == 1 and chosen.body[0].alternatives.len == 2 and
			chosen.body[0].alternatives[0].len == 2)
	h.check("Rule.text gets an or(...) line back",
		readable(chosen) and rules.Rule.make(chosen.head, chosen.body).text == choice)

	// The line data/rules.kb prints for is-only-child-of, so a negation can be typed back in.
	single = "is-only-child-of(?x, ?y) => is-parent-of(?y, ?x), not(is-sibling-of(?x, ?q))"
	negated = t.parseRule(single)
	h.check("a rule line with not(...) parses", readable(negated) and negated.body.len == 2)
	h.check("not(...) is one condition holding the body it negates",
		readable(negated) and negated.body[1] isa t.Not and negated.body[1].body.len == 1)
	h.check("Rule.text gets a not(...) line back",
		readable(negated) and rules.Rule.make(negated.head, negated.body).text == single)

	// ── A scripted session ───────────────────────────────────────────────────

	// A session over a script of typed lines, recording what it printed and asked.
	startSession = function(facts, ruleList, script, style=null, verbose=0, types=null, paths=null, nlp=0, floor=0)
		if paths == null then paths = {}
		answers = {"lines": [], "asked": [], "whys": [], "kinds": [], "facts": [], "at": 0}
		reader = function(question)
			answers.asked.push(question)
			// The reason a value is wanted is the session's, set while the question waits - and so is
			// what kind of question it is, with the fact an offer to add one is about.
			answers.whys.push(answers.session.askWhy)
			answers.kinds.push(answers.session.askKind)
			answers.facts.push(answers.session.askFact)
			if answers.at >= script.len then return null
			answers.at = answers.at + 1
			return script[answers.at - 1]
		end function
		writer = function(line)
			answers.lines.push(line)
		end function
		session = {"triples": t, "Rule": rules.Rule, "facts": facts, "rules": ruleList,
			"depth": 8, "minConfidence": floor, "verbose": verbose, "nlp": nlp, "style": style,
			"schema": schema, "types": types, "paths": paths, "knowledge": knowledge, "rete": rete,
			"io": {"read": @reader, "say": @writer}}
		answers.session = session
		host.run(session)
		return {"session": session, "answers": answers}
	end function

	// The same session with --nlp on. Most checks below read answers as sentences, since that
	// is what the flag is for; the fact form the program shows by default is checked in the
	// --verbose block, where the two forms sit closest together.
	saying = function(facts, ruleList, script, style=null, verbose=0, types=null, paths=null)
		return startSession(facts, ruleList, script, style, verbose, types, paths, 1)
	end function

	family = [spo("bill", "is-parent-of", "tim"), spo("tim", "is-parent-of", "anna")]

	// A question nothing answers, and the one value it asks for.
	asked = saying(family + [], [], ["is-parent-of(?p, susan)", "walter", "quit"])
	lines = asked.answers.lines
	h.check("the session says where the commands are", lines[0].indexOf("/help") != null)
	h.check("a question with no answer says so",
		printed(lines, "  no solution found at depth 8"))
	h.check("the report names the fact still missing",
		printed(lines, "    a fact like is-parent-of(?p, susan)"))
	h.check("the session asks for the variable the report left open",
		asked.answers.asked[1] == "  ?p = ")
	h.check("and says what a value there stands for",
		asked.answers.whys[1] == "the parent of susan")
	h.check("the value it is given becomes a fact",
		printed(lines, "  added is-parent-of(walter, susan)"))
	h.check("the query's own fact is not repeated above the prompt",
		not printed(lines, "  is-parent-of(?p, susan)"))
	h.check("the fact answers the question on the next pass",
		printed(lines, "  walter is parent of susan"))
	h.check("the fact stays in the session", asked.session.facts.len == 3)

	// A missing fact with two variables is asked about one at a time.
	pair = saying(family + [], [], ["is-aunt-of(?p, ?q)", "doris", "nina", "quit"])
	h.check("a two-variable fact is asked for a variable at a time",
		pair.answers.asked[1] == "  ?p = " and pair.answers.asked[2] == "  ?q = ")
	h.check("both answers make the one fact",
		printed(pair.answers.lines, "  added is-aunt-of(doris, nina)"))
	h.check("the question is answered too",
		printed(pair.answers.lines, "  doris is aunt of nina"))

	// A rule typed at the prompt joins the search.
	ruleLine = "is-grandparent-of(?x, ?y) => is-parent-of(?x, ?p), is-parent-of(?p, ?y)"
	ruled = saying(family + [], [], [ruleLine, "is-grandparent-of(?p, ?y)"])
	h.check("a rule typed at the prompt is added",
		printed(ruled.answers.lines, "  added rule " + ruleLine))
	h.check("the new rule answers the next question",
		printed(ruled.answers.lines, "  bill is grandparent of anna"))

	// ── A line that is only a body ───────────────────────────────────────────

	// A grouping typed at the prompt is a one-off rule's body rather than a fact: its
	// conditions are proved the way a rule's body is, and the answer is the fact each of them
	// settled. So a join can be asked without a rule being added to the session, and without
	// naming a term the session has not shown yet.
	located = family + [spo("session", "has-location", "place-1"),
		spo("place-1", "has-latitude", 32.7555)]
	bodyLine = "and(has-location(session, ?loc), has-latitude(?loc, ?lat))"
	joined = startSession(located, [], [bodyLine])
	h.check("a line that is only a grouping is asked, not added as a fact",
		joined.session.facts.len == located.len and
			not printed(joined.answers.lines, "  added " + bodyLine))
	h.check("and its answer is the fact each condition settled",
		printed(joined.answers.lines, "  has-location(session, place-1)") and
			printed(joined.answers.lines, "  has-latitude(place-1, 32.7555)"))

	// A body nothing meets reports every fact its conditions would need, together, and asks for
	// the first variable they bring - the report and the prompt a rule's body gets.
	unmet = startSession(family + [], [], [bodyLine])
	h.check("a body with nothing to meet it lists the facts it needs",
		printed(unmet.answers.lines, "    facts like these:") and
			printed(unmet.answers.lines, "      has-location(session, ?loc)") and
			printed(unmet.answers.lines, "      has-latitude(?loc, ?lat)"))
	h.check("and asks for the variable the first of them brings",
		unmet.answers.asked.len > 1 and unmet.answers.asked[1] == "  ?loc = ")
	h.check("saying which body the value is for",
		unmet.answers.whys[1].indexOf("needed to answer " + bodyLine) != null)

	// A body of nothing but a negation grounds no fact, and holding is the whole of what it
	// says; one that does not hold says so once rather than drawing an empty report.
	negated = startSession(family, [], ["not(is-parent-of(nobody, tim))",
		"not(is-parent-of(bill, tim))"])
	h.check("a negation typed alone is answered true when it holds",
		printed(negated.answers.lines, "  true"))
	h.check("while a false one says there is no solution, with no empty report",
		printed(negated.answers.lines, "  no solution found at depth 8") and
			not holds(negated.answers.lines, "A solution would need"))

	// Two alternatives that agree, or a condition written twice, reach one fact two ways: the
	// tree says both, the answer says it once.
	twice = startSession(family, [], ["or(is-parent-of(bill, ?p), is-parent-of(bill, ?p))"])
	agreed = 0
	for line in twice.answers.lines
		if line == "  is-parent-of(bill, tim)" then agreed = agreed + 1
	end for
	h.check("a fact two ways through the body reach is said once", agreed == 1)
	traced = startSession(located, [], [bodyLine], null, 1)
	h.check("--verbose shows each condition's tree before the answer",
		printed(traced.answers.lines, "  has-location(session, place-1)  => fact") and
			printed(traced.answers.lines, "  has-latitude(place-1, 32.7555)  => fact"))

	// ── The two switches, asked for while the session runs ────────────────
	// --verbose and --nlp are set before the loop starts; /verbose and /nlp are the same two
	// switches asked for later, so a reader can have the tree for a question and leave it. Each
	// is a switch rather than a switch-on, which is what lets a notebook - no flags at all -
	// reach both the way a run does.

	turned = startSession(family + [], [], ["/verbose", "/nlp", "is-parent-of(bill, ?p)"])
	h.check("/verbose says which way the tree is now set",
		printed(turned.answers.lines, "  verbose on: each answer comes after the tree that reaches it"))
	h.check("/nlp says which way the sentences are now set",
		printed(turned.answers.lines, "  nlp on: an answer is said as a sentence"))
	h.check("and the answer after them is the tree and the sentence it reaches",
		printed(turned.answers.lines, "  bill is parent of tim  => fact") and
			printed(turned.answers.lines, "  bill is parent of tim"))
	h.check("the two are the session's, where the run's flags would have put them",
		turned.session.verbose == 1 and turned.session.nlp == 1)

	// Asked again, each goes back to where the run started it: no tree, and the fact itself.
	back = startSession(family + [], [], ["/verbose", "/nlp", "/verbose", "/nlp",
		"is-parent-of(bill, ?p)"])
	h.check("/verbose again turns the tree off",
		printed(back.answers.lines, "  verbose off: an answer is the fact it proves") and
			not printed(back.answers.lines, "  is-parent-of(bill, tim)  => fact"))
	h.check("/nlp again turns the sentences off",
		printed(back.answers.lines, "  nlp off: an answer is the fact it is") and
			not printed(back.answers.lines, "  bill is parent of tim"))
	h.check("so the answer is the fact it proves, said once",
		printed(back.answers.lines, "  is-parent-of(bill, tim)"))
	h.check("with both switches back where the run started them",
		back.session.verbose == 0 and back.session.nlp == 0)

	// A line may name the way it wants, which is what a cell run twice needs: a switch run
	// twice ends where it began, while /verbose on run twice leaves the tree on.
	explicit = startSession(family + [], [], ["/verbose on", "/nlp on", "/verbose on", "/nlp on",
		"is-parent-of(bill, ?p)"])
	h.check("/verbose on run twice is still on", explicit.session.verbose == 1)
	h.check("and /nlp on run twice is still on", explicit.session.nlp == 1)
	h.check("so the answer after both runs is the tree, said, and the sentence",
		printed(explicit.answers.lines, "  bill is parent of tim  => fact") and
			printed(explicit.answers.lines, "  bill is parent of tim"))
	setOff = startSession(family + [], [], ["/verbose off", "/nlp off", "is-parent-of(bill, ?p)"])
	h.check("/verbose off sets it off when it was already off",
		setOff.session.verbose == 0 and
			printed(setOff.answers.lines, "  verbose off: an answer is the fact it proves"))
	h.check("and /nlp off leaves the answer the fact it is",
		setOff.session.nlp == 0 and printed(setOff.answers.lines, "  is-parent-of(bill, tim)") and
			not printed(setOff.answers.lines, "  bill is parent of tim"))
	// A word that names neither is refused rather than read as a switch, and changes nothing.
	misworded = startSession(family + [], [], ["/verbose maybe", "/nlp yes", "is-parent-of(bill, ?p)"])
	h.check("a word that is neither on nor off is refused",
		holds(misworded.answers.lines, "/verbose takes on or off") and
			holds(misworded.answers.lines, "/nlp takes on or off"))
	h.check("and neither switch moved",
		misworded.session.verbose == 0 and misworded.session.nlp == 0)
	h.check("/help lists both of them",
		holds(startSession(family + [], [], ["/help"]).answers.lines, "  /verbose") and
			holds(startSession(family + [], [], ["/help"]).answers.lines, "  /nlp"))

	// A predicate's name has a shape, and the prompt is the other door into the knowledge
	// base: a typed line is refused there in the words the file reader uses, since both read
	// through the solver's one check.
	shouted = startSession(family + [], [], ["Parent-Of(tim, susan)"])
	h.check("a typed line whose predicate is not a name is refused",
		holds(shouted.answers.lines, "a predicate is lower-case letters and digits, joined by '-'"))
	h.check("and nothing is stored from it", shouted.session.facts.len == family.len)

	// A fact typed at the prompt takes the annotations a facts file does, through the reader
	// both doors use, so what the prompt stores is the fact the same line in a file would be.
	annotated = startSession(family + [], [], ["has-gender(zed, male) @ 1990-01-01 ~ 80%"])
	timed = annotated.session.facts[annotated.session.facts.len - 1]
	h.check("a typed fact keeps the moment and confidence it was given",
		timed.at == "1990-01-01" and timed.confidence == 80)
	h.check("and is stored as the line it is, annotations and all",
		printed(annotated.answers.lines,
			"  added has-gender(zed, male) @ 1990-01-01 ~ 80%"))
	// The line a save writes is the file form of the same fact, so /save-facts keeps them.
	savedTimed = knowledge.factsLines(annotated.session.facts)
	h.check("the line /save-facts writes carries them back",
		savedTimed[savedTimed.len - 1] == "has-gender(zed, male) @ 1990-01-01 ~ 80%")
	// A fact is known by its whole line, annotations and all, so two readings that differ only
	// in when they hold are two facts: the second hour is not taken for the first.
	firstHour = "has-precipitation(berlin, 4.1) @ [2026-11-22 00:00, 2026-11-22 01:00] ~ 40%"
	secondHour = "has-precipitation(berlin, 4.1) @ [2026-11-22 01:00, 2026-11-22 02:00] ~ 35%"
	hours = startSession(family + [], [], [firstHour, secondHour])
	h.check("two hours holding the same amount are two facts",
		hours.session.facts.len == family.len + 2)
	h.check("and each is added as its own line",
		printed(hours.answers.lines, "  added " + firstHour) and
			printed(hours.answers.lines, "  added " + secondHour))
	// The same hour twice is one fact, whichever way round the annotations were written.
	repeatedHour = startSession(family + [], [], [firstHour,
		"has-precipitation(berlin, 4.1) ~ 40% @ [2026-11-22 00:00, 2026-11-22 01:00]"])
	h.check("the same hour twice is already known",
		repeatedHour.session.facts.len == family.len + 1 and
			printed(repeatedHour.answers.lines, "  already known: " + firstHour))
	// The answer carries the fact's annotation, so a question says which hour each one covers,
	// in the fact form and in words alike: two hours are never the same line or sentence.
	askedHours = startSession(family + [], [],
		[firstHour, secondHour, "has-precipitation(berlin, ?amount)"])
	saidHours = saying(family + [], [],
		[firstHour, secondHour, "has-precipitation(berlin, ?amount)"])
	h.check("a question answers both hours, each with its own annotation",
		printed(askedHours.answers.lines, "  " + firstHour) and
			printed(askedHours.answers.lines, "  " + secondHour) and
			printed(saidHours.answers.lines,
				"  berlin has precipitation 4.1 during [2026-11-22 00:00, 2026-11-22 01:00], 40% confident") and
			printed(saidHours.answers.lines,
				"  berlin has precipitation 4.1 during [2026-11-22 01:00, 2026-11-22 02:00], 35% confident"))
	// /retract names the whole line, so it takes back one hour rather than both.
	retractedHour = startSession(family + [], [], [firstHour, secondHour, "/retract " + firstHour])
	h.check("retract takes back the hour its line names",
		retractedHour.session.facts.len == family.len + 1 and
			printed(retractedHour.answers.lines, "  retracted " + firstHour))
	// A question may name the moment it wants and the certainty it wants, since both are part of
	// what it asks; '#' stays a stored fact's own, since who answered is not something it asks.
	askedSure = startSession(family + [], [], ["is-parent-of(bill, ?p) ~ 100%"])
	h.check("a typed question may name the certainty it wants",
		printed(askedSure.answers.lines, "  is-parent-of(bill, tim)") and
			not holds(askedSure.answers.lines, "refused:"))
	askedCertain = startSession([t.SpoTriple.make("berlin", "has-precipitation", 4.1, null, 40)], [],
		["has-precipitation(berlin, ?mm) ~ ?c"])
	h.check("and asking for it as a variable answers with the reading's",
		printed(askedCertain.answers.lines, "  has-precipitation(berlin, 4.1) ~ 40%"))
	askedSourced = startSession(family + [], [],
		["is-parent-of(bill, ?p) # open-meteo/forecast 2026-11-22"])
	h.check("but a source is still a stored fact's own, and says so",
		printed(askedSourced.answers.lines,
			"  refused: is-parent-of(bill, ?p) # open-meteo/forecast 2026-11-22: " +
				"a question takes an '@' and a '~', and a constraint takes none"))
	// A constraint line is the other line that reads rather than stores: it is checked and
	// said true or false, so an annotation on one is as meaningless as on a question, and a
	// value in every field does not make the line a fact.
	checkedTimed = startSession(family + [], [], ["not-equal(tim, susan) @ 2019-04-01"])
	h.check("a typed constraint that carries an annotation is refused, and says why",
		printed(checkedTimed.answers.lines,
			"  refused: not-equal(tim, susan) @ 2019-04-01: a question takes an '@' and a '~', and a constraint takes none"))
	h.check("and it is neither checked nor stored",
		checkedTimed.session.facts.len == family.len and
			not printed(checkedTimed.answers.lines, "  false") and
			not printed(checkedTimed.answers.lines, "  true"))
	// The bare line still checks, so the refusal is the annotation's alone.
	checkedBare = startSession(family + [], [], ["not-equal(tim, susan)"])
	h.check("a typed constraint without one is still checked",
		printed(checkedBare.answers.lines, "  true"))

	// A rule is a line too, and it is the door most likely to be typed: its head and every
	// condition are asked the same question, and the answer says why rather than falling back
	// to the malformed-line message the rest of a rule gets.
	badHead = startSession(family + [], [], ["Parent-Of(?x, ?y) => is-parent-of(?x, ?y)"])
	h.check("a typed rule whose predicate is not a name is refused, and says why",
		holds(badHead.answers.lines, "a predicate is lower-case letters and digits, joined by '-'") and
			not holds(badHead.answers.lines, "malformed rule"))
	h.check("and no rule is stored from it", badHead.session.rules.len == 0)

	// A malformed line is refused, quoted, and the session carries on.
	stumbling = startSession(family + [], [],
		["is-parent-of(walter", "is-parent-of(walter, susan)", "is-parent-of(?p, susan)"])
	h.check("a bad line is refused with the line quoted",
		holds(stumbling.answers.lines, "malformed spo") and
			holds(stumbling.answers.lines, "is-parent-of(walter"))
	h.check("the session carries on after it",
		printed(stumbling.answers.lines, "  added is-parent-of(walter, susan)"))

	// ── A rule's own facts are asked for, not the query's shape ────────────

	// The uncle rule is the case where asking the query's own variable would end the
	// session by assertion: ?p is the uncle, so the report needs a parent of Susan and
	// a male sibling of that parent.
	uncleRule = rules.Rule.make(spo(v("x"), "is-uncle-of", v("y")),
		[spo(v("p"), "is-parent-of", v("y")), spo(v("x"), "is-sibling-of", v("p")),
			spo(v("x"), "has-gender", "male")])
	uncle = saying(family + [], [uncleRule],
		["is-uncle-of(?p, susan)", "george", "alfonso", "y"])
	uncleLines = uncle.answers.lines
	uncleAsked = uncle.answers.asked
	h.check("a rule's fact is asked for before the query's own shape",
		uncleAsked[1] == "  ?p' = ")
	h.check("the question says what the value is and which question needs it",
		uncle.answers.whys[1] == "the parent of susan, needed to answer is-uncle-of(?p, susan)")
	h.check("the fact being filled is shown above its question",
		printed(uncleLines, "  is-parent-of(?p', susan)"))
	h.check("that answer is added as a fact",
		printed(uncleLines, "  added is-parent-of(george, susan)"))
	h.check("the sibling condition follows, named against the parent just given",
		printed(uncleLines, "  is-sibling-of(?p, george)") and uncleAsked[2] == "  ?p = ")
	h.check("a fact with no variable left is offered instead of asked about",
		printed(uncleLines, "  has-gender(alfonso, male)") and
			uncleAsked[3] == "  add it? [y/N] ")
	h.check("yes adds it and the rules reach the answer from those facts",
		printed(uncleLines, "  added has-gender(alfonso, male)") and
			uncleLines[uncleLines.len - 1] == "  alfonso is uncle of susan")
	h.check("the offer says it is a confirmation, and which fact it would add",
		uncle.answers.kinds[3] == "confirm" and
			uncle.answers.facts[3] == "has-gender(alfonso, male)")
	h.check("a prompt for a value is not a confirmation", uncle.answers.kinds[1] == null)
	h.check("the query's own fact was never asserted", uncle.session.facts.len == 5)

	// Declining the offer leaves the knowledge base as it was.
	declined = startSession(family + [], [uncleRule],
		["is-uncle-of(?p, susan)", "george", "alfonso", "n"])
	h.check("no leaves the fact out", declined.session.facts.len == 4 and
		not holds(declined.answers.lines, "  added has-gender"))

	// A value given for a variable the rule introduces is progress, even when the rest of
	// that rule's conditions already hold: naming the sibling lets the next pass ask for the
	// one fact really missing, instead of the session giving up because nothing was added.
	apart = family + [spo("bill", "is-sibling-of", "george"), spo("bill", "has-gender", "male")]
	tangled = saying(apart + [], [uncleRule], ["is-uncle-of(bill, ?p)", "george", "zed", "quit"])
	h.check("a rule's fact is asked about for the variables it introduces",
		printed(tangled.answers.lines, "      is-parent-of(?p', ?p)") and
			tangled.answers.asked[1] == "  ?p' = ")
	h.check("naming the introduced variable carries the loop to the fact really missing",
		tangled.answers.asked[2] == "  ?p = " and
			printed(tangled.answers.lines, "  added is-parent-of(george, zed)") and
			tangled.answers.lines[tangled.answers.lines.len - 1] == "  bill is uncle of zed" and
			tangled.session.facts.len == 5)

	// A condition a rule already derives - not a stored fact, but provable from the rules -
	// is treated the same as one already stored: the fill does not offer to add it, and the
	// loop still reaches the one fact that is genuinely missing. Here bill and george are
	// derivably siblings, so only a child for george is missing.
	siblingRule = rules.Rule.make(spo(v("x"), "is-sibling-of", v("y")),
		[spo(v("p"), "is-parent-of", v("x")), spo(v("p"), "is-parent-of", v("y")),
			t.NotEqual.make(v("x"), v("y"))])
	// Two sets of parents keep is-parent-of(?p, ?y) open in the report, so the fill asks for the
	// sibling by name; oliver and clara are derivably siblings through henry, so once the
	// sibling is named the only fact still missing is a child for clara.
	kin = [spo("henry", "is-parent-of", "oliver"), spo("henry", "is-parent-of", "clara"),
		spo("walter", "is-parent-of", "bill"), spo("walter", "is-parent-of", "george"),
		spo("oliver", "has-gender", "male")]
	derivable = saying(kin + [], [siblingRule, uncleRule],
		["is-uncle-of(oliver, ?y)", "clara", "zed", "quit"])
	h.check("a derivable condition is not offered as a fact to add",
		not holds(derivable.answers.asked, "add it?"))
	h.check("and the loop still reaches the fact that is really missing",
		printed(derivable.answers.lines, "  added is-parent-of(clara, zed)") and
			derivable.answers.lines[derivable.answers.lines.len - 1] == "  oliver is uncle of zed")

	// An answer given under one line of a rule's block is carried to the next: ?p' = sam
	// turns the check below it into a fact with nothing left to fill, so it is kept.
	carried = startSession(apart + [], [uncleRule], ["is-uncle-of(bill, ?p)", "sam", "y"])
	h.check("an answer is carried to the next fact of the block",
		carried.answers.asked[1] == "  ?p' = " and
			carried.answers.asked[2] == "  add it? [y/N] " and
			printed(carried.answers.lines, "  added is-sibling-of(bill, sam)") and
			carried.session.facts.len == 5)

	// What was given is remembered for as long as the report stands, so the question that
	// comes round again shows the fact with the value in it and asks only what is left.
	remembered = saying(apart + [], [uncleRule],
		["is-uncle-of(bill, ?p)", "sam", "y", "alfonso"])
	h.check("a value given once is not asked for a second time",
		printed(remembered.answers.lines, "  is-parent-of(sam, ?p)") and
			remembered.answers.asked[3] == "  ?p = " and
			printed(remembered.answers.lines, "  added is-parent-of(sam, alfonso)") and
			remembered.answers.lines[remembered.answers.lines.len - 1] == "  bill is uncle of alfonso")
	// The block above reads the same way, so the report and the question agree.
	h.check("the report block shows the values already given",
		printed(remembered.answers.lines, "      is-parent-of(sam, ?p)"))
	// A fact the session can already prove needs nothing added, so the block stops asking
	// for it - though it lists it while it is still only a check.
	h.check("the report stops listing a fact the session holds",
		not holds(remembered.answers.lines, "      is-sibling-of(bill, sam)") and
			holds(remembered.answers.lines, "      is-sibling-of(bill, ?p')"))

	// ── The query's own shape is the last thing offered ─────────────────────

	// A rule in the knowledge base that cannot conclude this query leaves the query's
	// own shape as the only fact there is to ask about.
	unrelated = rules.Rule.make(spo(v("x"), "is-child-of", v("y")),
		[spo(v("y"), "is-parent-of", v("x"))])
	ownShape = startSession(family + [], [unrelated], ["is-parent-of(?p, susan)", "walter", "quit"])
	h.check("the query's own shape is asked when no rule can conclude it",
		ownShape.answers.asked[1] == "  ?p = " and
			printed(ownShape.answers.lines, "  added is-parent-of(walter, susan)"))

	// A goal with no variable at all is a fact to add, not a question to ask, so the
	// ranking above only ever decides between facts that still have one.
	settled = family + [spo("george", "is-parent-of", "susan")]
	asserted = startSession(settled + [], [uncleRule], ["is-uncle-of(zed, susan)"])
	h.check("a ground line is a fact, even when nothing proves it",
		printed(asserted.answers.lines, "  added is-uncle-of(zed, susan)"))

	// Answering by fiat is deliberate but still there: a whole fact typed where a value is
	// asked for is a fact, with the standing any typed fact has, and the question starts
	// again from it.
	fiat = saying(family + [], [uncleRule], ["is-uncle-of(bill, ?p)", "is-uncle-of(bill, zed)"])
	h.check("a fact typed instead of a value is added, and answers the question",
		printed(fiat.answers.lines, "  added is-uncle-of(bill, zed)") and
			fiat.answers.lines[fiat.answers.lines.len - 1] == "  bill is uncle of zed")

	// A line that parses but still holds a variable is neither a fact to add nor a value
	// to bind, so it is refused and the question is put again.
	refused = startSession(family + [], [],
		["is-parent-of(?p, susan)", "is-parent-of(walter, ?x)", "walter", "quit"])
	h.check("a fact-shaped line with a variable is refused at a value prompt",
		printed(refused.answers.lines,
			"  is-parent-of(walter, ?x) still holds a variable: type a value, or a fact without one") and
			refused.answers.asked.len == 4 and refused.answers.asked[2] == "  ?p = " and
			printed(refused.answers.lines, "  added is-parent-of(walter, susan)"))

	// ── --verbose gives the tree, --nlp says it ──────────────────────────

	// Without --nlp an answer is the fact it is, and the tree above it is the same form.
	verbose = startSession(family + [], [], ["is-parent-of(?p, susan)", "walter", "quit"], null, 1)
	h.check("a plain session says an answer as the fact it is",
		printed(verbose.answers.lines, "  is-parent-of(walter, susan)"))
	h.check("and prints the proof tree first",
		printed(verbose.answers.lines, "  is-parent-of(walter, susan)  => fact"))
	// The tree is the derivation, so it comes before the result it reaches: the answer is the
	// last line of the block, not the first.
	h.check("with the answer on a line under its tree",
		verbose.answers.lines.indexOf("  is-parent-of(walter, susan)  => fact") <
			verbose.answers.lines.indexOf("  is-parent-of(walter, susan)"))
	verboseRule = startSession(family + [], [], [ruleLine, "is-grandparent-of(bill, ?y)"], null, 1)
	h.check("a verbose answer names the rule behind it",
		holds(verboseRule.answers.lines, "  => rule is-grandparent-of(?x, ?y)"))

	// With --nlp the answer is a sentence and so is every line of the tree: the facts keep
	// their dashes opened, and the rule behind them is said the same way, from its head to
	// the conditions it asks for. A constraint has no sentence, so it stays as written.
	saidVerbose = saying(family + [], [], ["is-parent-of(?p, susan)", "walter", "quit"], null, 1)
	h.check("--nlp says the answer in words",
		printed(saidVerbose.answers.lines, "  walter is parent of susan"))
	h.check("and says the tree before it too",
		printed(saidVerbose.answers.lines, "  walter is parent of susan  => fact"))
	saidRule = saying(family + [], [], [ruleLine, "is-grandparent-of(bill, ?y)"], null, 1)
	h.check("a rule in a said tree reads as its own sentences",
		holds(saidRule.answers.lines,
			"  => rule ?x is grandparent of ?y => ?x is parent of ?p, ?p is parent of ?y"))

	// ── Slash commands ──────────────────────────────────────────────────────

	commands = startSession(family + [], [uncleRule],
		["/help", "/facts", "/rules", "/nope", "/exit", "is-parent-of(?p, susan)"])
	commandLines = commands.answers.lines
	h.check("/help lists every command",
		printed(commandLines, "  /exit  leave the session") and
			printed(commandLines, "  /undo  take back the last change") and
			printed(commandLines, "  /retract  take a stored fact out") and
			printed(commandLines, "  /rules  list the rules"))
	h.check("/help lists the save and load commands",
		printed(commandLines, "  /save-facts [FILE]  write the facts to their file, or to one named") and
			printed(commandLines, "  /load-facts [FILE]  replace the facts with a file's") and
			printed(commandLines, "  /save-schema [FILE]  write the schema to its file, or to one named"))

	// The block as the program itself prints it, pinned line for line: the first line is the
	// greeting the session gives before the loop, the nineteen after it are /help. The labels are
	// the library's and the notes are this host's, so this is where the two meet - a change to
	// either shows up here, rather than only in a run someone happens to be watching.
	pinned = startSession([], [], ["/help", "q"])
	h.check("the program's greeting and /help block are exactly these twenty lines",
		pinned.answers.lines == [
		"Type a fact, a question or a rule as 'head => conditions', or a value to see how it reads. /help lists the commands; /exit leaves.",
		"  /exit  leave the session",
		"  /help [NAME]  list these commands",
		"  /undo  take back the last change",
		"  /retract  take a stored fact out",
		"  /facts  list the facts",
		"  /conflicts  list the claims held twice and the questions answered two ways",
		"  /rules  list the rules",
		"  /mermaid [FILE]  draw the facts as Mermaid, or write them to a file",
		"  /forward [PREDICATE]  print what follows from the facts, or for one predicate",
		"  /why  name the weakest reading behind an answer",
		"  /verbose [ON|OFF]  show the proof tree before each answer, or stop showing it",
		"  /nlp [ON|OFF]  say answers as sentences, or as the facts they are",
		"  /save-facts [FILE]  write the facts to their file, or to one named",
		"  /load-facts [FILE]  replace the facts with a file's",
		"  /save-rules [FILE]  write the rules to their file, or to one named",
		"  /load-rules [FILE]  replace the rules with a file's",
		"  /save-schema [FILE]  write the schema to its file, or to one named",
		"  /load-schema [FILE]  replace the schema with a file's",
		"  /depth  say how deep the search goes",
	])

	// The line /help lists last is the program's own registration: src/session.ms adds /depth
	// through the library's call after the component commands the table was built from.
	depthed = startSession([], [], ["/depth", "q"])
	h.check("/depth says the depth the session searches to",
		printed(depthed.answers.lines, "  searching to depth 8"))
	h.check("/facts lists the facts it holds",
		printed(commandLines, "  2 facts") and printed(commandLines, "    is-parent-of(bill, tim)"))
	h.check("/rules lists the rules it holds",
		printed(commandLines, "  1 rule") and
			holds(commandLines, "    is-uncle-of(?x, ?y) => is-parent-of(?p, ?y)"))

	// ── The facts as a diagram ───────────────────────────────────────────────
	// /mermaid draws what the session holds through src/mermaid.ms, so a fact added at the
	// prompt is in the picture: a text object is an edge, and a value the schema types goes on
	// its subject's label rather than standing in the graph as a node of its own.

	typed = {"is-parent-of": ["text", "text"], "has-gender": ["text", "unique(male|female)"]}
	drew = startSession(family + [spo("tim", "has-gender", "male")], [], ["/mermaid", "q"],
		null, 0, typed)
	plot = drew.answers.lines
	h.check("/mermaid draws a flowchart of the facts it holds", printed(plot, "flowchart TD"))
	h.check("a text object is an edge between two nodes",
		printed(plot, "  bill -->|is parent of| tim"))
	h.check("a value the schema types goes on its subject's label",
		printed(plot, "  tim" + char(91) + char(34) + "Tim<br/>male" + char(34) + char(93)))
	h.check("and does not stand as a node of its own",
		not printed(plot, "  male" + char(91)))
	h.check("an unknown command is refused",
		printed(commandLines, "  no such command: /nope (/help lists them)"))
	h.check("/exit leaves before the next line is read", commands.answers.asked.len == 5)

	// ── What the facts imply ─────────────────────────────────────────────────
	// /forward runs the rules the other way round through src/rete.ms, so it prints a closure
	// rather than answering one question. The network behind it is kept between calls and
	// rebuilt when the session stops holding the world it was given, which is what the checks
	// after the first two are about.

	kin = [spo("walter", "is-parent-of", "bill"), spo("walter", "is-parent-of", "george"),
		spo("bill", "has-gender", "male"), spo("george", "has-gender", "male")]
	childOf = rules.Rule.make(spo(v("x"), "is-child-of", v("y")),
		[spo(v("y"), "is-parent-of", v("x"))])
	isMale = rules.Rule.make(spo(v("x"), "is-male", "male"), [spo(v("x"), "has-gender", "male")])

	closure = startSession(kin + [], [childOf, isMale], ["/forward", "/forward is-child-of",
		"/forward is-parent-of", "/forward nobody", "/forward NotAName"])
	said = closure.answers.lines
	h.check("/forward prints what follows from the facts",
		printed(said, "  4 facts follow from the 4 the session holds"))
	h.check("a derived fact is one of them", printed(said, "    is-child-of(bill, walter)"))
	h.check("/forward takes a predicate",
		printed(said, "  2 facts for is-child-of") and printed(said, "    is-child-of(george, walter)"))
	// The command prints what was *derived*: a fact the session was given is not a consequence
	// of anything, and /facts is where it is listed.
	h.check("a fact the session was given is not listed as a consequence",
		printed(said, "  nothing follows for is-parent-of"))
	h.check("a predicate no rule concludes follows from nothing",
		printed(said, "  nothing follows for nobody"))
	h.check("a name that is not a predicate is refused",
		holds(said, "a predicate is lower-case letters and digits, joined by '-': NotAName"))

	// An addition is carried by the network it already has: nothing is rebuilt, and the fact
	// that arrives completes what the first look had already worked out.
	grew = startSession([spo("walter", "is-parent-of", "bill")], [childOf],
		["/forward is-child-of", "is-parent-of(doris, bill)", "/forward is-child-of"])
	h.check("a closure before the fact arrives", printed(grew.answers.lines, "  1 fact for is-child-of"))
	h.check("and one larger after it", printed(grew.answers.lines, "  2 facts for is-child-of"))

	// A reading says when it holds, how sure it is and who answered it, and a conclusion drawn
	// from one speaks for it: /forward prints that annotation rather than a bare line at full
	// confidence, which is the claim the search would answer with.
	wet = t.SpoTriple.parse("has-precipitation(berlin, 4.1) @ 2026-11-22 ~ 40% # open-meteo/forecast 2026-11-22")
	wetRule = rules.Rule.make(spo(v("x"), "is-wet", "yes"),
		[spo(v("x"), "has-precipitation", v("p"))])
	annotatedClosure = startSession([wet], [wetRule], ["/forward is-wet"])
	h.check("/forward prints a conclusion with the window and certainty its reading gave it",
		printed(annotatedClosure.answers.lines, "    is-wet(berlin, yes) @ 2026-11-22 ~ 40%"))

	// Two certainties for one claim are two consequences, the way two derivations are two
	// answers: the line says which certainty it was drawn at, so neither one hides the other.
	twoCertainties = startSession([t.SpoTriple.parse("has-precipitation(berlin, 4.1) ~ 40%"),
		t.SpoTriple.parse("has-precipitation(berlin, 4.1) ~ 30%")], [wetRule], ["/forward is-wet"])
	h.check("two certainties for one claim print as two consequences",
		printed(twoCertainties.answers.lines, "    is-wet(berlin, yes) ~ 40%") and
			printed(twoCertainties.answers.lines, "    is-wet(berlin, yes) ~ 30%"))

	// A fact typed before the rule can conclude it is the session's while it is held, and the
	// conclusion is the chain's once it is retracted - so the answer after the /retract is a
	// closure, not an empty one.
	heldFirst = startSession([], [childOf],
		["is-child-of(bill, walter)", "is-parent-of(walter, bill)", "/forward is-child-of",
			"/retract is-child-of(bill, walter)", "/forward is-child-of"])
	h.check("/forward says nothing follows while the session holds the claim",
		printed(heldFirst.answers.lines, "  nothing follows for is-child-of"))
	h.check("and lists the conclusion once the fact holding it is retracted",
		printed(heldFirst.answers.lines, "  1 fact for is-child-of") and
			printed(heldFirst.answers.lines, "    is-child-of(bill, walter)"))

	// A removal is carried by the same network: the conclusions that stood on the fact are gone
	// from the world, and the network the session keeps is asked what it still believes rather
	// than built again - the joins check below is what says it was not rebuilt.
	retracted = startSession(kin + [], [childOf, isMale],
		["/retract is-parent-of(walter, george)", "/forward is-child-of", "/forward"])
	h.check("the closure loses a fact that was retracted",
		printed(retracted.answers.lines, "  1 fact for is-child-of") and
			not printed(retracted.answers.lines, "    is-child-of(george, walter)"))
	h.check("and the whole closure is counted without it",
		printed(retracted.answers.lines, "  3 facts follow from the 3 the session holds"))

	// What a change costs is what it touches: the network the session built is the one it
	// keeps, and a fact taken back is retracted rather than paid for by deriving it all again.
	// The joins are the measure - a second build of the same closure joins once more over.
	forwardJoins = function(factList, ruleList)
		"Every join the closure costs, which is what a network built twice costs twice of."
		net = reteModule.Rete.make(t, ruleList)
		net.add(factList)
		return net.stats.joins
	end function
	once = forwardJoins(kin + [], [childOf, isMale])
	cheap = startSession(kin + [], [childOf, isMale],
		["/forward is-male", "/retract has-gender(george, male)", "/forward is-male"])
	h.check("a fact taken back is retracted, not the closure derived again",
		cheap.session.network.stats.joins == once and
			printed(cheap.answers.lines, "  2 facts for is-male") and
			printed(cheap.answers.lines, "  1 fact for is-male"))

	// A rule is the change a network cannot take: its nodes are the rule's conditions, so a new
	// one is a new network rather than a change to this one.
	aunt = "is-aunt-of(?x, ?y) => is-parent-of(?p, ?y), is-sibling-of(?x, ?p), has-gender(?x, female)"
	rebuilt = startSession(kin + [], [childOf, isMale],
		["/forward is-uncle-of", aunt, "/forward is-uncle-of"])
	h.check("a rule added at the prompt builds a new network",
		rebuilt.session.network.stats.joins > once)

	// /undo reaches the same way: the fact it puts back or takes away is a change to the world.
	undone = startSession([], [childOf],
		["is-parent-of(walter, bill)", "/forward is-child-of", "/undo", "/forward is-child-of"])
	h.check("a closure follows a fact added at the prompt",
		printed(undone.answers.lines, "  1 fact for is-child-of"))
	h.check("and is rebuilt without one taken back again",
		printed(undone.answers.lines, "  nothing follows for is-child-of"))

	// The order is arrival order, which is the order /forward prints: a fact taken back leaves
	// the facts that stay where they were, and putting it back arrives again, so its conclusion
	// is listed last rather than in the place it had. The README says so, so this pins it.
	rearrived = startSession([], [childOf], ["is-parent-of(walter, bill)", "is-parent-of(doris, bill)",
		"/forward is-child-of", "/retract is-parent-of(walter, bill)", "/forward is-child-of",
		"is-parent-of(walter, bill)", "/forward is-child-of"])
	listed = []
	for entry in rearrived.session.network.derived
		listed.push(entry.fact.text)
	end for
	h.check("a fact put back is listed last by /forward",
		listed == ["is-child-of(bill, doris)", "is-child-of(bill, walter)"])

	// A fact the caller adds that a rule also concludes is theirs while they hold it, and the
	// rule's conclusion again when they take it back: the facts it stood on are still there, so
	// /forward keeps listing it.
	takens = startSession([spo("walter", "is-parent-of", "bill")], [childOf],
		["/forward is-child-of", "is-child-of(bill, walter)", "/forward is-child-of",
			"/retract is-child-of(bill, walter)", "/forward is-child-of"])
	h.check("a fact taken back still follows when a rule concludes it",
		takens.session.network.derived.len == 1 and takens.session.facts.len == 1)

	// A unique(...) field is corrected in place rather than appended, so the fact that would
	// have concluded is-male is replaced by one that concludes nothing.
	genders = {"has-gender": ["text", "unique(male|female)"]}
	corrected = startSession([spo("bill", "has-gender", "male")], [isMale],
		["/forward is-male", "has-gender(bill, female)", "/forward is-male"], null, 0, genders)
	h.check("a corrected value is not still concluded",
		printed(corrected.answers.lines, "  1 fact for is-male") and
			printed(corrected.answers.lines, "  nothing follows for is-male"))

	// A rule typed at the prompt is one the chain runs too, so the rules are compared along
	// with the facts before the network is kept.
	ruled = startSession([spo("walter", "is-parent-of", "bill")], [],
		["/forward is-child-of", "is-child-of(?x, ?y) => is-parent-of(?y, ?x)", "/forward is-child-of"])
	h.check("a rule typed at the prompt joins the chain",
		printed(ruled.answers.lines, "  nothing follows for is-child-of") and
			printed(ruled.answers.lines, "  1 fact for is-child-of"))

	// A chain that would keep growing stops at the network's ceiling, and the command says so:
	// an incomplete closure read as a whole one would be worse than no closure at all. The
	// session here holds more facts than a network takes, which reaches the same stop a rule
	// that builds a new value on every pass would.
	manyFacts = []
	for index in range(1, 20001)
		manyFacts.push(spo("person-" + str(index), "has-number", index))
	end for
		halting = startSession(manyFacts, [], ["/forward"])
	h.check("a chain that hits its ceiling says it stopped there",
		holds(halting.answers.lines, "the chain stopped at its ceiling of 20000 facts") and
			holds(halting.answers.lines, "so this is not all of what follows"))
	h.check("and the network the session keeps is the one that stopped",
		halting.session.network.halted == 1 and halting.session.network.facts.len == 20000)

	// The ceiling is a stop, not a verdict. Two facts taken out leave room again, and the network
	// the session keeps takes the fact it had refused, so the count it reached is a count of what
	// the chain holds now rather than a mark that it is finished for the run. The facts are handed
	// over a copy, since a session's history writes into the list it was given.
	recovering = startSession(manyFacts + [], [], ["/forward", "/retract has-number(person-1, 1)",
		"/retract has-number(person-2, 2)", "/forward"])
	h.check("a retraction that makes room takes the fact the ceiling refused",
		recovering.session.network.halted == 0 and recovering.session.network.facts.len == 19999)
	warnings = 0
	for line in recovering.answers.lines
		if line.indexOf("the chain stopped at its ceiling") != null then warnings = warnings + 1
	end for
	h.check("and the prompt stops saying it is not all of what follows", warnings == 1)

	// What the chain cannot run is named rather than left looking like a predicate nothing
	// follows for: the rule is a negation, and the search still answers through it.
	negating = rules.Rule.make(spo(v("x"), "is-only-child-of", v("y")),
		[spo(v("y"), "is-parent-of", v("x")), t.Not.make([spo(v("x"), "is-sibling-of", v("q"))])])
	negated = startSession(kin + [], [negating], ["/forward is-only-child-of"])
	h.check("a rule the chain cannot run is named",
		printed(negated.answers.lines, "  nothing follows for is-only-child-of") and
			holds(negated.answers.lines, "backward chaining still answers is-only-child-of"))

	// ── Claims the session holds twice ───────────────────────────────────────
	// A fact is identified by what it says and how sure it is, so a file holding one claim at two
	// certainties holds two facts: sameClaim counts the certainty, and /conflicts is where the
	// session says that out loud instead of leaving two lines to be noticed by eye. An answer
	// coming in again is the other case - claimFor compares it with sameClaimAt, the day read
	// decides the replacement, and the certainty decides two readings of one day - which
	// test/providers.ms pins in both directions.

	// The comparison is the one claimFor makes, with the certainty left out, so a claim at two
	// certainties is one claim to both and two moments are two.
	dryLow = t.SpoTriple.parse("has-precipitation(berlin, 4.1) @ 2026-11-23 ~ 40%")
	wetLow = t.SpoTriple.parse("has-precipitation(berlin, 4.1) @ 2026-11-22 ~ 40% # open-meteo/forecast 2026-11-22")
	wetHigh = t.SpoTriple.parse("has-precipitation(berlin, 4.1) @ 2026-11-22 ~ 90% # met/forecast 2026-11-22")
	h.check("a claim at two certainties is one claim, and two moments are two",
		t.sameClaimAt(wetLow, wetHigh) and not t.sameClaim(wetLow, wetHigh) and
			not t.sameClaimAt(wetLow, dryLow) and t.sameClaim(dryLow, dryLow))
	// The cheap guard every comparison of one fact with the whole session runs first: two facts are
	// apart only when a predicate or a subject differs as plain text, and a variable is never ruled
	// out by it - that is the full comparison's to judge.
	h.check("facts of two predicates or two subjects are apart, and one claim is not",
		t.apart(wetLow, t.SpoTriple.parse("has-temperature-2m(berlin, 4.1)")) and
			t.apart(wetLow, t.SpoTriple.parse("has-precipitation(paris, 4.1)")) and
			not t.apart(wetLow, wetHigh) and not t.apart(wetLow, dryLow))
	h.check("a variable predicate or subject is never ruled out by the guard",
		not t.apart(wetLow, t.SpoTriple.make("berlin", t.var("p"), 4.1)) and
			not t.apart(wetLow, t.SpoTriple.make(t.var("where"), "has-precipitation", 4.1)))
	apart = startSession([wetLow, wetHigh], [], ["/conflicts"])
	h.check("/conflicts names a claim the session holds more than once",
		printed(apart.answers.lines, "  1 claim the session holds more than once") and
			printed(apart.answers.lines, "    has-precipitation(berlin, 4.1) @ 2026-11-22"))
	h.check("and prints every reading of it, with its certainty and its service",
		printed(apart.answers.lines, "      " + wetLow.text) and
			printed(apart.answers.lines, "      " + wetHigh.text))
	// Two services answering one claim at one certainty are two lines a file can hold, and a
	// disagreement about who said it even though the number agrees.
	byTwo = [t.SpoTriple.parse("has-precipitation(berlin, 4.1) ~ 40% # open-meteo/forecast 2026-11-22"),
		t.SpoTriple.parse("has-precipitation(berlin, 4.1) ~ 40% # met/forecast 2026-11-22")]
	h.check("/conflicts reports one claim answered by two services",
		printed(startSession(byTwo, [], ["/conflicts"]).answers.lines,
			"  1 claim the session holds more than once"))
	// The moment is part of the claim, so two hours of one variable are two claims.
	hours = [wetLow, t.SpoTriple.parse("has-precipitation(berlin, 4.1) @ 2026-11-23 ~ 90%")]
	h.check("another moment is another claim",
		printed(startSession(hours, [], ["/conflicts"]).answers.lines,
			"  every claim the session holds, it holds once"))
	h.check("/conflicts says so when every claim is held once",
		printed(startSession(family + [], [], ["/conflicts"]).answers.lines,
			"  every claim the session holds, it holds once"))

	// ── Why an answer is as sure as it is ────────────────────────────────────
	// The confidence an answer carries is the weakest of the readings its body stood on, so
	// /why names that reading instead of leaving a reader to compare the numbers the proof
	// lists - and for a fact the session holds there is nothing behind it but itself.

	grand = t.parseRule("is-grandparent-of(?x, ?y) => is-parent-of(?x, ?p), is-parent-of(?p, ?y)")
	grandRule = rules.Rule.make(grand.head, grand.body)
	ancestry = [t.SpoTriple.parse("is-parent-of(bill, tim) ~ 40%"),
		t.SpoTriple.parse("is-parent-of(tim, anna) ~ 90%")]
	explained = startSession(ancestry, [grandRule], ["/why is-grandparent-of(bill, ?g)"])
	h.check("/why names the reading that set the answer's confidence",
		printed(explained.answers.lines, "  is-grandparent-of(bill, anna) ~ 40%") and
			printed(explained.answers.lines, "  weakest: is-parent-of(bill, tim) ~ 40%") and
			explained.answers.lines.indexOf("  is-grandparent-of(bill, anna) ~ 40%") <
				explained.answers.lines.indexOf("  weakest: is-parent-of(bill, tim) ~ 40%"))
	h.check("and does not name the surer reading beside it",
		not holds(explained.answers.lines, "weakest: is-parent-of(tim, anna)"))
	heldFact = startSession(ancestry, [grandRule], ["/why is-parent-of(bill, ?p)"])
	h.check("/why of a fact the session holds says the answer and no weakest reading",
		printed(heldFact.answers.lines, "  is-parent-of(bill, tim) ~ 40%") and
			not holds(heldFact.answers.lines, "weakest:"))
	h.check("/why with nothing to explain says so",
		printed(startSession(ancestry, [], ["/why is-parent-of(zed, ?p)"]).answers.lines,
			"  nothing answers is-parent-of(zed, ?p)"))
	h.check("/why needs a question",
		printed(startSession([], [], ["/why"]).answers.lines,
			"  /why needs a question, as /why is-uncle-of(bill, ?who)"))
	// The line asks rather than stores, so it carries what a question may and no more: a '#' is a
	// claim the line does not make, and it is refused here the way the prompt refuses it, while
	// the certainty a question names is part of what it asks.
	sure = startSession(ancestry, [grandRule], ["/why is-grandparent-of(bill, ?g) ~ 100%"])
	h.check("/why takes a line naming the certainty it wants",
		not holds(sure.answers.lines, "refused:"))
	sourced = startSession(ancestry, [grandRule],
		["/why is-grandparent-of(bill, ?g) # open-meteo/forecast 2026-11-22"])
	h.check("/why refuses a line carrying a source",
		printed(sourced.answers.lines,
			"  refused: is-grandparent-of(bill, ?g) # open-meteo/forecast 2026-11-22: /why takes a " +
				"question, and a question carries no '#'"))
	// The moment a question names is its own, so a '@' is taken rather than refused.
	momentary = [t.SpoTriple.parse("is-parent-of(bill, tim) @ 2026-11-22 ~ 40%"),
		t.SpoTriple.parse("is-parent-of(tim, anna) @ 2026-11-22 ~ 90%")]
	h.check("/why takes the moment the question names",
		printed(startSession(momentary, [grandRule],
			["/why is-grandparent-of(bill, ?g) @ 2026-11-22"]).answers.lines,
			"  weakest: is-parent-of(bill, tim) @ 2026-11-22 ~ 40%"))
	// --nlp says the answer and the reading under it both in words, since a tree of sentences with
	// one fact-shaped line at the bottom would be the flag abandoned halfway down the answer.
	spoken = saying(ancestry, [grandRule], ["/why is-grandparent-of(bill, ?g)"])
	h.check("--nlp says the weakest reading in words too",
		printed(spoken.answers.lines, "  bill is grandparent of anna, 40% confident") and
			printed(spoken.answers.lines, "  weakest: bill is parent of tim, 40% confident"))
	// A constraint is refused in the prompt's own words, which is the same message the prompt
	// gives a line that would store one: /why goes through refuseConstraint rather than saying
	// it again in its own vocabulary.
	h.check("/why refuses a constraint in the prompt's words",
		printed(startSession([], [], ["/why less-than-or-equal(3, 18)"]).answers.lines,
			"  refused: less-than-or-equal(3, 18): the predicate is a constraint, checked in a " +
				"rule body rather than stored or asked"))

	// ── A reading the session holds twice ────────────────────────────────────
	// A fact is identified by what it says and how sure it is, so a claim stated again at another
	// certainty is a second fact: /conflicts reports the pair on request, and this says it under
	// the answer that stands on one of them, where the percentage is read.

	twice = ancestry + [t.SpoTriple.parse("is-parent-of(bill, tim) ~ 90%")]
	// The answer stands on the 90% reading, which is the surer one and the one a claim answers
	// with, so 40% is the other one.
	h.check("an answer that stands on a claim held twice says so",
		printed(startSession(twice, [grandRule], ["is-grandparent-of(bill, ?g)"]).answers.lines,
			"  also held at 40%: is-parent-of(bill, tim)"))
	h.check("and says nothing when the claim is held at one certainty",
		not holds(startSession(ancestry, [grandRule], ["is-grandparent-of(bill, ?g)"]).answers.lines,
			"also held"))
	// The moment is part of the claim, so two hours of one variable are two claims and no line.
	hoursApart = [wetLow, t.SpoTriple.parse("has-precipitation(berlin, 4.1) @ 2026-11-23 ~ 90%")]
	h.check("two moments are two claims, and nothing is said",
		not holds(startSession(hoursApart, [], ["has-precipitation(berlin, ?p)"]).answers.lines,
			"also held"))
	// A fact the session holds twice stands on its own: ask for a value and each reading is an
	// answer, with one line under the first one said.
	h.check("a fact the session holds twice is said under the answer too",
		printed(startSession([wetLow, wetHigh], [], ["has-precipitation(berlin, ?p)"]).answers.lines,
			"  also held at 40%: has-precipitation(berlin, 4.1) @ 2026-11-22"))
	// --nlp says the claim in words, as it says every other fact. The certainties keep their numbers
	// rather than the sentence's 'confident', since the pair is the point of the line.
	h.check("--nlp says the claim in words as well",
		printed(saying(twice, [grandRule], ["is-grandparent-of(bill, ?g)"]).answers.lines,
			"  also held at 40%: bill is parent of tim"))

	// ── One question answered two ways ──────────────────────────────────────
	// Two services can answer one question at one moment with different values. The objects
	// differ, so it is not a claim held twice and certainty is not what is at stake: the values
	// are, and a rule will use whichever fact it meets first.

	labWarm = t.SpoTriple.parse("has-temperature(lab, 21.5) @ 2026-11-25 ~ 60% # other.local/reading 2026-11-25")
	labCold = t.SpoTriple.parse("has-temperature(lab, 19.0) @ 2026-11-25 ~ 80% # desk.local/reading 2026-11-25")
	disagree = startSession([labWarm, labCold], [], ["/conflicts"])
	h.check("/conflicts names a question the session answers two ways",
		printed(disagree.answers.lines, "  1 question the session answers two ways") and
			printed(disagree.answers.lines, "    has-temperature(lab, ?) @ 2026-11-25"))
	// One service's reading against another's is the case this is for; two lines written by hand
	// are not a disagreement, since a relation may hold more than one object at one moment.
	familyKin = [t.SpoTriple.parse("is-parent-of(henry, oliver) @ 2026-11-25"),
		t.SpoTriple.parse("is-parent-of(henry, clara) @ 2026-11-25")]
	h.check("two typed facts of one moment are not a disagreement",
		not holds(startSession(familyKin, [], ["/conflicts"]).answers.lines, "two ways"))
	h.check("and the prompt stays quiet about them too",
		not holds(startSession(familyKin, [], ["is-parent-of(henry, ?p)"]).answers.lines,
			"also held"))
	h.check("and prints both answers with their certainty and their service",
		printed(disagree.answers.lines, "      " + labWarm.text) and
			printed(disagree.answers.lines, "      " + labCold.text))
	// Two moments are two questions, even when their values differ.
	splitValues = [labWarm, t.SpoTriple.parse("has-temperature(lab, 19.0) @ 2026-11-26 ~ 80%")]
	h.check("another moment is another question",
		not holds(startSession(splitValues, [], ["/conflicts"]).answers.lines, "two ways"))
	// Both kinds in one report: a claim held twice, and a question answered two ways.
	bothKinds = startSession([wetLow, wetHigh, labWarm, labCold], [], ["/conflicts"])
	h.check("/conflicts reports both kinds at once",
		printed(bothKinds.answers.lines, "  1 claim the session holds more than once") and
			printed(bothKinds.answers.lines, "  1 question the session answers two ways"))
	// Under the answer: the value the answer passes over is named there too, once per question.
	contradicted = startSession([labWarm, labCold], [], ["has-temperature(lab, ?t)"])
	h.check("the prompt names the other answer under the answer",
		printed(contradicted.answers.lines, "  also held: " + labCold.text))

	// ── A disagreement said when it arrives ─────────────────────────────────
	// /conflicts answers when it is asked, and an answer names the readings it passed over.
	// Neither is where a person is when the second reading lands, so the arrival says it too -
	// and says it for a reading that will never be used, since only the most certain reading of a
	// claim answers. A service's facts are added the way a typed one is, so this is the same path
	// a contradicting reply takes.

	arrived = startSession([labWarm], [], [labCold.text])
	h.check("a reading that contradicts one the session holds says so when it arrives",
		printed(arrived.answers.lines, "  " + labCold.text +
			" answers that question another way: the session holds " + labWarm.text))
	h.check("and both readings are still held", arrived.session.facts.len == 2)
	h.check("two typed facts of one moment arrive quietly",
		not holds(startSession([], [], ["is-parent-of(henry, oliver) @ 2026-11-25",
			"is-parent-of(henry, clara) @ 2026-11-25"]).answers.lines, "another way"))
	// ── How many values a question takes is the schema's to say ─────────────
	// A predicate the schema declares says it: unique(...) on the value is one value per subject at
	// one moment, whoever stated the two, and a line without it is a list, whoever answered it. Only
	// an undeclared predicate falls back to "a service's readings of one moment are one value".
	listTypes = {"has-open-issue": ["text", "text"]}
	issueA = t.SpoTriple.parse("has-open-issue(person-a, AXS-1) # jira/open 2026-12-01")
	issueB = t.SpoTriple.parse("has-open-issue(person-a, AXS-2) # jira/open 2026-12-01")
	h.check("a service's list arrives quietly when the schema declares it without unique",
		not holds(startSession([issueA], [], [issueB.text], null, 0, listTypes).answers.lines, "another way"))
	h.check("and /conflicts does not call the list a disagreement",
		not holds(startSession([issueA, issueB], [], ["/conflicts"], null, 0, listTypes).answers.lines, "two ways"))
	h.check("an undeclared predicate keeps the reading rule",
		holds(startSession([issueA], [], [issueB.text]).answers.lines, "another way"))
	typedWarm = t.SpoTriple.parse("has-temperature(lab, 21.5) @ 2026-11-25")
	typedCold = t.SpoTriple.parse("has-temperature(lab, 19.0) @ 2026-11-25")
	oneValue = {"has-temperature": ["text", "unique(number)"]}
	h.check("a unique(...) value is one value even when both lines were typed",
		holds(startSession([typedWarm, typedCold], [], ["/conflicts"], null, 0, oneValue).answers.lines,
			"1 question the session answers two ways"))
	h.check("while the same two typed lines with no schema are two answers",
		not holds(startSession([typedWarm, typedCold], [], ["/conflicts"]).answers.lines, "two ways"))

	// ── A service's own predicates ──────────────────────────────────────────
	// A document's schema clause joins the session's types: the domain's own line wins, the first
	// document to declare a predicate is the one that stands, a line that cannot be held is left out
	// and said, and a saved schema is the domain's alone.
	adoptee = startSession([], [], [], null, 0, {"has-name": ["text", "text"]})
	adoptProblems = host.adoptServiceSchema(adoptee.session, [
		{"service": "jira", "schema": ["has-open-issue(text, text)", "has-name(text, unique(text))",
			"has-issue-status(text, unique(text))", "Not A Name(text, text)"]},
		{"service": "other", "schema": ["has-open-issue(text, unique(text))"]}])
	h.check("a service's schema lines join the session's types",
		adoptee.session.types["has-open-issue"] == ["text", "text"] and
			adoptee.session.types["has-issue-status"] == ["text", "unique(text)"])
	h.check("the domain's own line wins over a service's",
		adoptee.session.types["has-name"] == ["text", "text"])
	h.check("and a line that cannot be held is left out and said, by service",
		adoptProblems.len == 1 and adoptProblems[0].indexOf("jira: ") == 0)
	h.check("a saved schema holds the domain's lines and none of the services'",
		host.schemaLines(adoptee.session) == ["has-name(text, text)"])
	// A document's rules join the session's beside the domain's, are not saved with them, and answer:
	// the reader's own question reaches the service's person through the rule.
	ruleTaker = startSession([spo("session", "has-person", "person-a"), spo("person-a", "has-open-issue", "T-1")],
		[], [])
	ruleProblems = host.adoptServiceRules(ruleTaker.session, [{"service": "tracker", "rules": [
		"has-open-issue(session, ?issue) => and(has-person(session, ?me), has-open-issue(?me, ?issue))",
		"not a rule at all"]}])
	h.check("a service's rule joins the session's rules", ruleTaker.session.rules.len == 1)
	h.check("and a line that is not a rule is left out and said, by service",
		ruleProblems.len == 1 and ruleProblems[0].indexOf("tracker: ") == 0)
	h.check("a saved rules file holds the domain's rules and none of the services'",
		host.rulesLines(ruleTaker.session) == [])
	host.adoptServiceRules(ruleTaker.session, [{"service": "tracker", "rules": [
		"has-open-issue(session, ?issue) => and(has-person(session, ?me), has-open-issue(?me, ?issue))"]}])
	h.check("and the same rule brought twice is held once", ruleTaker.session.rules.len == 1)
	ruled = startSession([spo("session", "has-person", "person-a"), spo("person-a", "has-open-issue", "T-1")],
		ruleTaker.session.rules, ["has-open-issue(session, ?issue)"])
	h.check("the reader's question is answered through the service's rule",
		holds(ruled.answers.lines, "has-open-issue(session, T-1)"))

	unschemed = startSession([], [], [])
	unschemed.session.types = null
	host.adoptServiceSchema(unschemed.session, [{"service": "jira", "schema": ["has-open-issue(text, text)"]}])
	h.check("a session given no schema gains the services' lines and still has none to save",
		unschemed.session.types.hasIndex("has-open-issue") and
			host.schemaLines(unschemed.session) == "no schema to save")

	below = startSession([t.SpoTriple.parse("is-parent-of(bill, tim) ~ 90%")], [],
		["is-parent-of(bill, tim) ~ 40%"])
	h.check("a reading below the one that answers says it will not answer",
		printed(below.answers.lines, "  is-parent-of(bill, tim) ~ 40% does not answer: " +
			"is-parent-of(bill, tim) ~ 90% is the surer reading of it"))
	h.check("and a reading above the one held arrives quietly",
		not holds(startSession([t.SpoTriple.parse("is-parent-of(bill, tim) ~ 40%")], [],
			["is-parent-of(bill, tim) ~ 90%"]).answers.lines, "does not answer"))

	// ── What a claim held at several certainties counts as ──────────────────
	// Every reading stays held - /facts lists both, /conflicts reports the pair, the answer's line
	// names the other one - but a claim answers only at its most certain reading, so neither the
	// order a file puts two lines in nor the order two services replied in decides how sure an
	// answer is.

	surer = startSession(twice, [grandRule], ["is-grandparent-of(bill, ?g)"])
	h.check("a claim held at two certainties answers at the surer one",
		printed(surer.answers.lines, "  is-grandparent-of(bill, anna) ~ 90%"))
	// The same two readings the other way round: the answer does not move, so the order the facts
	// arrived in is not what picked the reading.
	otherWay = [t.SpoTriple.parse("is-parent-of(bill, tim) ~ 90%"),
		t.SpoTriple.parse("is-parent-of(tim, anna) ~ 90%"),
		t.SpoTriple.parse("is-parent-of(bill, tim) ~ 40%")]
	otherLines = startSession(otherWay, [grandRule], ["is-grandparent-of(bill, ?g)"]).answers.lines
	h.check("and does not depend on which reading was loaded first",
		printed(otherLines, "  is-grandparent-of(bill, anna) ~ 90%") and
			not holds(otherLines, "~ 40%"))
	// A tie at the top keeps both readings answering: two services at one certainty are two
	// sources, and neither is surer than the other.
	tied = [t.SpoTriple.parse("is-parent-of(bill, tim) ~ 40% # open-meteo/forecast 2026-11-22"),
		t.SpoTriple.parse("is-parent-of(bill, tim) ~ 40% # met/forecast 2026-11-22")]
	tiedLines = startSession(tied, [], ["is-parent-of(bill, ?p)"]).answers.lines
	h.check("a tie at the top answers as every reading of it",
		printed(tiedLines, "  is-parent-of(bill, tim) ~ 40% # open-meteo/forecast 2026-11-22") and
			printed(tiedLines, "  is-parent-of(bill, tim) ~ 40% # met/forecast 2026-11-22") and
			not holds(tiedLines, "also held"))
	// Answering at the top does not take the reading below it out of the session: the report still
	// has the pair to name.
	h.check("the reading below the top is still held, and still reported",
		printed(startSession(twice, [], ["/facts"]).answers.lines, "    is-parent-of(bill, tim) ~ 40%"))

	// ── Taking a fact back ───────────────────────────────────────────────────

	taken = startSession(family + [], [], ["is-parent-of(walter, susan)", "/undo", "/undo"])
	h.check("/undo takes back the fact just added",
		printed(taken.answers.lines, "  took back is-parent-of(walter, susan)"))
	h.check("the knowledge base loses it again", taken.session.facts.len == 2)
	h.check("/undo with nothing to take back says so",
		printed(taken.answers.lines, "  nothing to take back"))

	// ── Retracting a fact by name ────────────────────────────────────────────
	// /undo reaches only the last change; /retract names the fact to take out, wherever it
	// stands, so a fact learned long ago can go without unwinding everything after it.

	pulled = startSession(family + [], [], ["/retract is-parent-of(tim, anna)", "/facts"], null, 0,
		null, {})
	h.check("/retract takes the named fact out",
		printed(pulled.answers.lines, "  retracted is-parent-of(tim, anna)"))
	h.check("and the session holds only the other one",
		pulled.session.facts.len == 1 and pulled.session.facts[0].text == "is-parent-of(bill, tim)")
	h.check("/retract of a fact it does not hold says so",
		printed(startSession(family + [], [], ["/retract is-parent-of(bill, anna)"]).answers.lines,
			"  no such fact: is-parent-of(bill, anna)"))
	h.check("/retract needs a fact to take out",
		printed(startSession(family + [], [], ["/retract"]).answers.lines,
			"  /retract needs a fact, as /retract has-gender(zed, male)"))
	// A variable would say which facts to look for rather than which one to remove, so the
	// command refuses it instead of choosing one.
	h.check("/retract refuses a pattern",
		printed(startSession(family + [], [], ["/retract is-parent-of(?p, tim)"]).answers.lines,
			"  /retract takes a fact, not a pattern: is-parent-of(?p, tim)"))
	// Taking one out is a change like any other, so /undo puts it back where it stood.
	restored = startSession(family + [], [], ["/retract is-parent-of(bill, tim)", "/undo"])
	h.check("/undo puts a retracted fact back", restored.session.facts.len == 2 and
		restored.session.facts[0].text == "is-parent-of(bill, tim)")
	h.check("and says so", printed(restored.answers.lines, "  put is-parent-of(bill, tim) back"))

	// A fact can be taken out while a question is still asking, the way /undo can be used
	// there: the question is put again from the knowledge base the retraction left.
	midQuestion = startSession(family + [], [],
		["is-parent-of(?p, susan)", "/retract is-parent-of(tim, anna)", "walter"])
	h.check("a fact is retracted from inside a question",
		printed(midQuestion.answers.lines, "  retracted is-parent-of(tim, anna)"))
	h.check("and the question is put again", midQuestion.answers.asked.len == 4 and
		midQuestion.answers.asked[1] == "  ?p = " and midQuestion.answers.asked[2] == "  ?p = ")
	h.check("and the answer it is given completes it", midQuestion.session.facts.len == 2 and
		printed(midQuestion.answers.lines, "  added is-parent-of(walter, susan)"))
	// A name the session does not hold says so at the prompt and leaves the question where it
	// stands, rather than ending it over a typo.
	mistyped = startSession(family + [], [],
		["is-parent-of(?p, susan)", "/retract is-parent-of(bill, anna)", "bob"])
	h.check("a retraction the session cannot make leaves the question asking",
		printed(mistyped.answers.lines, "  no such fact: is-parent-of(bill, anna)") and
			mistyped.answers.asked.len == 4 and mistyped.answers.asked[2] == "  ?p = ")

	// The other prompt a question puts is the 'add it?' offer, and it answers the same two
	// commands - one helper, so a command cannot be honoured at one prompt and not the other.
	forty = t.parseRule("forty(?x, 40) => has-age(?x, 40)")
	addPrompt = startSession([spo("tim", "has-age", 24)], [rules.Rule.make(forty.head, forty.body)],
		["forty(tim, ?n)", "/retract has-age(tim, 24)", "y"])
	h.check("a fact is retracted from the add-it prompt too",
		printed(addPrompt.answers.lines, "  retracted has-age(tim, 24)"))
	h.check("and the offer is made again from what is left",
		addPrompt.answers.asked.len == 4 and
			addPrompt.answers.asked[1] == "  add it? [y/N] " and
			addPrompt.answers.asked[2] == "  add it? [y/N] " and
			printed(addPrompt.answers.lines, "  added has-age(tim, 40)"))

	// A wrong answer can be taken back while the session is still asking, and the
	// question is put again.
	wrong = startSession(family + [], [],
		["is-parent-of(walter, susan)", "is-aunt-of(?p, susan)", "/undo", "nina"])
	h.check("a wrong fact is taken back from inside a question",
		printed(wrong.answers.lines, "  took back is-parent-of(walter, susan)") and
			wrong.answers.asked[2] == "  ?p = " and wrong.answers.asked[3] == "  ?p = ")
	h.check("the question is asked again and answered",
		printed(wrong.answers.lines, "  added is-aunt-of(nina, susan)") and
			wrong.session.facts.len == 3)

	// ── Painting is the same style table, so it is opt-in the same way ──────

	mark = {"prompt": "<p>", "added": "<a>", "answer": "<n>", "warning": "<w>",
		"missing": "<m>", "normal": "</>"}
	painted = saying(family + [], [], ["is-parent-of(?p, susan)", "walter", "quit"], mark)
	h.check("a painted prompt opens and closes", painted.answers.asked[0] == "<p>? </>")
	// The report of what would answer a question has its own role, so a host that marks a
	// warning - a notebook marks a failed cell - can tell a report from a refusal.
	h.check("a painted gap report closes its line, in the report's role rather than a warning's",
		printed(painted.answers.lines, "<m>  no solution found at depth 8</>"))
	h.check("a painted added fact is marked as such",
		printed(painted.answers.lines, "<a>  added is-parent-of(walter, susan)</>"))
	h.check("a painted answer wraps the whole line",
		printed(painted.answers.lines, "<n>  walter is parent of susan</>"))

	// ── Numbers, and the schema a typed fact is held against ─────────────────

	// An age is stored as a number, so a number typed in a question has to meet one:
	// the prompt reads a field with the same term parser the loaders use.
	aged = saying([spo("bill", "has-age", 54)], [], ["has-age(?p, 54)"])
	h.check("a number typed in a question meets the fact it was stored as",
		printed(aged.answers.lines, "  bill has age 54"))

	ageTypes = {"has-age": ["text", "number"]}
	missed = startSession([spo("bill", "has-age", 54)], [], ["has-age(bill, twenty)"],
		null, 0, ageTypes)
	h.check("a fact that misses the schema is refused",
		printed(missed.answers.lines,
			"  refused: has-age(bill, twenty): the object should be a number"))
	h.check("and a refused fact is not stored", missed.session.facts.len == 1)
	fitted = startSession([], [], ["has-gender(walter, boy)"], null, 0,
		{"has-gender": ["text", "male|female"]})
	h.check("a value outside the schema's list is refused",
		printed(fitted.answers.lines, "  refused: has-gender(walter, boy): the object should be one of: male, female"))
	h.check("a fact that fits the schema is added",
		startSession([], [], ["has-age(tim, 24)"], null, 0, ageTypes).session.facts.len == 1)

	// Quotes promise text, so the digits an age needs have to be bare: the quoted line is
	// refused where a number belongs, in the words the fact would have been written in.
	quote = char(34)
	quotedAge = startSession([spo("bill", "has-age", 54)], [],
		["has-age(?a, " + quote + "27" + quote + ")"], null, 0, ageTypes)
	h.check("a quoted number is refused where a number belongs",
		printed(quotedAge.answers.lines,
			"  refused: has-age(?a, " + quote + "27" + quote + "): the object should be a number") and
			quotedAge.session.facts.len == 1)
	// The same quotes in a `text` field are what quotes are for: an all-digit house number is
	// the text it was written as, and the line it is added as says so.
	houseTypes = {"has-house-number": ["text", "text"]}
	house = startSession([], [], ["has-house-number(way/1, " + quote + "5" + quote + ")"],
		null, 0, houseTypes)
	h.check("a quoted number is added where text belongs, and kept as text",
		printed(house.answers.lines,
			"  added has-house-number(way/1, " + quote + "5" + quote + ")") and
			house.session.facts.len == 1 and house.session.facts[0].object == "5" and
			not (house.session.facts[0].object isa number))

	// The three date types are held at the prompt like any other, so a fact they take is
	// stored and one written to another shape is refused where it is typed.
	datedTypes = {"founded-on": ["text", "date"], "opens-at": ["text", "time"],
		"seen-at": ["text", "datetime"]}
	dated = startSession([], [], ["founded-on(acme, 2019-04-01)", "opens-at(acme, 09:30:00)",
		"seen-at(acme, 2019-04-01 09:30:00)"], null, 0, datedTypes)
	h.check("a date, a time and a datetime typed at the prompt are stored",
		dated.session.facts.len == 3 and
			printed(dated.answers.lines, "  added seen-at(acme, 2019-04-01 09:30:00)"))
	shortTime = startSession([], [], ["opens-at(acme, 09:30)"], null, 0, datedTypes)
	h.check("a time short of its seconds is refused at the prompt",
		printed(shortTime.answers.lines,
			"  refused: opens-at(acme, 09:30): the object should be a time") and
			shortTime.session.facts.len == 0)

	// ── A boolean or a list of values is chosen, not typed ──────────────────
	// The schema's type names the set, so the prompt lists it numbered and takes the
	// number beside the value itself. Text and numbers keep the prompt they always had.

	genderTypes = {"has-gender": ["text", "male|female"]}
	chosen = saying([], [], ["has-gender(zed, ?g)", "2"], null, 0, genderTypes)
	chosenLines = chosen.answers.lines
	h.check("an enum field is shown as a numbered list",
		printed(chosenLines, "  1) male") and printed(chosenLines, "  2) female"))
	h.check("typing a number picks that value",
		printed(chosenLines, "  added has-gender(zed, female)") and
			chosen.session.facts[0].text == "has-gender(zed, female)")
	h.check("and the chosen value answers the question",
		chosenLines[chosenLines.len - 1] == "  zed has gender female")

	// The value itself is still accepted, so the list is a shortcut rather than a gate.
	spoken = startSession([], [], ["has-gender(zed, ?g)", "female"], null, 0, genderTypes)
	h.check("the value itself can still be typed",
		printed(spoken.answers.lines, "  added has-gender(zed, female)"))

	// A word outside the list is refused at the prompt and asked for again, rather than
	// completing a fact the schema would refuse and ending the question with it.
	typo = startSession([], [], ["has-gender(zed, ?g)", "boy", "1"], null, 0, genderTypes)
	h.check("a value outside the list is refused where it is typed",
		printed(typo.answers.lines, "  boy is not one of: male, female"))
	h.check("and the question is put again until one of them is given",
		typo.answers.asked.len == 4 and typo.answers.asked[2] == "  ?g = " and
			printed(typo.answers.lines, "  added has-gender(zed, male)"))

	// A boolean is the same set of two words, in the order the schema names them.
	booleanTypes = {"is-adult": ["text", "boolean"]}
	boolean = startSession([], [], ["is-adult(tim, ?a)", "true"], null, 0, booleanTypes)
	h.check("a boolean field is offered true and false",
		printed(boolean.answers.lines, "  1) true") and
			printed(boolean.answers.lines, "  2) false"))
	h.check("typing the word picks it",
		printed(boolean.answers.lines, "  added is-adult(tim, true)"))

	// A text field is chosen from nothing, so it keeps the plain prompt.
	free = startSession([], [], ["is-parent-of(bill, ?c)", "tim"], null, 0,
		{"is-parent-of": ["text", "text"]})
	h.check("a text field is asked for without a list",
		not holds(free.answers.lines, "1) ") and
			printed(free.answers.lines, "  added is-parent-of(bill, tim)"))

	// A number field takes the digits typed at it as the number they spell, so the fact the
	// value completes is one the schema accepts, rather than "24" text it would refuse.
	numeric = startSession([], [], ["has-age(zed, ?n)", "24"], null, 0, ageTypes)
	h.check("a number field takes the digits as a number",
		printed(numeric.answers.lines, "  added has-age(zed, 24)") and
			numeric.session.facts[0].object isa number and
			numeric.session.facts[0].object == 24)

	// ── unique(...): one value per subject ──────────────────────────────────
	// The schema's one statement about how many values a pair takes, and the one check a
	// single term cannot answer: 17 fits an age and is still a second one for zed.

	uniqueAge = {"has-age": ["text", "unique(number)"]}
	again = startSession([spo("zed", "has-age", 24)], [], ["has-age(zed, 17)"], null, 0, uniqueAge)
	h.check("a second value takes the first one's place",
		printed(again.answers.lines, "  replaced has-age(zed, 24) with has-age(zed, 17)"))
	h.check("and the field still holds one value",
		again.session.facts.len == 1 and again.session.facts[0].text == "has-age(zed, 17)")
	// The place matters, because search tries facts in the order they are held: the corrected
	// fact stands where the one it replaced stood rather than moving to the end.
	ordered = startSession([spo("zed", "has-age", 24), spo("ann", "has-age", 30)], [],
		["has-age(zed, 40)"], null, 0, uniqueAge)
	h.check("a replacement stands where the fact it replaced stood",
		ordered.session.facts[0].text == "has-age(zed, 40)" and
			ordered.session.facts[1].text == "has-age(ann, 30)")
	// A replacement is a change like any other, so it can be taken back.
	corrected = startSession([spo("zed", "has-age", 24)], [], ["has-age(zed, 17)", "/undo"],
		null, 0, uniqueAge)
	h.check("/undo takes a replacement back",
		corrected.session.facts[0].text == "has-age(zed, 24)")
	h.check("and says what it put back",
		printed(corrected.answers.lines,
			"  took back has-age(zed, 17), putting has-age(zed, 24) back"))
	// The same value again is the fact already held, which the session says in its own
	// words, so the pair is never reported as a second one when it is the first one twice.
	same = startSession([spo("zed", "has-age", 24)], [], ["has-age(zed, 24)"], null, 0, uniqueAge)
	h.check("the same value again is already known, not a second one",
		printed(same.answers.lines, "  already known: has-age(zed, 24)") and
			same.session.facts.len == 1)
	other = startSession([spo("zed", "has-age", 24)], [], ["has-age(tim, 17)"], null, 0, uniqueAge)
	h.check("another subject is another pair", other.session.facts.len == 2)
	// A correction is only a correction if it is at least as certain: a guess does not take the
	// place of a fact the session was sure of, which is what a fuzzy reading would otherwise do.
	lessSure = startSession([t.SpoTriple.parse("has-age(zed, 24) ~ 90%")], [],
		["has-age(zed, 17) ~ 40%"], null, 0, uniqueAge)
	h.check("a less certain value does not take a surer one's place",
		printed(lessSure.answers.lines,
			"  kept has-age(zed, 24) ~ 90%: has-age(zed, 17) ~ 40% is less certain"))
	h.check("and the value it would have replaced is still the one held",
		lessSure.session.facts.len == 1 and lessSure.session.facts[0].text == "has-age(zed, 24) ~ 90%")
	surer = startSession([t.SpoTriple.parse("has-age(zed, 24) ~ 40%")], [],
		["has-age(zed, 17) ~ 90%"], null, 0, uniqueAge)
	h.check("a surer value does take a less certain one's place",
		surer.session.facts.len == 1 and surer.session.facts[0].text == "has-age(zed, 17) ~ 90%")
	equal = startSession([t.SpoTriple.parse("has-age(zed, 24) ~ 40%")], [],
		["has-age(zed, 17) ~ 40%"], null, 0, uniqueAge)
	h.check("and equal certainty still corrects the value",
		equal.session.facts[0].text == "has-age(zed, 17) ~ 40%")

	// ── A confidence floor ────────────────────────────────────────────────────
	// --min-confidence hides nothing: an answer below the floor is still answered, with the
	// percentage at the end of its line and a sentence saying it is a guess.
	sure = t.SpoTriple.parse("has-age(zed, 90) ~ 90%")
	guess = t.SpoTriple.parse("has-age(ann, 30) ~ 40%")
	ageQuestion = ["has-age(?p, ?n)"]
	quiet = startSession([sure, guess], [], ageQuestion, null, 0, uniqueAge)
	h.check("a run with no floor says nothing about how sure an answer is",
		not holds(quiet.answers.lines, "below the"))
	floored = startSession([sure, guess], [], ageQuestion, null, 0, uniqueAge, null, 0, 50)
	h.check("an answer below the floor is answered, and said in words to be a guess",
		printed(floored.answers.lines, "  has-age(ann, 30) ~ 40%") and
			printed(floored.answers.lines, "  answered at 40%, below the 50% floor"))
	h.check("and one above the floor is answered without the words",
		printed(floored.answers.lines, "  has-age(zed, 90) ~ 90%") and
			not printed(floored.answers.lines, "  answered at 90%, below the 50% floor"))
	atFloor = startSession([t.SpoTriple.parse("has-age(ann, 30) ~ 50%")], [], ageQuestion,
		null, 0, uniqueAge, null, 0, 50)
	h.check("an answer exactly at the floor is not below it",
		not holds(atFloor.answers.lines, "below the"))

	// ── A window a question names ─────────────────────────────────────────────
	// The window is one fact about the whole answer, so it is said once beneath the answers;
	// repeating it on every line would hide the certainty each reading holds itself.
	windowed = startSession([t.SpoTriple.parse("has-age(zed, 90) ~ 90%"),
		t.SpoTriple.parse("has-age(ann, 30) ~ 40%")], [], ["has-age(?p, ?n) ~ [?lo, ?hi]"],
		null, 0, uniqueAge)
	windowLines = windowed.answers.lines.join("\n")
	h.check("a window question answers with each reading's own certainty",
		printed(windowed.answers.lines, "  has-age(ann, 30) ~ 40%") and
			printed(windowed.answers.lines, "  has-age(zed, 90) ~ 90%"))
	h.check("and names the window once, beneath them",
		printed(windowed.answers.lines, "  the window it asked for: ?lo = 40%, ?hi = 90%"))
	h.check("and says it once, not once per answer",
		windowLines.indexOf("the window it asked for") ==
			windowLines.lastIndexOf("the window it asked for"))
	// A window is not something a fact can hold, so even with no variable in it the line is a
	// question - the one form of '~' that could otherwise be taken for a fact to store.
	groundWindow = startSession([sure, guess], [], ["has-age(zed, 90) ~ [80%, 95%]"],
		null, 0, uniqueAge)
	h.check("a written window with no variable is asked, not refused as a fact",
		printed(groundWindow.answers.lines, "  has-age(zed, 90) ~ 90%"))
	// A window belongs to the question; an answer states the certainty of its own reading, and a
	// reading that is sure says so by saying nothing.
	bareWindow = startSession([t.SpoTriple.parse("has-age(ann, 30)")], [],
		["has-age(?p, ?n) ~ [?lo, ?hi]"], null, 0, uniqueAge)
	h.check("a sure answer to a window question stays a bare fact",
		printed(bareWindow.answers.lines, "  has-age(ann, 30)") and
			not holds(bareWindow.answers.lines, "~ ["))
	h.check("and the window it asked for is still named",
		printed(bareWindow.answers.lines, "  the window it asked for: ?lo = 100%, ?hi = 100%"))

	// ── A rule that compares a certainty ──────────────────────────────────────
	// A condition reads '~' the way a question does, and a free end is the certainty of the
	// reading it stands on: one reading is one step of a rule, so the window a rule asks about is
	// that reading's own, which is what a comparison after it can read.
	bandFacts = [t.SpoTriple.parse("has-age(zed, 90) ~ 90%"),
		t.SpoTriple.parse("has-age(ann, 30) ~ 40%")]
	lowBand = rules.Rule.make(spo(v("p"), "in-low-band", "yes"), [
		t.SpoTriple.parse("has-age(?p, ?n) ~ [?lo, ?hi]"),
		t.constraintOf("less-than-or-equal(?lo, 50)")])
	banded = startSession(bandFacts + [], [lowBand], ["in-low-band(?p, ?v)", "/forward in-low-band"],
		null, 3, uniqueAge)
	h.check("a rule compares the certainty of the reading it stood on",
		printed(banded.answers.lines, "  in-low-band(ann, yes) ~ 40%"))
	h.check("and a reading surer than its comparison does not answer",
		not holds(banded.answers.lines, "in-low-band(zed"))
	h.check("the closure concludes the same reading",
		printed(banded.answers.lines, "    in-low-band(ann, yes) ~ 40%"))
	midBand = rules.Rule.make(spo(v("p"), "in-mid-band", "yes"),
		[t.SpoTriple.parse("has-age(?p, ?n) ~ [50%, 90%]")])
	mid = startSession(bandFacts + [], [midBand], ["in-mid-band(?p, ?v)"], null, 3, uniqueAge)
	h.check("a written window in a body keeps the readings inside it",
		printed(mid.answers.lines, "  in-mid-band(zed, yes) ~ 90%") and
			not holds(mid.answers.lines, "in-mid-band(ann"))

	// A value given at the prompt is set the same way one typed at the prompt is: a unique(...)
	// field's value is corrected rather than duplicated. Nobody has 30, so the question is open
	// on who does, and the person named for it already has an age of their own - which the
	// answer takes the place of, and the question is then answered by the fact it left.
	clash = saying([spo("zed", "has-age", 24)], [], ["has-age(?x, 30)", "zed"], null, 0, uniqueAge)
	h.check("a prompted value takes the field's old value out",
		printed(clash.answers.lines, "  replaced has-age(zed, 24) with has-age(zed, 30)"))
	h.check("and the question is answered by the fact it left",
		clash.answers.lines[clash.answers.lines.len - 1] == "  zed has age 30" and
			clash.session.facts.len == 1 and clash.session.facts[0].object == 30)

	// The wrapper says how many, not what, so a wrapped list is still the list the prompt
	// offers: unique(...) does not turn a choice back into a word to remember.
	wrapped = startSession([], [], ["has-gender(zed, ?g)", "2"], null, 0,
		{"has-gender": ["text", "unique(male|female)"]})
	h.check("a wrapped list is still offered as a list",
		printed(wrapped.answers.lines, "  1) male") and
			printed(wrapped.answers.lines, "  2) female"))
	h.check("and the choice is stored", wrapped.session.facts[0].text == "has-gender(zed, female)")

	// A question is held against the schema before it is searched, so a field already given
	// as a value that no fact could ever carry is refused at once: the search would find
	// nothing, and asking the question's own variable would only set up a fact the same
	// check refuses.
	asked = startSession([spo("bill", "has-age", 54)], [], ["has-age(?a, twenty)"],
		null, 0, ageTypes)
	h.check("a question whose value misses the schema is refused",
		printed(asked.answers.lines,
			"  refused: has-age(?a, twenty): the object should be a number"))
	h.check("and a refused question asks for nothing",
		asked.answers.asked.len == 2 and asked.answers.asked[1] == "? " and
			not holds(asked.answers.lines, "no solution"))

	// A value that completes a fact the schema refuses changes nothing, so the question
	// stops there rather than asking the same variable again.
	refused = startSession([], [], ["has-age(tim, ?n)", "twenty"], null, 0, ageTypes)
	h.check("a value that makes a refused fact is refused",
		printed(refused.answers.lines,
			"  refused: has-age(tim, twenty): the object should be a number"))
	h.check("and the question ends instead of asking again",
		refused.answers.asked.len == 3 and refused.answers.asked[2] == "? ")

	// A question may name its predicate with a variable, which no schema can type, so that
	// question is searched as it always was.
	open = startSession([], [], ["?p(?a, ?b)"], null, 0, ageTypes)
	h.check("a question with a variable predicate is not refused",
		not holds(open.answers.lines, "refused"))

	// A constraint's name is a shape a rule body checks, not a predicate a fact stores, so a line
	// with a value in every field is checked at the prompt and said true or false - and said in
	// the words a fact uses, since the schema knows true and false and not MiniScript's 1 and 0.
	checks = startSession([], [], ["less-than-or-equal(5, 3)", "less-than-or-equal(3, 5)",
		"not-equal(tim, bob)", "equal(24, 24)"])
	h.check("a ground constraint that does not hold says false",
		checks.answers.lines[1] == "  false")
	h.check("a ground constraint that holds says true", checks.answers.lines[2] == "  true")
	h.check("not-equal compares the two values", checks.answers.lines[3] == "  true")
	h.check("equal says the two are the same one", checks.answers.lines[4] == "  true")
	h.check("a check stores nothing", checks.session.facts.len == 0)
	// A comparison asked as a question is still refused before the search: no fact could ever
	// carry it, so the report and its prompts would only be asking for nonsense.
	openCheck = startSession([], [], ["less-than-or-equal(?n, 18)"])
	h.check("a constraint that still holds a variable is refused",
		printed(openCheck.answers.lines,
			"  refused: less-than-or-equal(?n, 18): the predicate is a constraint, checked in a rule body rather than stored or asked") and
			openCheck.answers.asked.len == 2 and not holds(openCheck.answers.lines, "no solution"))

	// years-since keeps the meaning the wiki gives it: its first field is a date and its second
	// is the whole years since it, so with both fields ground the prompt checks the count the way
	// a body does. The day is pinned, so the answer cannot change with the host's clock, and a
	// date the calendar does not have has no years at all, which a body reads as a failed check.
	savedToday = t.today
	t.today = {"year": 2026, "month": 11, "day": 21}
	since = startSession([], [], ["years-since(1948-03-14, 78)", "years-since(1948-03-14, 79)",
		"years-since(2019-02-30, 7)"])
	h.check("a ground years-since checks the years it counts",
		since.answers.lines[1] == "  true" and since.answers.lines[2] == "  false")
	h.check("a date the calendar does not have is a check that fails",
		since.answers.lines[3] == "  false")
	h.check("and a check stores nothing", since.session.facts.len == 0)
	sinceQuestion = startSession([], [], ["years-since(2019-04-01, ?n)"])
	h.check("a years-since that still holds a variable is refused",
		printed(sinceQuestion.answers.lines,
			"  refused: years-since(2019-04-01, ?n): the predicate is a constraint, checked in a rule body rather than stored or asked") and
			sinceQuestion.answers.asked.len == 2 and not holds(sinceQuestion.answers.lines, "no solution"))
	t.today = savedToday

	// ── A value typed on its own ─────────────────────────────────────────────
	// A line with no call and no pipe in it is one term, said back the way a fact would write
	// it, so the prompt is where a value's reading is checked before it goes into a fact.

	dq = char(34)
	inQuotes = function(text)
		return dq + text + dq
	end function
	echoed = startSession([], [], ["oliver", inQuotes("Dallas, TX"), "1e3", "?x"])
	h.check("a bare term is said back", echoed.answers.lines[1] == "  oliver")
	h.check("a quoted value is said back in the quotes it needs",
		echoed.answers.lines[2] == "  " + inQuotes("Dallas, TX"))
	h.check("a number is said back as the number it was read as",
		echoed.answers.lines[3] == "  1000")
	h.check("a variable is said back as a variable", echoed.answers.lines[4] == "  ?x")
	h.check("a value line stores nothing", echoed.session.facts.len == 0)
	// A line in brackets is a span rather than a value: it is read into a TimeSpan and said back
	// with the type it came back as, since a span keeps no text of its own to echo.
	spanned = startSession([], [], ["[2026-01-01, 2026-11-01]"])
	h.check("a bracketed line is read as a span",
		spanned.answers.lines[1] == "  TimeSpan 304d 00:00:00 [2026-01-01, 2026-11-01]")
	h.check("and a span line stores nothing", spanned.session.facts.len == 0)
	// A line that reads as a date, a time or a datetime is read before it is taken as text: the
	// reader is tried first, so the short shapes come back in the one full shape, and only a line
	// the reader refuses is said back as the text that was typed.
	moments = startSession([], [], ["2019-4-1 9:30", "2019-04-01", "09:30", "2026-13-01"])
	h.check("a short datetime is said back in its full shape",
		moments.answers.lines[1] == "  DateTime 2019-04-01 09:30:00")
	h.check("a date line is read as a DateTime",
		moments.answers.lines[2] == "  DateTime 2019-04-01")
	h.check("a clock on its own is read as a time",
		moments.answers.lines[3] == "  DateTime 09:30:00")
	h.check("a date the calendar does not have is still text",
		moments.answers.lines[4] == "  2026-13-01")
	h.check("and a DateTime line stores nothing", moments.session.facts.len == 0)
	// A line that is nearly a value is still read as a line, so a broken call keeps its message
	// rather than being echoed as text.
	stillBroken = startSession([], [], ["is-parent-of(bill"])
	h.check("a line with a call in it is still a fact or a question",
		holds(stillBroken.answers.lines, "malformed spo"))

	// ── Saving and loading the domain's components ──────────────────────────
	// The commands write what the session holds in the format the loaders read, so these
	// cases write real files under the temp folder and read them back.

	temp = "."
	if env.hasIndex("TEMP") then temp = env["TEMP"]
	if env.hasIndex("TMP") then temp = env["TMP"]
	scratch = function(name)
		"Where a case's file goes: the temp folder, under a name only this suite uses."
		return file.child(temp, "micro-expert-test-" + name)
	end function
	quoted = function(path)
		"A path as a command line holds it: quoted, so a temp folder with a space in it is one word."
		return "'" + path + "'"
	end function
	writeFile = function(path, lines)
		handle = file.open(path, "w")
		if handle isa error then return handle
		for line in lines
			handle.writeLine(line)
		end for
		handle.close
		return null
	end function
	readBack = function(path)
		lines = file.readLines(path)
		if lines isa error then return []
		return lines
	end function

	// /mermaid with a name writes the diagram and the picture drawn from it, and prints neither:
	// a name with no extension gets .mmd, and the picture takes the same name with .svg.
	place = scratch("mermaid")
	diagramFile = place + ".mmd"
	pictureFile = place + ".svg"
	drawnTo = startSession(family + [], [], ["/mermaid " + quoted(place)], null, 0, typed)
	diagramText = readBack(diagramFile)
	pictureText = readBack(pictureFile)
	file.delete(diagramFile)
	file.delete(pictureFile)
	h.check("/mermaid writes the diagram to the file it is given",
		diagramText.len > 0 and diagramText[0] == "flowchart TD")
	h.check("and the picture from the same diagram beside it",
		pictureText.len > 0 and pictureText[0][:4] == "<svg")
	h.check("saying what it wrote and drew",
		holds(drawnTo.answers.lines, "  wrote " + diagramText.len + " lines to " + diagramFile) and
			holds(drawnTo.answers.lines, "  drew " + pictureFile))
	h.check("and printing no diagram when it writes a file",
		not printed(drawnTo.answers.lines, "flowchart TD"))

	// A save with no name writes to the file the component came from.
	factsPath = scratch("facts.kb")
	savedFacts = startSession(family + [], [], ["/save-facts"], null, 0, null,
		{"facts": factsPath})
	written = readBack(factsPath)
	file.delete(factsPath)
	h.check("/save-facts writes the facts to their file", written.len == 2 and
		written[0] == "is-parent-of(bill, tim)" and written[1] == "is-parent-of(tim, anna)")
	h.check("and says how many it wrote",
		holds(savedFacts.answers.lines, "  wrote 2 facts to " + factsPath))

	// A name given at the prompt is used, with .kb added when it has no extension, and
	// becomes the file the next save writes.
	namedPath = scratch("named")
	named = startSession(family + [], [], ["/save-facts " + quoted(namedPath)], null, 0, null, {})
	namedFile = namedPath + ".kb"
	namedLines = readBack(namedFile)
	file.delete(namedFile)
	h.check("a name with no extension gets .kb", namedLines.len == 2)
	h.check("and becomes the facts file the session saves to",
		named.session.paths.facts == namedFile)

	// Loading replaces what the session holds, and what was loaded is the base /undo can
	// no longer reach past.
	loadedPath = scratch("loaded-facts.kb")
	writeFile(loadedPath, ["has-gender(walter, male)", "is-parent-of(walter, bill)"])
	loaded = startSession([], [], ["/load-facts " + quoted(loadedPath), "/undo"], null, 0, null, {})
	file.delete(loadedPath)
	h.check("/load-facts replaces the facts with the file's", loaded.session.facts.len == 2 and
		loaded.session.facts[1].text == "is-parent-of(walter, bill)")
	h.check("the loaded facts are the base /undo cannot reach past",
		printed(loaded.answers.lines, "  nothing to take back"))
	h.check("and it says what it read", holds(loaded.answers.lines, "  loaded 2 facts from "))

	// Rules are written as the data file spells them, with => between head and body.
	uncle = "is-uncle-of(?x, ?y) => is-parent-of(?p, ?y), is-sibling-of(?x, ?p), has-gender(?x, male)"
	unclePieces = t.parseRule(uncle)
	rulePath = scratch("rules.kb")
	savedRules = startSession(family + [], [rules.Rule.make(unclePieces.head, unclePieces.body)],
		["/save-rules"], null, 0, null, {"rules": rulePath})
	writtenRule = readBack(rulePath)
	file.delete(rulePath)
	h.check("/save-rules writes the rule as 'head => conditions'", writtenRule.len == 1 and
		writtenRule[0] == "is-uncle-of(?x, ?y) => is-parent-of(?p, ?y), is-sibling-of(?x, ?p), has-gender(?x, male)")
	h.check("and says how many rules it wrote",
		holds(savedRules.answers.lines, "  wrote 1 rule to "))

	// A loaded rule joins the search, which is the point of keeping the format writeable.
	rulePath = scratch("loaded-rules.kb")
	writeFile(rulePath, ["is-grandparent-of(?x, ?y) => is-parent-of(?x, ?p), is-parent-of(?p, ?y)"])
	loadedRules = saying(family + [], [],
		["/load-rules " + quoted(rulePath), "is-grandparent-of(bill, ?who)"], null, 0, null, {})
	file.delete(rulePath)
	h.check("/load-rules replaces the rules with the file's", loadedRules.session.rules.len == 1 and
		loadedRules.session.rules[0].text ==
			"is-grandparent-of(?x, ?y) => is-parent-of(?x, ?p), is-parent-of(?p, ?y)")
	h.check("and the loaded rule answers a question",
		printed(loadedRules.answers.lines, "  bill is grandparent of anna"))

	// A rule whose head the schema marks unique(...) has nowhere to refuse a second value,
	// since a fact a rule concludes is never added, so loading one is refused the way startup
	// refuses the schema that marks it: the session keeps the rules it had.
	uniqueHead = {"belongs-to-age-group": ["text", "unique(child|adult)"]}
	rulePath = scratch("unique-rules.kb")
	writeFile(rulePath, ["belongs-to-age-group(?x, child) => has-age(?x, ?n), less-than-or-equal(?n, 18)"])
	refusedRules = startSession(family + [], [], ["/load-rules " + quoted(rulePath)],
		null, 0, uniqueHead, {})
	file.delete(rulePath)
	h.check("/load-rules refuses a rule whose head the schema marks unique(...)",
		holds(refusedRules.answers.lines, "concluded by a rule"))
	h.check("and the session keeps the rules it had", refusedRules.session.rules.len == 0)

	// ── A condition whose predicate a fact names ─────────────────────────────
	// The pattern docs/wiki/kb-grammar.md documents, both ways in: a rule line typed at the
	// prompt and the same line read from a rules file. Each has its own reader, so each has to
	// answer the question the grammar page says the shape answers.
	namedFacts = [spo(1, "has-transition-name", "has-log-transition-to-1"),
		spo(0, "has-log-transition-to-1", 13),
		spo(1, "has-log-transition-to-1", 21)]
	namedLine = "has-log-transition-from(?from, ?log) => has-transition-name(1, ?name), " +
		"?name(?from, ?log)"
	typedName = startSession(namedFacts + [], [],
		[namedLine, "has-log-transition-from(?from, ?log)"])
	h.check("a rule typed at the prompt may name its condition's predicate",
		printed(typedName.answers.lines, "  has-log-transition-from(0, 13)") and
			printed(typedName.answers.lines, "  has-log-transition-from(1, 21)"))
	namedPath = scratch("named-rules.kb")
	writeFile(namedPath, [namedLine])
	fileNamed = startSession(namedFacts + [], [], ["/load-rules " + quoted(namedPath),
		"has-log-transition-from(?from, ?log)"])
	file.delete(namedPath)
	h.check("a rules file may name a condition's predicate too",
		printed(fileNamed.answers.lines, "  has-log-transition-from(0, 13)") and
			printed(fileNamed.answers.lines, "  has-log-transition-from(1, 21)"))
	h.check("and the file's rule is the line it held",
		fileNamed.session.rules.len == 1 and fileNamed.session.rules[0].text == namedLine)

	// ── What follows after a file replaces what the session holds ────────────
	// A file loaded over the facts or the rules is the change the network cannot carry as an
	// addition: the lines it was given are not there any more, so /forward is rebuilt from what
	// the session holds now rather than answering from the file before it. Each case looks
	// first, so there is a network to be wrong before the file arrives.

	reloadFactsPath = scratch("forward-facts.kb")
	writeFile(reloadFactsPath, ["is-parent-of(doris, tim)", "is-parent-of(doris, anna)"])
	reloaded = startSession([spo("walter", "is-parent-of", "bill")], [childOf],
		["/forward is-child-of", "/load-facts " + quoted(reloadFactsPath), "/forward is-child-of"])
	file.delete(reloadFactsPath)
	h.check("a closure before the facts are loaded over",
		printed(reloaded.answers.lines, "  1 fact for is-child-of"))
	h.check("/load-facts rebuilds it from the file's facts",
		printed(reloaded.answers.lines, "  2 facts for is-child-of") and
			printed(reloaded.answers.lines, "    is-child-of(tim, doris)"))
	kept = []
	for fact in reloaded.session.network.derivedOf("is-child-of")
		kept.push(fact.text)
	end for
	h.check("and the fact the file replaced is no longer concluded",
		holds(kept, "is-child-of(anna, doris)") and not holds(kept, "is-child-of(bill, walter)"))

	// A file over the facts is a diff like any other: what the file does not hold is retracted
	// with what stood on it, and what it does hold is added, so the closure is not derived
	// again from nothing.
	forwardLoadPath = scratch("forward-load.kb")
	writeFile(forwardLoadPath, ["is-parent-of(walter, bill)", "has-gender(george, male)"])
	forwardLoaded = startSession(kin + [], [childOf, isMale],
		["/forward is-uncle-of", "/load-facts " + quoted(forwardLoadPath), "/forward is-uncle-of"])
	file.delete(forwardLoadPath)
	h.check("/load-facts retracts and adds rather than deriving the closure again",
		forwardLoaded.session.network.stats.joins < 2 * forwardJoins(kin + [], [childOf, isMale]) and
			forwardLoaded.session.network.derivedOf("is-uncle-of").len == 0)

	// The rules are compared the same way, and a rule replaced by a file is not one the chain
	// still runs: the conclusions it gave are gone with it.
	reloadRulesPath = scratch("forward-rules.kb")
	writeFile(reloadRulesPath,
		["is-grandparent-of(?x, ?y) => is-parent-of(?x, ?p), is-parent-of(?p, ?y)"])
	reruled = startSession([spo("walter", "is-parent-of", "bill"), spo("bill", "is-parent-of", "tim")],
		[childOf], ["/forward is-child-of", "/load-rules " + quoted(reloadRulesPath),
			"/forward is-child-of", "/forward is-grandparent-of"])
	file.delete(reloadRulesPath)
	h.check("a closure before the rules are loaded over",
		printed(reruled.answers.lines, "  2 facts for is-child-of"))
	h.check("/load-rules rebuilds it from the file's rules",
		printed(reruled.answers.lines, "  nothing follows for is-child-of") and
			printed(reruled.answers.lines, "  1 fact for is-grandparent-of"))
	h.check("and the loaded rule is the one that concludes",
		printed(reruled.answers.lines, "    is-grandparent-of(walter, tim)") and
			reruled.session.network.derivedOf("is-child-of").len == 0)

	// A rules document has a body reader of its own, so a rule that names a certainty is loaded
	// through the file door and answered from: read, loaded, derived by the closure, and searched.
	bandPath = scratch("band-rules.kb")
	writeFile(bandPath, [
		"in-low-band(?p, yes) => has-age(?p, ?n) ~ [?lo, ?hi], less-than-or-equal(?lo, 50)"])
	bandedFile = startSession([t.SpoTriple.parse("has-age(zed, 90) ~ 90%"),
		t.SpoTriple.parse("has-age(ann, 30) ~ 40%")], [],
		["/load-rules " + quoted(bandPath), "/forward in-low-band", "in-low-band(?p, ?v)",
			"/forward in-low-band"], null, 3, uniqueAge)
	file.delete(bandPath)
	h.check("a rule file's body names a certainty", bandedFile.session.rules.len == 1)
	h.check("and the rule it loads is the one that concludes, in the closure and the search",
		printed(bandedFile.answers.lines, "    in-low-band(ann, yes) ~ 40%") and
			printed(bandedFile.answers.lines, "  in-low-band(ann, yes) ~ 40%"))
	h.check("and the surer reading the file's rule filters out does not answer",
		not holds(bandedFile.answers.lines, "in-low-band(zed"))

	// A condition names its moment the way a question does, so a rule says which hour its reading
	// has to hold for: the reading that covers it concludes, and the day's other one does not.
	hourFacts = [t.SpoTriple.parse("has-temperature-2m(berlin, 7.3) @ [2026-11-25 17:00, 2026-11-25 18:00]"),
		t.SpoTriple.parse("has-temperature-2m(berlin, 9.8) @ [2026-11-25 20:00, 2026-11-25 21:00]")]
	duskRule = rules.Rule.make(spo(v("t"), "cool-at-dusk", "yes"),
		[t.SpoTriple.parse("has-temperature-2m(berlin, ?t) @ 2026-11-25 17:30")])
	dusk = startSession(hourFacts + [], [duskRule],
		["cool-at-dusk(?t, ?v)", "/forward cool-at-dusk"], null, 3, uniqueAge)
	h.check("a rule's condition names the hour its reading has to hold for",
		holds(dusk.answers.lines, "cool-at-dusk(7.3, yes)") and
			not holds(dusk.answers.lines, "cool-at-dusk(9.8"))
	h.check("and the forward chain concludes that one reading, not the day's other",
		holds(dusk.answers.lines, "    cool-at-dusk(7.3, yes)") and
			not holds(dusk.answers.lines, "    cool-at-dusk(9.8"))

	// A rules document has a body reader of its own, so the moment is named through that door too:
	// read, loaded, derived by the closure, and searched.
	hourPath = scratch("hour-rules.kb")
	writeFile(hourPath, [
		"cool-at-dusk(?t, yes) => has-temperature-2m(berlin, ?t) @ 2026-11-25 17:30"])
	hourFile = startSession(hourFacts + [], [],
		["/load-rules " + quoted(hourPath), "cool-at-dusk(?t, ?v)"], null, 3, uniqueAge)
	file.delete(hourPath)
	h.check("a rule file's body names a moment", hourFile.session.rules.len == 1)
	h.check("and the reading it names is the one that answers",
		holds(hourFile.answers.lines, "cool-at-dusk(7.3, yes)") and
			not holds(hourFile.answers.lines, "cool-at-dusk(9.8"))

	// The same door with a negation scoped to the hour the conditions before it settle: the search
	// answers the hour that is dry, and the closure leaves the rule out rather than concluding an
	// absence it could not take back.
	dryPath = scratch("dry-rules.kb")
	writeFile(dryPath, [
		"is-dry(?p, yes) => and(has-temperature-2m(?p, ?t) @ ?now, less-than(?t, 10), " +
			"not(has-precipitation-2m(?p, ?mm) @ ?now))"])
	dryHours = [
		t.SpoTriple.make("berlin", "has-temperature-2m", 8, "[2026-11-22 17:00, 2026-11-22 18:00]"),
		t.SpoTriple.make("berlin", "has-temperature-2m", 9, "[2026-11-22 18:00, 2026-11-22 19:00]"),
		t.SpoTriple.make("berlin", "has-precipitation-2m", 0.4, "[2026-11-22 17:00, 2026-11-22 18:00]")]
	dried = startSession(dryHours + [], [], ["/load-rules " + quoted(dryPath),
		"is-dry(berlin, ?v)", "/forward is-dry"], null, 3, uniqueAge)
	file.delete(dryPath)
	h.check("a rule file's negation is scoped to the hour the body settled",
		dried.session.rules.len == 1 and
			printed(dried.answers.lines, "  is-dry(berlin, yes) @ [2026-11-22 18:00, 2026-11-22 19:00]"))
	h.check("and the closure says why it left that rule out",
		holds(dried.answers.lines, "backward chaining still answers is-dry") and
			holds(dried.answers.lines, "not(...)"))

	// A fold is the number doc-dbn's forward step needs: a body alone answers one fact per match,
	// and a rule sums or counts them into one. Both go through the same file door, and the chain
	// says why it left the rules out rather than dropping them.
	foldPath = scratch("fold-rules.kb")
	writeFile(foldPath, [
		"slice-weight(?s, ?total) => equal(?total, sum(?w, has-weight(?s, ?w)))",
		"slice-size(?s, ?n) => equal(?n, count(has-weight(?s, ?w)))",
		"slice-heaviest(?s, ?best) => equal(?best, max(?w, has-weight(?s, ?w)))"])
	totalled = startSession([t.SpoTriple.parse("has-weight(slice-1, 0.25)"),
		t.SpoTriple.parse("has-weight(slice-1, 0.5)"), t.SpoTriple.parse("has-weight(slice-2, 0.125)")],
		[], ["/load-rules " + quoted(foldPath), "/forward slice-weight", "slice-weight(slice-1, ?t)",
			"slice-weight(slice-2, ?t)", "slice-size(slice-1, ?n)", "slice-heaviest(?s, ?best)",
			"slice-heaviest(slice-2, ?best)", "slice-heaviest(slice-9, ?best)"], null, 0, null)
	file.delete(foldPath)
	h.check("a rule file folds a body into one total",
		printed(totalled.answers.lines, "  slice-weight(slice-1, 0.75)") and
			printed(totalled.answers.lines, "  slice-weight(slice-2, 0.125)"))
	h.check("and counts the proofs of one",
		printed(totalled.answers.lines, "  slice-size(slice-1, 2)"))
	h.check("and keeps the largest of a body's proofs, with the term that gave it",
		printed(totalled.answers.lines, "  slice-heaviest(slice-1, 0.5)"))
	h.check("while a subject the body settled has its own max",
		printed(totalled.answers.lines, "  slice-heaviest(slice-2, 0.125)"))
	h.check("and a max with nothing to take asks for the fact its body is waiting on",
		printed(totalled.answers.lines, "      has-weight(slice-9, ?w)"))
	// The group belongs to the answer rather than to the rule: asked with its subject free, the same
	// file answers once per subject and names each one.
	groupedPath = scratch("grouped-fold.kb")
	writeFile(groupedPath, [
		"slice-weight(?s, ?total) => equal(?total, sum(?w, has-weight(?s, ?w)))"])
	grouped = startSession([t.SpoTriple.parse("has-weight(slice-1, 0.25)"),
		t.SpoTriple.parse("has-weight(slice-1, 0.5)"), t.SpoTriple.parse("has-weight(slice-2, 0.125)")],
		[], ["/load-rules " + quoted(groupedPath), "slice-weight(?s, ?t)"], null, 0, null)
	file.delete(groupedPath)
	groupedLines = []
	for line in grouped.answers.lines
		if line.indexOf("  slice-weight(") == 0 then groupedLines.push(line)
	end for
	h.check("a grouped sum from a rule file answers one total per subject, each named",
		groupedLines.join("|") == "  slice-weight(slice-1, 0.75)|  slice-weight(slice-2, 0.125)")
	// Log space goes through the same door: two paths of a slice whose own probabilities are below
	// the smallest double still add up to a mass the prompt can read.
	loggedPath = scratch("logged-fold.kb")
	writeFile(loggedPath, [
		"slice-log-mass(?s, ?log) => equal(?log, log-sum-exp(?each, " +
			"and(is-to-slice(?edge, ?s), has-log-weight(?edge, ?each))))"])
	logged = startSession([
		t.SpoTriple.make("edge-0-to-1", "is-to-slice", 1),
		t.SpoTriple.make("edge-0-to-1", "has-log-weight", -800),
		t.SpoTriple.make("edge-1-to-1", "is-to-slice", 1),
		t.SpoTriple.make("edge-1-to-1", "has-log-weight", -800)],
		[], ["/load-rules " + quoted(loggedPath), "slice-log-mass(1, ?log)"], null, 0, null)
	file.delete(loggedPath)
	loggedLines = []
	for line in logged.answers.lines
		if line.indexOf("  slice-log-mass(") == 0 then loggedLines.push(line)
	end for
	h.check("a log-sum-exp from a rule file answers the mass at the prompt",
		loggedLines.join("|") == "  slice-log-mass(1, -799.306853)")
	// A rule file of CPT cells needs no loader for that either: the conversion is a call, so the
	// file logs its own probabilities and the fold adds them to a mass.
	probabilityPath = scratch("probability-fold.kb")
	writeFile(probabilityPath, [
		"slice-log-mass(?s, ?log) => equal(?log, log-sum-exp(?each, " +
			"and(is-to-slice(?edge, ?s), has-probability(?edge, ?p), " +
			"equal(?each, log(?p, e)))))",
		"slice-posterior(?edge, ?p) => and(has-probability(?edge, ?raw), " +
			"equal(?logmass, log-sum-exp(?each, and(has-probability(?other, ?p2), " +
			"equal(?each, log(?p2, e))))), " +
			"equal(?p, exp(subtract(log(?raw, e), ?logmass), e)))"])
	probability = startSession([
		t.SpoTriple.make("edge-0-to-1", "is-to-slice", 1),
		t.SpoTriple.make("edge-0-to-1", "has-probability", 0.5),
		t.SpoTriple.make("edge-1-to-1", "is-to-slice", 1),
		t.SpoTriple.make("edge-1-to-1", "has-probability", 0.25)],
		[], ["/load-rules " + quoted(probabilityPath), "slice-log-mass(1, ?log)",
			"slice-posterior(edge-0-to-1, ?p)", "slice-posterior(edge-1-to-1, ?p)"], null, 0, null)
	file.delete(probabilityPath)
	probabilityLines = []
	posteriorLines = []
	for line in probability.answers.lines
		if line.indexOf("  slice-log-mass(") == 0 then probabilityLines.push(line)
		if line.indexOf("  slice-posterior(") == 0 then posteriorLines.push(line)
	end for
	h.check("a rule file of plain probabilities answers its mass at the prompt",
		probabilityLines.join("|") == "  slice-log-mass(1, -0.287682)")
	// The posterior is the same file's second rule: a log over a log mass, brought back out by exp.
	h.check("and answers what share of the mass each edge carries, as a probability",
		posteriorLines.join("|") == "  slice-posterior(edge-0-to-1, 0.666667)|" +
			"  slice-posterior(edge-1-to-1, 0.333333)")

	// A fold is the body that used to conclude nothing about when, so its rule went unheard by a
	// question naming an hour: the fold's proof carries the readings it counted now, and the answer
	// shows the hour it holds for rather than being dropped by the filter.
	hourFoldPath = scratch("hour-fold.kb")
	writeFile(hourFoldPath, [
		"cold-count(?p, ?n) => equal(?n, count(and(has-temperature-2m(?p, ?t), less-than(?t, 10))))"])
	hourFoldFacts = [
		t.SpoTriple.make("berlin", "has-temperature-2m", 5, "[2026-11-22 17:00, 2026-11-22 18:00]"),
		t.SpoTriple.make("berlin", "has-temperature-2m", 6, "[2026-11-22 18:00, 2026-11-22 19:00]"),
		t.SpoTriple.make("berlin", "has-temperature-2m", 20, "[2026-11-22 19:00, 2026-11-22 20:00]")]
	foldedHour = startSession(hourFoldFacts + [], [],
		["/load-rules " + quoted(hourFoldPath), "cold-count(berlin, ?n) @ 2026-11-22 18:30",
			"cold-count(berlin, ?n)"], null, 3, null)
	file.delete(hourFoldPath)
	h.check("a fold-only rule file answers a question that names an hour",
		foldedHour.session.rules.len == 1 and
			printed(foldedHour.answers.lines,
				"  cold-count(berlin, 1) @ [2026-11-22 18:00, 2026-11-22 19:00]"))
	h.check("while the same question without an hour counts the whole day",
		printed(foldedHour.answers.lines,
			"  cold-count(berlin, 2) @ [2026-11-22 17:00:00, 2026-11-22 19:00:00]"))
	// The hour 18:30 holds one cold reading and one reading, so the two counts agree there and
	// nowhere else in the day: the answer proves both bodies read at it, and the report proves the
	// totals are compared rather than one of them ignored.
	pairedPath = scratch("paired-folds.kb")
	writeFile(pairedPath, [
		"as-many-cool(?p, yes) => equal(count(and(has-temperature-2m(?p, ?t), " +
			"less-than(?t, 10))), count(and(has-temperature-2m(?p, ?w))))"])
	pairedHour = startSession(hourFoldFacts + [], [],
		["/load-rules " + quoted(pairedPath), "as-many-cool(berlin, ?v) @ 2026-11-22 18:30",
			"as-many-cool(berlin, ?v)"], null, 3, null)
	file.delete(pairedPath)
	h.check("a rule file folding both sides of an 'equal' answers the hour, and not the day",
		printed(pairedHour.answers.lines,
				"  as-many-cool(berlin, yes) @ [2026-11-22 18:00, 2026-11-22 19:00]") and
			printed(pairedHour.answers.lines, "  no solution found at depth 8"))
	// The chain runs a fold now, so the rules it used to name as ones it could not run are the
	// facts it derives: a total and a count per subject, and the one best that a max over every
	// reading comes to when the rule names no subject to group by - the same answer the search
	// gives to the question that binds none.
	h.check("and the chain runs the fold rules it used to leave to the search",
		totalled.session.network.skipped.len == 0 and
			totalled.session.network.derivedOf("slice-weight").len == 2 and
			totalled.session.network.derivedOf("slice-size").len == 2 and
			totalled.session.network.derivedOf("slice-heaviest").len == 1)
	// A fold is a value a body names, so a line that is one alone has nowhere to go.
	h.check("a fold typed on its own is refused rather than stored or searched for",
		holds(startSession([], [], ["count(?w, has-weight(s, ?w))", "quit"]).answers.lines,
			"a fold stands in an 'equal'"))
	h.check("a max is one of the folds that refusal covers",
		holds(startSession([], [], ["max(?w, has-weight(s, ?w))", "quit"]).answers.lines,
			"a fold stands in an 'equal'"))

	// The same line typed at the prompt is the same hole, so it is refused there too rather
	// than added to a schema that has no place to enforce it.
	typedRule = startSession([], [],
		["belongs-to-age-group(?x, child) => has-age(?x, ?n), less-than-or-equal(?n, 18)"], null, 0, uniqueHead)
	h.check("a typed rule whose head the schema marks unique(...) is refused",
		holds(typedRule.answers.lines, "concluded by a rule") and typedRule.session.rules.len == 0)

	// The schema is written and read the same way, and a loaded one is used at once.
	schemaPath = scratch("schema.kb")
	savedSchema = startSession([], [], ["/save-schema"], null, 0,
		{"has-age": ["text", "number"]}, {"schema": schemaPath})
	writtenSchema = readBack(schemaPath)
	file.delete(schemaPath)
	h.check("/save-schema writes one predicate per line", writtenSchema.len == 1 and
		writtenSchema[0] == "has-age(text, number)")

	schemaPath = scratch("loaded-schema.kb")
	writeFile(schemaPath, ["has-age(text, number)"])
	loadedSchema = startSession([], [],
		["/load-schema " + quoted(schemaPath), "has-age(tim, twenty)"], null, 0, null, {})
	file.delete(schemaPath)
	h.check("/load-schema replaces the schema", loadedSchema.session.types.hasIndex("has-age") == 1)
	h.check("and the loaded schema refuses a fact that misses it",
		printed(loadedSchema.answers.lines,
			"  refused: has-age(tim, twenty): the object should be a number"))

	// A schema that marks a predicate the session's rules conclude unique(...) cannot be
	// enforced, since a derived fact is never added, so loading one is refused the way
	// startup refuses it: the session keeps the types it had rather than holding a line it
	// has nowhere to check.
	derivedPath = scratch("derived-schema.kb")
	writeFile(derivedPath, ["belongs-to-age-group(text, unique(child|adult))"])
	older = t.parseRule("belongs-to-age-group(?x, child) => has-age(?x, ?n), less-than-or-equal(?n, 18)")
	refusedSchema = startSession([], [rules.Rule.make(older.head, older.body)],
		["/load-schema " + quoted(derivedPath)], null, 0, {"has-age": ["text", "number"]}, {})
	file.delete(derivedPath)
	h.check("/load-schema refuses a unique(...) a rule leaves no place to enforce",
		holds(refusedSchema.answers.lines, "concluded by a rule"))
	h.check("and the session keeps the schema it had",
		refusedSchema.session.types.hasIndex("belongs-to-age-group") == 0 and
			refusedSchema.session.types.hasIndex("has-age") == 1)

	// A schema says what the facts already held have to be, so a pair it marks unique(...)
	// that the session already fills twice is refused rather than loaded into a knowledge
	// base that breaks it - the file cannot know what is held, which is why this is the
	// session's check and not the reader's.
	twicePath = scratch("twice-schema.kb")
	writeFile(twicePath, ["has-gender(text, unique(male|female))"])
	twice = startSession([spo("zed", "has-gender", "male"), spo("zed", "has-gender", "female")],
		[], ["/load-schema " + quoted(twicePath)], null, 0, {"has-gender": ["text", "male|female"]}, {})
	file.delete(twicePath)
	h.check("/load-schema refuses a schema the facts already break",
		holds(twice.answers.lines, "already taken"))
	h.check("and the session keeps the schema it had",
		twice.session.types["has-gender"][1] == "male|female")

	// What cannot be saved says why, and the session carries on.
	noSchema = startSession([], [], ["/save-schema"], null, 0, null,
		{"schema": scratch("empty.kb")})
	h.check("a session with no schema has nothing to save",
		printed(noSchema.answers.lines, "  no schema to save"))
	unset = startSession([], [], ["/save-facts"], null, 0, null, {})
	h.check("with no file set and none named, a save says how to name one",
		printed(unset.answers.lines, "  no facts file to use: name one, as /save-facts FILE"))
	missing = startSession([], [], ["/load-facts " + quoted(scratch("absent"))], null, 0, null, {})
	h.check("a missing file is reported and the session carries on",
		holds(missing.answers.lines, "  could not read ") and missing.answers.asked.len == 2)

	// A save builds its file under another name and swaps it in, so a write that fails
	// leaves the file that was already there whole. A folder where the temp file goes is
	// a write that cannot start.
	keptPath = scratch("kept-facts.kb")
	writeFile(keptPath, ["is-parent-of(bill, tim)"])
	blocked = keptPath + ".tmp"
	made = file.makedir(blocked)
	blockedSave = startSession(family + [], [], ["/save-facts"], null, 0, null, {"facts": keptPath})
	kept = readBack(keptPath)
	stillThere = file.info(blocked).isDirectory
	removed = file.delete(blocked)
	file.delete(keptPath)
	h.check("a failed save says so and leaves the old file whole",
		holds(blockedSave.answers.lines, "  could not write ") and kept.len == 1 and
			kept[0] == "is-parent-of(bill, tim)")
	h.check("and the folder that stood where the temp file goes is still there", stillThere == 1)

	// The name the old file is moved aside to is cleared for a file an interrupted swap
	// left there, but a folder at that name is nobody's leftover: the save cannot swap its
	// file in, says so, and leaves the folder and the old file where they are.
	oldPath = scratch("kept-old-facts.kb")
	writeFile(oldPath, ["is-parent-of(bill, tim)"])
	made = file.makedir(oldPath + ".old")
	oldBlocked = startSession(family + [], [], ["/save-facts"], null, 0, null, {"facts": oldPath})
	keptOld = readBack(oldPath)
	oldStillThere = file.info(oldPath + ".old").isDirectory
	removed = file.delete(oldPath + ".old")
	file.delete(oldPath)
	h.check("a folder where the old copy is moved aside to stays, and the save says why",
		holds(oldBlocked.answers.lines, "  could not write ") and oldStillThere == 1 and
			keptOld.len == 1 and keptOld[0] == "is-parent-of(bill, tim)")

	// A swap that cannot put its temp file in place puts the old one back: the session's
	// file is where it was, and no copy of it is left beside it. A temp file that is not
	// there is a swap that cannot finish.
	restorePath = scratch("restore-facts.kb")
	writeFile(restorePath, ["is-parent-of(bill, tim)"])
	putBack = library.swapIn(scratch("vanished"), restorePath)
	restored = readBack(restorePath)
	oldLeft = file.exists(restorePath + ".old")
	file.delete(restorePath)
	h.check("a swap that cannot finish puts the old file back", putBack isa error and
		restored.len == 1 and restored[0] == "is-parent-of(bill, tim)" and oldLeft == 0)

	// A save that works leaves neither the temp file nor the copy of the one it replaced.
	cleanPath = scratch("clean-facts.kb")
	startSession(family + [], [], ["/save-facts"], null, 0, null, {"facts": cleanPath})
	leftovers = file.exists(cleanPath + ".tmp") + file.exists(cleanPath + ".old")
	file.delete(cleanPath)
	h.check("a finished save leaves nothing else behind", leftovers == 0)

	// ── One unit per variable ───────────────────────────────────────────────
	// A typed unit is the same claim as a written one, and nothing converts one unit into
	// another, so a second unit for a variable is refused here as the loader refuses a file
	// that holds two.
	heldUnit = spo("temperature_2m", "has-unit", "celsius")
	units = startSession([heldUnit], [], ["has-unit(temperature_2m, fahrenheit)",
		"has-unit(temperature_2m, celsius)", "has-unit(?variable, ?unit)"])
	h.check("a second unit for a variable is a warning rather than a fact",
		holds(units.answers.lines, "has-unit(temperature_2m, fahrenheit) is a second unit for temperature_2m") and
			holds(units.answers.lines, "the session holds has-unit(temperature_2m, celsius)"))
	h.check("so the variable keeps the unit it had",
		units.session.facts.len == 1 and
			t.termText(units.session.facts[0].object) == "celsius")
	h.check("the same unit again is a claim already known",
		holds(units.answers.lines, "already known: has-unit(temperature_2m, celsius)"))
	h.check("and a question about the unit reads the one the session held",
		printed(units.answers.lines, "  has-unit(temperature_2m, celsius)"))

	// ── The entry's import order ─────────────────────────────────────────────
	// The library is bound to nothing inside this module: it is read out of the entry's globals
	// when this file loads, so a program that imports this module first hands it null and every
	// call through it fails - which is what the header above says, and why a host imports
	// "repl/repl" before it imports this module. No case can see that short of launching the
	// program, so main.ms's two lines are pinned as text, in order.

	entry = file.readLines(file.child("src", "main.ms"))
	// A string literal holds no escapes here, so the quote an import line ends in is char(34).
	quoteMark = char(34)
	libraryLine = "import " + quoteMark + "repl/repl" + quoteMark
	sessionLine = "import " + quoteMark + "session" + quoteMark
	libraryAt = null
	sessionAt = null
	for i in range(0, entry.len - 1)
		if entry[i].indexOf(libraryLine) == 0 and libraryAt == null then libraryAt = i
		if entry[i].indexOf(sessionLine) == 0 and sessionAt == null then sessionAt = i
	end for
	// Found and in order, so a missing import and a flipped one fail the same check and the name
	// still says what broke: the order.
	ordered = 0
	if libraryAt != null and sessionAt != null then
		if libraryAt < sessionAt then ordered = 1
	end if
	h.check("the main entry imports the repl library before the session module", ordered)

	// ── A reading says where it came from, and so does the answer ────────────
	// A service's fact carries the service and the day it was read, and a question about it
	// answers with the same line, so what the prompt shows can be written back to a file.
	readingTypes = {"has-temperature-2m": ["text", "number"]}
	readingHour = "[2026-11-22 00:00, 2026-11-22 01:00]"
	served = t.SpoTriple.make("berlin", "has-temperature-2m", 4.1, readingHour, 100,
		"open-meteo/forecast", "2026-11-22")
	asked = startSession([served], [], ["has-temperature-2m(berlin, ?t)"], null, 0, readingTypes)
	h.check("an answer names the service and the day the reading came from",
		printed(asked.answers.lines, "  has-temperature-2m(berlin, 4.1) @ " + readingHour +
			" # open-meteo/forecast 2026-11-22"))

	// ── A question names the hour it wants ─────────────────────────────────
	// '@' is part of the question rather than a note on a stored fact, so a reading is picked
	// by the hour it holds for instead of the day being taken whole and its annotations read.
	whenHour = "[2026-11-22 20:00, 2026-11-22 21:00]"
	whenFact = t.SpoTriple.make("berlin", "has-temperature-2m", 9.8, whenHour)
	whenTypes = {"has-temperature-2m": ["text", "number"]}
	whenAsked = startSession([whenFact], [], ["has-temperature-2m(berlin, ?t) @ ?when"],
		null, 0, whenTypes)
	h.check("a question names the hour, and the answer carries the one it holds for",
		printed(whenAsked.answers.lines, "  has-temperature-2m(berlin, 9.8) @ " + whenHour) and
			not holds(whenAsked.answers.asked, "  ?when = "))
	whenBody = startSession([whenFact], [],
		["and(has-temperature-2m(berlin, ?t) @ ?when, has-temperature-2m(berlin, ?t))"],
		null, 0, whenTypes)
	h.check("and a question written as a body names it the same way",
		printed(whenBody.answers.lines, "  has-temperature-2m(berlin, 9.8) @ " + whenHour))
	// A body that is the whole line has no goal to put the hour after, so it names one after the
	// body: every condition reads at that hour, and the day's other readings are not answers.
	dayHours = [
		t.SpoTriple.make("berlin", "has-temperature-2m", 8, "[2026-11-22 17:00, 2026-11-22 18:00]"),
		t.SpoTriple.make("berlin", "has-temperature-2m", 6, "[2026-11-22 18:00, 2026-11-22 19:00]"),
		t.SpoTriple.make("berlin", "has-temperature-2m", 20, "[2026-11-22 19:00, 2026-11-22 20:00]")]
	coldBody = "and(has-temperature-2m(berlin, ?t), less-than(?t, 10))"
	namedBody = startSession(dayHours, [], [coldBody + " @ 2026-11-22 18:30"], null, 0,
		whenTypes)
	h.check("a body line names one hour for the whole body",
		printed(namedBody.answers.lines,
			"  has-temperature-2m(berlin, 6) @ [2026-11-22 18:00, 2026-11-22 19:00]") and
			not holds(namedBody.answers.lines, "has-temperature-2m(berlin, 8)"))
	// A variable names each reading's own hour on a goal, and so names none here either: the body
	// stays as free as it would be with nothing after it, each condition holding at its own hour
	// rather than the two being held to one.
	spreadBody = [
		t.SpoTriple.make("berlin", "has-temperature-2m", 8, "[2026-11-22 17:00, 2026-11-22 18:00]"),
		t.SpoTriple.make("berlin", "has-humidity-2m", 70, "[2026-11-22 18:00, 2026-11-22 19:00]")]
	spreadTypes = {"has-temperature-2m": ["text", "number"],
		"has-humidity-2m": ["text", "number"]}
	askedWhen = startSession(spreadBody, [],
		["and(has-temperature-2m(berlin, ?t), has-humidity-2m(berlin, ?h)) @ ?when"], null, 0,
		spreadTypes)
	h.check("a variable for the hour names none, so each condition keeps its own",
		printed(askedWhen.answers.lines,
			"  has-temperature-2m(berlin, 8) @ [2026-11-22 17:00, 2026-11-22 18:00]") and
			printed(askedWhen.answers.lines,
				"  has-humidity-2m(berlin, 70) @ [2026-11-22 18:00, 2026-11-22 19:00]"))
	wholeDayBody = startSession(dayHours, [], [coldBody], null, 0, whenTypes)
	h.check("while the same body with no hour answers every cold reading",
		printed(wholeDayBody.answers.lines,
			"  has-temperature-2m(berlin, 8) @ [2026-11-22 17:00, 2026-11-22 18:00]") and
			printed(wholeDayBody.answers.lines,
				"  has-temperature-2m(berlin, 6) @ [2026-11-22 18:00, 2026-11-22 19:00]"))

	// ── The clock asked as an offset ───────────────────────────────────────
	// A question names its hour as a call: the clock, nine hours on, is the reading the span
	// covers. The clock is pinned, as the day is elsewhere, so it cannot drift.
	t.clock = "2026-11-22 11:45:00"
	offsetFacts = [
		t.SpoTriple.make("berlin", "has-temperature-2m", 7.3, "[2026-11-22 17:00, 2026-11-22 18:00]"),
		t.SpoTriple.make("berlin", "has-temperature-2m", 9.8, "[2026-11-22 20:00, 2026-11-22 21:00]")]
	offsetTypes = {"has-temperature-2m": ["text", "number"]}
	offsetAsked = startSession(offsetFacts, [],
		["and(has-temperature-2m(berlin, ?t) @ add-hours(has-time(session, ?now), 9))"], null, 0, offsetTypes)
	h.check("a question asks for the reading its clock call reaches",
		printed(offsetAsked.answers.lines,
			"  has-temperature-2m(berlin, 9.8) @ [2026-11-22 20:00, 2026-11-22 21:00]") and
			not printed(offsetAsked.answers.lines,
				"  has-temperature-2m(berlin, 7.3) @ [2026-11-22 17:00, 2026-11-22 18:00]"))
	// The session reads where the machine is from its facts, so a place's clock is the machine's
	// own there - and three hours from it needs no offset written by hand.
	// The place's clock is the machine's own there, so three hours is three hours on this clock.
	t.clock = "2026-11-22 17:45:00"
	placeSessionFacts = offsetFacts + [t.SpoTriple.make("session", "has-location", "berlin")]
	placeAsked = startSession(placeSessionFacts, [],
		["and(has-temperature-2m(berlin, ?t) @ add-hours(has-time(berlin, ?now), 3))"], null, 0, offsetTypes)
	h.check("a question asks for the hour at the place's own clock",
		printed(placeAsked.answers.lines,
			"  has-temperature-2m(berlin, 9.8) @ [2026-11-22 20:00, 2026-11-22 21:00]"))
	// A moment the body already settled is one asked for rather than a blank to fill: has-time
	// reads the clock into ?now, and '@ ?now' takes the reading that covers that moment instead of
	// taking every reading and moving ?now onto each in turn.
	nowAsked = startSession(offsetFacts, [],
		["and(has-time(session, ?now), has-temperature-2m(berlin, ?t) @ ?now)"], null, 0, offsetTypes)
	h.check("a moment the body already settled is asked for, not filled in",
		printed(nowAsked.answers.lines,
			"  has-temperature-2m(berlin, 7.3) @ [2026-11-22 17:00, 2026-11-22 18:00]") and
			not printed(nowAsked.answers.lines,
				"  has-temperature-2m(berlin, 9.8) @ [2026-11-22 20:00, 2026-11-22 21:00]"))
	// Two hourly readings meet at a moment, and the one that starts there is the reading for it:
	// both ends of a span count, so without that the seam would be answered twice.
	t.clock = "2026-11-22 18:00:00"
	seamFacts = [
		t.SpoTriple.make("berlin", "has-temperature-2m", 7.3, "[2026-11-22 17:00, 2026-11-22 18:00]"),
		t.SpoTriple.make("berlin", "has-temperature-2m", 8.1, "[2026-11-22 18:00, 2026-11-22 19:00]")]
	seamAsked = startSession(seamFacts, [],
		["and(has-time(session, ?now), has-temperature-2m(berlin, ?t) @ ?now)"], null, 0, offsetTypes)
	h.check("the moment two readings meet is answered by the one that starts there",
		printed(seamAsked.answers.lines,
			"  has-temperature-2m(berlin, 8.1) @ [2026-11-22 18:00, 2026-11-22 19:00]") and
			not printed(seamAsked.answers.lines,
				"  has-temperature-2m(berlin, 7.3) @ [2026-11-22 17:00, 2026-11-22 18:00]"))
	// The readings are not always listed in time order, so the answer must not depend on which
	// of the two is reached first.
	seamReversed = startSession([seamFacts[1], seamFacts[0]], [],
		["and(has-time(session, ?now), has-temperature-2m(berlin, ?t) @ ?now)"], null, 0, offsetTypes)
	h.check("and it answers the same however the two readings are listed",
		printed(seamReversed.answers.lines,
			"  has-temperature-2m(berlin, 8.1) @ [2026-11-22 18:00, 2026-11-22 19:00]") and
			not printed(seamReversed.answers.lines,
				"  has-temperature-2m(berlin, 7.3) @ [2026-11-22 17:00, 2026-11-22 18:00]"))
	// The newest reading still answers at its own closing end: the hour after it has not been
	// fetched, so nothing starts there to take the moment from it, and a question at the top of
	// the hour gets the last reading there is rather than nothing.
	t.clock = "2026-11-22 21:00:00"
	edgeAsked = startSession(offsetFacts, [],
		["and(has-time(session, ?now), has-temperature-2m(berlin, ?t) @ ?now)"], null, 0, offsetTypes)
	h.check("the newest reading answers at its own closing end",
		printed(edgeAsked.answers.lines,
			"  has-temperature-2m(berlin, 9.8) @ [2026-11-22 20:00, 2026-11-22 21:00]") and
			not printed(edgeAsked.answers.lines,
				"  has-temperature-2m(berlin, 7.3) @ [2026-11-22 17:00, 2026-11-22 18:00]"))

	// ── A conclusion holds for what its supports share ─────────────────────
	// A rule says what follows, not when: the readings its body stood on give the conclusion
	// its window. Two readings of one hour leave that hour; two that never meet leave the span
	// they cover, so the hour a reader can question is the one the rule reasoned over.
	icyTypes = {"has-temperature-2m": ["text", "number"], "has-precipitation": ["text", "number"],
		"has-icy-road": ["text", "yes|no"], "has-road-type": ["text", "text"]}
	icyRead = t.parseRule("has-icy-road(?p, yes) => and(has-temperature-2m(?p, ?t), less-than(?t, 0), has-precipitation(?p, ?mm), greater-than(?mm, 0))")
	icyRule = rules.Rule.make(icyRead.head, icyRead.body)
	frostHour = t.SpoTriple.make("berlin", "has-temperature-2m", -2.0, "[2026-11-22 17:00, 2026-11-22 18:00]")
	rainHour = t.SpoTriple.make("berlin", "has-precipitation", 1.2, "[2026-11-22 17:00, 2026-11-22 18:00]")
	oneHour = startSession([frostHour, rainHour], [icyRule],
		["has-icy-road(berlin, ?answer)"], null, 0, icyTypes)
	h.check("a conclusion over two readings of one hour holds for that hour",
		printed(oneHour.answers.lines,
			"  has-icy-road(berlin, yes) @ [2026-11-22 17:00, 2026-11-22 18:00]"))
	// Two hours that never meet leave the span they cover: nothing proves the road was icy
	// across it, but it is what the rule reasoned over and what a reader can question - where
	// the first reading's own hour answered for both.
	lateRain = t.SpoTriple.make("berlin", "has-precipitation", 0.4, "[2026-11-22 20:00, 2026-11-22 21:00]")
	apart = startSession([frostHour, lateRain], [icyRule],
		["has-icy-road(berlin, ?answer)"], null, 0, icyTypes)
	h.check("two readings that never meet leave the span they cover",
		printed(apart.answers.lines,
			"  has-icy-road(berlin, yes) @ [2026-11-22 17:00:00, 2026-11-22 21:00:00]"))
	// And the hour a question names is the hour its body reads, so an hour inside that span is no
	// answer: the two readings never shared one, which is what the span was standing in for.
	inSpan = startSession([frostHour, lateRain], [icyRule],
		["has-icy-road(berlin, ?answer) @ 2026-11-22 20:00"], null, 0, icyTypes)
	beyondSpan = startSession([frostHour, lateRain], [icyRule],
		["has-icy-road(berlin, ?answer) @ 2026-11-22 22:00"], null, 0, icyTypes)
	h.check("a question names the hour the body reads, so an hour it read nothing at is no answer",
		printed(inSpan.answers.lines, "  no solution found at depth 8"))
	h.check("and a question beyond the span is not either",
		printed(beyondSpan.answers.lines, "  no solution found at depth 8"))
	// Two windows that overlap leave what they overlap: the hours both readings cover.
	longFrost = t.SpoTriple.make("berlin", "has-temperature-2m", -1.0, "[2026-11-22 17:00, 2026-11-22 20:00]")
	longRain = t.SpoTriple.make("berlin", "has-precipitation", 0.8, "[2026-11-22 19:00, 2026-11-22 21:00]")
	overlap = startSession([longFrost, longRain], [icyRule],
		["has-icy-road(berlin, ?answer)"], null, 0, icyTypes)
	h.check("two windows that overlap leave what they share",
		printed(overlap.answers.lines,
			"  has-icy-road(berlin, yes) @ [2026-11-22 19:00:00, 2026-11-22 20:00:00]"))
	// Two hours that abut share no instant: the first stops where the second starts, so the
	// conclusion covers both rather than the seam between them.
	nextHour = t.SpoTriple.make("berlin", "has-precipitation", 0.4, "[2026-11-22 18:00, 2026-11-22 19:00]")
	abut = startSession([frostHour, nextHour], [icyRule],
		["has-icy-road(berlin, ?answer)"], null, 0, icyTypes)
	h.check("two readings that abut leave the span of both hours",
		printed(abut.answers.lines,
			"  has-icy-road(berlin, yes) @ [2026-11-22 17:00:00, 2026-11-22 19:00:00]"))
	// A body that also stands on a fact with no '@' is still timed by the reading it used: an
	// untimed fact says nothing about when rather than saying always.
	asphalt = t.SpoTriple.make("berlin", "has-road-type", "asphalt")
	roadRead = t.parseRule("has-icy-road(?p, yes) => and(has-temperature-2m(?p, ?t), less-than(?t, 0), has-road-type(?p, asphalt))")
	roadRule = rules.Rule.make(roadRead.head, roadRead.body)
	mixed = startSession([frostHour, asphalt], [roadRule],
		["has-icy-road(berlin, ?answer)"], null, 0, icyTypes)
	h.check("an untimed fact beside a reading leaves the reading's hour",
		printed(mixed.answers.lines,
			"  has-icy-road(berlin, yes) @ [2026-11-22 17:00, 2026-11-22 18:00]"))
	// The window a rule concluded is a reading like any other, so a rule standing on it gives
	// its own conclusion the window the two share.
	freezingRead = t.parseRule("has-freezing-hour(?p, yes) => and(has-temperature-2m(?p, ?t), less-than(?t, 0))")
	freezingRule = rules.Rule.make(freezingRead.head, freezingRead.body)
	snapRead = t.parseRule("has-cold-snap(?p, yes) => and(has-freezing-hour(?p, yes), has-precipitation(?p, ?mm), greater-than(?mm, 0))")
	snapRule = rules.Rule.make(snapRead.head, snapRead.body)
	snapTypes = {"has-temperature-2m": ["text", "number"], "has-precipitation": ["text", "number"],
		"has-freezing-hour": ["text", "yes|no"], "has-cold-snap": ["text", "yes|no"]}
	nested = startSession([frostHour, rainHour], [freezingRule, snapRule],
		["has-cold-snap(berlin, ?answer)"], null, 0, snapTypes)
	h.check("a rule standing on a concluded window keeps it",
		printed(nested.answers.lines,
			"  has-cold-snap(berlin, yes) @ [2026-11-22 17:00, 2026-11-22 18:00]"))

	// A place the machine is not at takes its clock from the offsets a service answered with -
	// the machine's own and the place's, moved by the difference - which is the fallback
	// has-time keeps for a place that is not here.
	t.clock = "2026-11-22 17:45:00"
	farFacts = [
		t.SpoTriple.make("session", "has-location", "home"),
		t.SpoTriple.make("home", "has-utc-offset", -21600),
		t.SpoTriple.make("berlin", "has-utc-offset", 7200),
		t.SpoTriple.make("berlin", "has-temperature-2m", 4.4, "[2026-11-23 04:00, 2026-11-23 05:00]")]
	farAsked = startSession(farFacts, [],
		["and(has-temperature-2m(berlin, ?t) @ add-hours(has-time(berlin, ?now), 3))"], null, 0, offsetTypes)
	h.check("a place the machine is not at takes its clock from how far the two stand from UTC",
		printed(farAsked.answers.lines,
			"  has-temperature-2m(berlin, 4.4) @ [2026-11-23 04:00, 2026-11-23 05:00]"))
	// An offset is a reading rather than a rule: a place may have moved its clocks twice a year
	// since the service answered, so a day-old offset is not a clock and the place has none, while
	// the machine's own clock - no offset at all - still answers for the place it is at.
	savedToday = t.today
	t.today = "2026-11-25"
	staleFacts = [
		t.SpoTriple.make("session", "has-location", "home"),
		t.SpoTriple.make("home", "has-utc-offset", -18000, null, 100, "open-meteo/forecast", "2026-11-24"),
		t.SpoTriple.make("berlin", "has-utc-offset", 7200, null, 100, "open-meteo/forecast", "2026-11-24")]
	staleAsked = startSession(staleFacts, [], ["has-time(berlin, ?now)"], null, 0, offsetTypes)
	h.check("a day-old offset is no clock at all",
		printed(staleAsked.answers.lines, "  no solution found at depth 8"))
	staleHome = startSession(staleFacts, [], ["has-time(home, ?now)"], null, 0, offsetTypes)
	h.check("while the machine's own clock, which is no offset, still answers where it is",
		not holds(staleHome.answers.lines, "no solution found"))
	t.today = savedToday
	// ── A reading converted, hour and all ───────────────────────────────
	// data/rules.kb carries both conversions, so this reads the file the program reads rather than
	// a copy of its line: Fahrenheit from the Celsius reading, and Celsius back from a Fahrenheit
	// value. A fact derived from an annotated one keeps its moment, so the hour the reading covers
	// comes through the conversion unchanged, and neither direction is stored anywhere.
	shipped = knowledge.loadRules(t, info(@knowledge.loadRulesAt).sourceLoc, "../data/rules.kb")
	conversions = []
	if not (shipped isa error) then
		for piece in shipped
			if piece.head.predicate == "has-fahrenheit-value" or
					piece.head.predicate == "has-celsius-value" then
				conversions.push rules.Rule.make(piece.head, piece.body)
			end if
		end for
	end if
	h.check("the conversion rules load from data/rules.kb, one for each direction",
		not (shipped isa error) and conversions.len == 2)
	celsiusReadings = [t.SpoTriple.make("berlin", "has-temperature-2m", 10.4,
		"[2026-11-25 15:00, 2026-11-25 16:00]")]
	converted = startSession(celsiusReadings, conversions,
		["has-fahrenheit-value(berlin, ?f) @ ?when"], null, 0, offsetTypes)
	h.check("a Celsius reading converts to Fahrenheit with the hour it covers",
		printed(converted.answers.lines,
			"  has-fahrenheit-value(berlin, 50.72) @ [2026-11-25 15:00, 2026-11-25 16:00]"))
	fahrenheitValues = [t.SpoTriple.make("berlin", "has-fahrenheit-value", 50.72,
		"[2026-11-25 15:00, 2026-11-25 16:00]")]
	backAgain = startSession(fahrenheitValues, conversions,
		["has-celsius-value(berlin, ?c) @ ?when"], null, 0, offsetTypes)
	h.check("and a Fahrenheit value converts back to Celsius with the same hour",
		printed(backAgain.answers.lines,
			"  has-celsius-value(berlin, 10.4) @ [2026-11-25 15:00, 2026-11-25 16:00]"))
	// A rule's answer is picked by the same settled moment: the conversion carries the hour the
	// reading covers through, so '@ ?now' takes only the reading the clock stands in.
	t.clock = "2026-11-25 15:30:00"
	hourly = [
		t.SpoTriple.make("berlin", "has-temperature-2m", 10.4, "[2026-11-25 15:00, 2026-11-25 16:00]"),
		t.SpoTriple.make("berlin", "has-temperature-2m", 3.2, "[2026-11-25 20:00, 2026-11-25 21:00]")]
	nowConverted = startSession(hourly, conversions,
		["and(has-time(session, ?now), has-fahrenheit-value(berlin, ?f) @ ?now)"], null, 0, offsetTypes)
	h.check("and a derived reading is picked by the moment the body settled",
		printed(nowConverted.answers.lines,
			"  has-fahrenheit-value(berlin, 50.72) @ [2026-11-25 15:00, 2026-11-25 16:00]") and
			not printed(nowConverted.answers.lines, "has-fahrenheit-value(berlin, 37.76)"))
	t.clock = null
	// The shipped pair cancels exactly rather than landing a hair off, because the rule back rounds
	// the value it works out: 50.72 out of 10.4 comes back as 10.4 and not 10.400000000000006.
	shippedBack = t.proveGoals(t.SpoTriple.parse("has-celsius-value(berlin, ?c)"),
		fahrenheitValues, conversions, 2)
	h.check("and the shipped pair cancels exactly, the way back rounding what it works out",
		shippedBack.len == 1 and shippedBack[0].binds["c"] == 10.4)
	// The time is not a fact a session keeps, so a line that would store it is refused.
	clockStored = startSession([], [], ["has-time(session, 2026-11-22 11:45:00)"], null, 0, {})
	refusedClock = null
	for line in clockStored.answers.lines
		if line[:24] == "  refused: has-time(sess" then refusedClock = line
	end for
	h.check("the clock is refused as a fact to store",
		refusedClock != null and refusedClock.indexOf("reads the clock") != null and
			clockStored.session.facts.len == 0)
	// Arithmetic reads no clock, so a line that is only one of its calls has an answer rather than
	// a refusal: the four basic operations, round, log and exp are worked out where they are typed.
	values = startSession([], [], ["add(3, 5)", "divide(3, 5)", "multiply(3, 6)",
		"subtract(6, 3)", "round(2.567, 2)", "add(multiply(2, 3), divide(9, 3))",
		"log(0.25, 2)", "exp(0, e)"], null, 0, {})
	h.check("a line that is only arithmetic is answered, the numbers it is given being all it reads",
		printed(values.answers.lines, "  8") and printed(values.answers.lines, "  0.6") and
			printed(values.answers.lines, "  18") and printed(values.answers.lines, "  3") and
			printed(values.answers.lines, "  2.57") and printed(values.answers.lines, "  9") and
			printed(values.answers.lines, "  -2") and printed(values.answers.lines, "  1"))
	h.check("and none of it is kept as a fact the session holds", values.session.facts.len == 0)
	noValue = startSession([], [], ["add(?x, 5)", "divide(3, 0)"], null, 0, {})
	h.check("while a call holding a variable or dividing by zero has no value to give",
		printed(noValue.answers.lines, "  add(?x, 5): a call is answered rather than stored, " +
			"and this one has no value to give") and
		printed(noValue.answers.lines, "  divide(3, 0): a call is answered rather than stored, " +
			"and this one has no value to give") and noValue.session.facts.len == 0)
	t.clock = null
	t.clock = null
end function
