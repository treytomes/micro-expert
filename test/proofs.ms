// Cases for answering a goal: one fact proved two ways, and the proof trees.

run = function(t, rules, h)
	"Checks answer merging and proof trees, against the shared copies in t and rules."
	spo = function(s, p, o)
		return t.SpoTriple.make(s, p, o)
	end function
	v = function(name)
		return t.var(name)
	end function
	rule = function(head, body)
		return rules.Rule.make(head, body)
	end function
	answerText = function(goal, answer)
		return t.substitute(goal, answer.binds).text
	end function

	// ── One fact, two derivations ───────────────────────────────────────────

	family = [
		spo("bill", "parent", "susan"),
		spo("bill", "guardian", "susan"),
		spo("susan", "parent", "tim"),
	]
	childFromParent = rule(spo(v("x"), "child", v("y")), [spo(v("y"), "parent", v("x"))])
	childFromGuardian = rule(spo(v("x"), "child", v("y")), [spo(v("y"), "guardian", v("x"))])
	childRules = [childFromParent, childFromGuardian]

	who = spo(v("x"), "child", v("y"))
	answers = t.proveGoals(who, family, childRules, 4)

	h.check("one entry per answer", answers.len == 2)
	h.check("first answer", answerText(who, answers[0]) == "child(susan, bill)")
	h.check("second answer", answerText(who, answers[1]) == "child(tim, susan)")
	h.check("both derivations kept", answers[0].reasons.len == 2)
	h.check("derivation one is the parent rule", answers[0].reasons[0].rule.text == childFromParent.text)
	h.check("derivation two is the guardian rule", answers[0].reasons[1].rule.text == childFromGuardian.text)
	h.check("the single answer keeps one derivation", answers[1].reasons.len == 1)

	lines = t.proofLines(answers[0], "")
	h.check("tree renders every derivation", lines.len == 4)
	h.check("tree line one", lines[0] == "child(susan, bill)  => rule child(?x, ?y) => parent(?y, ?x)")
	h.check("tree line two", lines[1] == "  parent(bill, susan)  => fact")
	h.check("tree line three", lines[2] == "child(susan, bill)  => rule child(?x, ?y) => guardian(?y, ?x)")
	h.check("tree line four", lines[3] == "  guardian(bill, susan)  => fact")

	// The same tree said as sentences: --nlp asks proofLines for the words, so the fact and
	// the rule behind it are both read in the form an answer is said in.
	said = t.proofLines(answers[0], "", 1)
	h.check("a said tree turns a fact into its sentence",
		said[1] == "  bill parent susan  => fact")
	h.check("and says the rule it came from the same way",
		said[0] == "susan child bill  => rule ?x child ?y => ?y parent ?x")

	// The same fact listed twice is still one answer, with both derivations.
	twice = [spo("bill", "parent", "susan"), spo("bill", "parent", "susan")]
	duplicated = t.proveGoals(spo(v("x"), "parent", v("y")), twice, [], 0)
	h.check("duplicate facts are one answer", duplicated.len == 1)
	h.check("both fact derivations kept", duplicated[0].reasons.len == 2)

	// ── A nested proof tree ─────────────────────────────────────────────────

	chain = [
		spo("bill", "parent", "susan"),
		spo("susan", "parent", "tim"),
		spo("tim", "parent", "anna"),
	]
	ancestorBase = rule(spo(v("x"), "ancestor", v("y")), [spo(v("x"), "parent", v("y"))])
	ancestorRec = rule(spo(v("x"), "ancestor", v("z")),
		[spo(v("x"), "parent", v("y")), spo(v("y"), "ancestor", v("z"))])

	deepGoal = spo("bill", "ancestor", "tim")
	deep = t.proveGoals(deepGoal, chain, [ancestorBase, ancestorRec], 4)
	h.check("one nested answer", deep.len == 1)
	nested = t.proofLines(deep[0], "")
	h.check("nested tree depth", nested.len == 4)
	h.check("nested root uses the recursive rule",
		nested[0] == "ancestor(bill, tim)  => rule ancestor(?x, ?z) => parent(?x, ?y), ancestor(?y, ?z)")
	h.check("nested step uses the base rule",
		nested[2] == "  ancestor(susan, tim)  => rule ancestor(?x, ?y) => parent(?x, ?y)")
	h.check("nested leaf is a fact", nested[3] == "    parent(susan, tim)  => fact")

	// ── A goal with a variable predicate ────────────────────────────────────
	// Regression: the top level of a query derefs the goal's predicate with no bindings yet
	// (candidateFacts, predicatesMeet). A variable predicate is the one term that reaches
	// that deref, so it must not crash; it matches every fact carrying the goal's subject.
	props = [spo("oliver", "has-gender", "male"), spo("oliver", "lives-in", "dublin"),
		spo("henry", "parent", "oliver")]
	anyPred = spo("oliver", v("p"), v("c"))
	predAnswers = t.proveGoals(anyPred, props, [], 0)
	h.check("a variable predicate matches each fact with that subject", predAnswers.len == 2)
	h.check("a variable predicate binds the predicate and object it found",
		answerText(anyPred, predAnswers[0]) == "has-gender(oliver, male)" and
			answerText(anyPred, predAnswers[1]) == "lives-in(oliver, dublin)")

	// ── A condition whose predicate a fact names ────────────────────────────
	// The pattern docs/wiki/kb-grammar.md documents: a state's cells take a predicate of their
	// own, one fact says which, and the body asks for that name - ?name(?from, ?transition) -
	// rather than joining an edge through is-to and is-from. The predicate index has to keep
	// answering a goal whose predicate a fact has settled, or the shape costs a scan of every
	// fact in the query; and the name has to be required, so a body still fails without it.
	namedCells = [spo(1, "has-transition-name", "has-log-transition-to-1"),
		spo(0, "has-log-transition-to-1", 13),
		spo(1, "has-log-transition-to-1", 21)]
	namedLine = "has-log-transition-from(?from, ?log) => has-transition-name(1, ?name), " +
		"?name(?from, ?log)"
	namedPieces = t.parseRule(namedLine)
	h.check("a condition's predicate may be a variable", not (namedPieces isa error))
	h.check("and the rule line reads back as it was written",
		not (namedPieces isa error) and
			rules.Rule.make(namedPieces.head, namedPieces.body).text == namedLine)
	namedRule = rule(namedPieces.head, namedPieces.body)
	namedGoal = spo(v("from"), "has-log-transition-from", v("log"))
	namedAnswers = t.proveGoals(namedGoal, namedCells, [namedRule], 1)
	h.check("the name a fact holds answers the condition with that predicate",
		namedAnswers.len == 2 and namedAnswers[0].binds["log"] == 13 and
			namedAnswers[1].binds["log"] == 21)
	h.check("and the answer says which predecessor it came from",
		answerText(namedGoal, namedAnswers[0]) == "has-log-transition-from(0, 13)" and
			answerText(namedGoal, namedAnswers[1]) == "has-log-transition-from(1, 21)")
	namedTree = t.proofLines(namedAnswers[0], "")
	h.check("the cell it read is the one that name holds",
		namedTree.len == 3 and namedTree[2] == "  has-log-transition-to-1(0, 13)  => fact")
	unnamed = t.proveGoals(namedGoal, namedCells[1:], [namedRule], 1)
	h.check("a body whose name no fact binds answers nothing", unnamed.len == 0)

	// ── A conclusion keeps the readings' annotation ─────────────────────────
	// A reading says when it holds and how sure it is; a rule concluding from it is
	// concluding about that same reading, so the conclusion carries its span and confidence
	// instead of arriving bare - which is what is-cold(place, value) lost before.
	hour = "[2026-11-22 00:00, 2026-11-22 01:00]"
	hourly = [t.SpoTriple.make("berlin", "has-temperature-2m", 4.1, hour, 80)]
	coldRule = rule(spo(v("p"), "is-cold", v("t")), [spo(v("p"), "has-temperature-2m", v("t"))])
	coldGoal = spo(v("p"), "is-cold", v("t"))
	cold = t.proveGoals(coldGoal, hourly, [coldRule], 1)
	h.check("a rule's answer carries the span of the reading it stood on",
		cold.len == 1 and cold[0].at == hour)
	h.check("and the confidence that reading had", cold[0].confidence == 80)
	h.check("so the answer's line reads with both",
		t.answerTriple(coldGoal, cold[0].binds, cold[0].at, cold[0].confidence).text ==
			"is-cold(berlin, 4.1) @ " + hour + " ~ 80%")
	// Two readings under one rule: the conclusion holds while both do, so its window is what
	// they share - and here they never meet, so it is the span they cover - while the
	// confidence is the weakest, so a conclusion is never surer than the least sure thing it
	// stands on.
	pairRule = rule(spo(v("p"), "read", v("t")), [spo(v("p"), "has-temperature-2m", v("t")),
		spo(v("p"), "has-wind-speed-10m", v("w"))])
	pairFacts = [t.SpoTriple.make("berlin", "has-temperature-2m", 4.1, hour, 90),
		t.SpoTriple.make("berlin", "has-wind-speed-10m", 11,
			"[2026-11-22 03:00, 2026-11-22 04:00]", 60)]
	paired = t.proveGoals(spo(v("p"), "read", v("t")), pairFacts, [pairRule], 1)
	h.check("a rule over two readings leaves the span they cover, and the weaker confidence",
		paired.len == 1 and paired[0].at == "[2026-11-22 00:00:00, 2026-11-22 04:00:00]" and
			paired[0].confidence == 60)
	// Bare facts say nothing about when, and a rule whose body is all bare facts concludes
	// nothing about when either: it adds no annotation it did not receive.
	swapped = rule(spo(v("c"), "child-of", v("p")), [spo(v("p"), "is-parent-of", v("c"))])
	bared = t.proveGoals(spo("bill", "child-of", v("x")),
		[spo("walter", "is-parent-of", "bill")], [swapped], 1)
	h.check("a body of bare facts concludes nothing about when or from where",
		bared.len == 1 and bared[0].at == null and bared[0].confidence == 100 and
			bared[0].source == null and bared[0].fetched == null)

	// Where a reading came from travels the same way: the service that answered it and the
	// day it was read are part of the fact, so a rule concluding from it says both.
	served = [t.SpoTriple.make("berlin", "has-temperature-2m", 4.1, hour, 80,
		"open-meteo/forecast", "2026-11-22")]
	servedCold = t.proveGoals(coldGoal, served, [coldRule], 1)
	// No service answered the conclusion - the rule drew it - so it names none: '#' would read as if
	// open-meteo had said is-cold. The reading it stood on keeps its service, in the proof.
	h.check("a rule's answer names no service of its own",
		servedCold.len == 1 and servedCold[0].source == null and servedCold[0].fetched == null)
	h.check("while the reading it stood on keeps the service that answered it",
		servedCold[0].reasons[0].conditions[0].source == "open-meteo/forecast")
	h.check("so the conclusion's line carries its window and certainty, and no service",
		t.answerTriple(coldGoal, servedCold[0].binds, servedCold[0].at, servedCold[0].confidence,
			servedCold[0].source, servedCold[0].fetched).text ==
			"is-cold(berlin, 4.1) @ " + hour + " ~ 80%")
	// A fact's own answer says it too: the annotation is the reading's, and asking for the
	// reading is not a way to lose it.
	readingGoal = spo("berlin", "has-temperature-2m", v("t"))
	readingAnswer = t.proveGoals(readingGoal, served, [], 0)
	h.check("a fact answers with the service and day it was read",
		readingAnswer.len == 1 and readingAnswer[0].source == "open-meteo/forecast" and
			readingAnswer[0].fetched == "2026-11-22" and
			t.answerTriple(readingGoal, readingAnswer[0].binds, readingAnswer[0].at,
				readingAnswer[0].confidence, readingAnswer[0].source, readingAnswer[0].fetched).text ==
				"has-temperature-2m(berlin, 4.1) @ " + hour +
					" ~ 80% # open-meteo/forecast 2026-11-22")
	// Two services answering the same reading for the same hour are two answers, not one with
	// two derivations: the line each was read from differs.
	services = [t.SpoTriple.make("berlin", "has-temperature-2m", 4.1, hour, 100,
		"open-meteo/forecast", "2026-11-22"),
		t.SpoTriple.make("berlin", "has-temperature-2m", 4.1, hour, 100,
			"another/forecast", "2026-11-23")]
	h.check("two services answering one reading are two answers",
		t.proveGoals(readingGoal, services, [], 0).len == 2)

	// ── Backtracking: a failed branch leaves nothing behind ────────────────
	// The solver walks the facts and the rules in turn, so a branch that binds a variable and
	// then fails must not carry that binding into the next one. The first fact here fails the
	// rule's second condition after binding ?x, and the answer has to come from the second.
	ranks = [spo("one", "has-rank", 1), spo("two", "has-rank", 2)]
	named = [spo("two", "has-name", "second")]
	// The second condition is a real test of the candidate, not a term meeting itself: only
	// "two" has a name, and the name rides in its own variable, so the branch stops for want
	// of a fact.
	pickedRule = rule(spo(v("x"), "picked", v("n")),
		[spo(v("x"), "has-rank", v("n")), spo(v("x"), "has-name", v("z"))])
	pickedGoal = spo(v("x"), "picked", v("n"))
	picked = t.proveGoals(pickedGoal, ranks + named, [pickedRule], 2)
	h.check("a binding made on a failing branch does not survive it", picked.len == 1)
	h.check("and the answer is the candidate that carried through",
		picked.len == 1 and answerText(pickedGoal, picked[0]) == "picked(two, 2)")

	// The same at the rule level: the first rule meets the goal and fails inside its body, so
	// the second has to answer - and the failed rule leaves no derivation on the answer.
	needsBoth = rule(spo(v("x"), "child", v("y")),
		[spo(v("y"), "parent", v("x")), spo(v("y"), "guardian", v("x"))])
	childFromParent = rule(spo(v("x"), "child", v("y")), [spo(v("y"), "parent", v("x"))])
	family = [spo("bill", "parent", "susan"), spo("doris", "guardian", "tim")]
	childGoal = spo(v("x"), "child", v("y"))
	children = t.proveGoals(childGoal, family, [needsBoth, childFromParent], 2)
	h.check("a rule that fails in its body lets the next rule answer", children.len == 1)
	h.check("the answer cites the rule that succeeded, once",
		children.len == 1 and children[0].reasons.len == 1 and
			children[0].reasons[0].rule.text == childFromParent.text)
	h.check("and it is the fact the succeeding rule reached",
		children.len == 1 and answerText(childGoal, children[0]) == "child(susan, bill)")

	// An or(...) is backtracking written inside one body: the first alternative finds nothing,
	// the second answers, and the choice costs no binding of its own.
	either = t.parseRule("getter(?x, ?w) => or(has-boat(?x, ?w), has-car(?x, ?w))")
	h.check("an or(...) rule parses", not (either isa error))
	h.check("with the two alternatives its body holds",
		not (either isa error) and either.body.len == 1 and either.body[0] isa t.Or and
			either.body[0].alternatives.len == 2)
	owns = [spo("zed", "has-car", "bike")]
	getterGoal = spo(v("x"), "getter", v("w"))
	getters = t.proveGoals(getterGoal, owns, [either], 2)
	h.check("the second alternative answers when the first fails",
		getters.len == 1 and answerText(getterGoal, getters[0]) == "getter(zed, bike)")

	// ── Negation is a test, not a query ─────────────────────────────────────
	// not(...) is met when its body has no proof, so the body is searched with the bindings
	// the rule already made and nothing it settles comes back out: a variable that lives only
	// inside the negation never reaches an answer.
	people = [spo("walter", "is-parent-of", "bill"), spo("doris", "is-parent-of", "bill"),
		spo("walter", "is-parent-of", "george"), spo("doris", "is-parent-of", "george"),
		spo("bill", "is-parent-of", "tim")]
	siblingOf = t.parseRule("is-sibling-of(?x, ?y) => and(is-parent-of(?p, ?x), " +
		"is-parent-of(?p, ?y), not-equal(?x, ?y))")
	onlyChild = t.parseRule("is-only-child-of(?x, ?y) => and(is-parent-of(?y, ?x), " +
		"not(is-sibling-of(?x, ?q)))")
	onlyGoal = spo(v("x"), "is-only-child-of", v("y"))
	only = t.proveGoals(onlyGoal, people, [siblingOf, onlyChild], 3)
	h.check("an only child is proved by finding no sibling", only.len == 1)
	h.check("and the variable the negation searched with stays inside it",
		only.len == 1 and only[0].binds.hasIndex("q") == 0 and
			answerText(onlyGoal, only[0]) == "is-only-child-of(tim, bill)")
	// An inner body naming a variable the rule already bound does not overwrite it: ?y inside
	// the negation is the parent the first condition settled, not a sibling found there.
	keepsOuter = t.parseRule("is-child-only-of(?x, ?y) => and(is-parent-of(?y, ?x), " +
		"not(is-sibling-of(?x, ?y)))")
	keptGoal = spo("tim", "is-child-only-of", v("y"))
	kept = t.proveGoals(keptGoal, people, [siblingOf, keepsOuter], 3)
	h.check("a negation does not overwrite a binding the rule already made",
		kept.len == 1 and answerText(keptGoal, kept[0]) == "is-child-only-of(tim, bill)")

	// ── Running out of depth is not an absence ──────────────────────────────
	// The negation's body is proved with the depth the rule had, so a chain longer than that
	// fails to prove and reads as false - the cost of negation as failure, pinned here so it
	// cannot change quietly.
	chain = [spo("ann", "is-parent-of", "bill"), spo("bill", "is-parent-of", "casey"),
		spo("casey", "is-parent-of", "dana")]
	step = rule(spo(v("a"), "ancestor-of", v("b")), [spo(v("a"), "is-parent-of", v("b"))])
	stepThen = rule(spo(v("a"), "ancestor-of", v("b")),
		[spo(v("a"), "is-parent-of", v("m")), spo(v("m"), "ancestor-of", v("b"))])
	stranger = t.parseRule("is-stranger-to(?a, ?b) => not(ancestor-of(?a, ?b))")
	strangerGoal = spo("ann", "is-stranger-to", "dana")
	shallow = t.proveGoals(strangerGoal, chain, [step, stepThen, stranger], 2)
	h.check("a body that runs out of depth proves nothing, so the negation holds",
		shallow.len == 1 and answerText(strangerGoal, shallow[0]) == "is-stranger-to(ann, dana)")
	deep = t.proveGoals(strangerGoal, chain, [step, stepThen, stranger], 5)
	h.check("and at a depth that reaches the end the same negation fails", deep.len == 0)
	// A pair with no chain between it is a real absence, so it answers at either depth.
	absent = t.proveGoals(spo("ann", "is-stranger-to", "zed"), chain,
		[step, stepThen, stranger], 5)
	h.check("where nobody is an ancestor the negation holds at any depth", absent.len == 1)

	// ── A binding map cannot bind a variable to itself ──────────────────────
	// The solver binds only after dereferencing both sides, so the map it builds is a forest. A
	// map built by hand can hold a cycle, and walking one used to overflow the stack: the walk
	// now stops where it started, and unification refuses the alias rather than adding it.
	selfBound = {"x": t.var("x")}
	stood = t.deref(t.var("x"), selfBound)
	h.check("a variable bound to itself derefs to itself instead of overflowing",
		stood isa t.Var and stood.name == "x")
	ring = {"x": t.var("y"), "y": t.var("x")}
	h.check("a ring of two variables ends on a variable, not on a stack overflow",
		t.deref(t.var("x"), ring) isa t.Var and t.deref(t.var("y"), ring) isa t.Var)
	refused = t.unifyTerms(t.var("x"), t.var("x"), selfBound)
	h.check("unifying a variable with itself leaves the map as it was",
		refused != null and refused["x"] isa t.Var and refused["x"].name == "x")
	aliased = {"x": t.var("x")}
	refusedAlias = t.unifyTerms(t.var("x"), t.var("y"), aliased)
	h.check("a variable is not bound to an alias it already stands for",
		refusedAlias != null and refusedAlias.indexes.len == 1 and refusedAlias.hasIndex("x") and
			not refusedAlias.hasIndex("y"))
	// A question asked under a hand-built cycle still answers: the binding derefs to the
	// variable itself, which the fact then settles.
	cycleFacts = [spo("zed", "has-rank", 1)]
	cycleGoal = spo(v("x"), "has-rank", v("n"))
	cycled = t.proveGoals(cycleGoal, cycleFacts, [], 0, selfBound)
	h.check("and a goal asked under one still answers",
		cycled.len == 1 and answerText(cycleGoal, cycled[0]) == "has-rank(zed, 1)")

	// ── A question may name the moment it wants ─────────────────────────────
	// '@' is a field of the question like any other, so the fact's moment is bound to it and a
	// reading can be picked by its hour rather than by taking a day and reading annotations.
	hourFacts = [t.SpoTriple.make("berlin", "has-temperature-2m", 4.1, "[2026-11-22 00:00, 2026-11-22 01:00]"),
		t.SpoTriple.make("berlin", "has-temperature-2m", 9.8, "[2026-11-22 20:00, 2026-11-22 21:00]")]
	whenGoal = t.SpoTriple.parse("has-temperature-2m(berlin, ?t) @ ?when")
	h.check("a question reads a variable where the moment goes",
		not (whenGoal isa error) and whenGoal.at isa t.Var)
	h.check("and it reads as a question rather than a fact", t.hasUnknowns(whenGoal))
	whenAnswers = t.proveGoals(whenGoal, hourFacts, [], 0)
	h.check("every reading answers with the hour it holds for", whenAnswers.len == 2 and
		answerText(whenGoal, whenAnswers[0]) ==
			"has-temperature-2m(berlin, 4.1) @ [2026-11-22 00:00, 2026-11-22 01:00]")
	h.check("a moment asked for picks the reading whose span holds it",
		t.proveGoals(t.SpoTriple.parse("has-temperature-2m(berlin, ?t) @ 2026-11-22 20:30"),
			hourFacts, [], 0).len == 1)
	h.check("and a moment no span holds matches nothing",
		t.proveGoals(t.SpoTriple.parse("has-temperature-2m(berlin, ?t) @ 2026-11-22 23:30"),
			hourFacts, [], 0).len == 0)
	h.check("a moment asked for exactly picks that reading",
		t.proveGoals(t.SpoTriple.parse("has-temperature-2m(berlin, ?t) @ [2026-11-22 20:00, 2026-11-22 21:00]"),
			hourFacts, [], 0).len == 1)
	h.check("and a written window picks the readings inside it",
		t.proveGoals(t.SpoTriple.parse("has-temperature-2m(berlin, ?t) @ [2026-11-22 00:00, 2026-11-22 01:30]"),
			hourFacts, [], 0).len == 1)
	h.check("a reading with no moment answers no moment question",
		t.proveGoals(whenGoal, [spo("berlin", "has-temperature-2m", 4.1)], [], 0).len == 0)
	h.check("and a rule's head still takes no annotation",
		t.parseRule("warm(?p, ?t) @ ?when => has-temperature-2m(?p, ?t)") isa error)
	bodyLine = "and(has-temperature-2m(?p, ?t) @ ?when, has-location(session, ?p))"
	body = t.parseBodyPart(bodyLine, bodyLine)
	h.check("an and(...) question names the moment its reading has to hold for",
		not (body isa error) and body.len == 2 and body[0].at isa t.Var)
	conditional = t.parseBodyPart("has-temperature-2m(?p, ?t) @ ?when", "a rule line")
	h.check("and a rule's condition names it the same way",
		not (conditional isa error) and conditional[0].at isa t.Var)
	// The moment is the reading's, so a rule binds the hour it stood on, and a written moment
	// keeps only the reading that covers it.
	momentRule = rule(spo(v("t"), "read-at", v("when")),
		[t.SpoTriple.parse("has-temperature-2m(berlin, ?t) @ ?when")])
	momentAnswers = t.proveGoals(spo(v("t"), "read-at", v("when")), hourFacts, [momentRule], 1)
	boundHours = []
	for answer in momentAnswers
		boundHours.push(answer.binds["when"])
	end for
	h.check("a rule binds the hour of the reading it stood on",
		momentAnswers.len == 2 and
			boundHours.indexOf("[2026-11-22 00:00, 2026-11-22 01:00]") != null and
			boundHours.indexOf("[2026-11-22 20:00, 2026-11-22 21:00]") != null)
	duskRule = rule(spo(v("t"), "read-at-dusk", "yes"),
		[t.SpoTriple.parse("has-temperature-2m(berlin, ?t) @ 2026-11-22 20:30")])
	h.check("a written moment in a body keeps only the reading that covers it",
		t.proveGoals(spo(v("t"), "read-at-dusk", "yes"), hourFacts, [duskRule], 1).len == 1)

	// ── The certainty a question asks about ──────────────────────────────
	// '~' is a field of the question the way '@' is: it binds the reading's certainty, and a
	// range keeps the readings whose certainty stands inside it.
	sureFacts = [t.SpoTriple.make("berlin", "has-temperature-2m", 4.1, "2026-11-22 00:00", 80),
		t.SpoTriple.make("berlin", "has-temperature-2m", 9.8, "2026-11-22 20:00", 40)]
	certainGoal = t.SpoTriple.parse("has-temperature-2m(berlin, ?t) ~ ?c")
	h.check("a question reads a variable where the certainty goes",
		certainGoal.confidence isa t.Var and t.hasUnknowns(certainGoal))
	certainAnswers = t.proveGoals(certainGoal, sureFacts, [], 0)
	h.check("every reading answers with the certainty it holds",
		certainAnswers.len == 2 and certainAnswers[0].binds["c"] == 80)
	h.check("a question that says nothing about certainty takes an unsure reading",
		t.proveGoals(t.SpoTriple.parse("has-temperature-2m(berlin, ?t)"), sureFacts, [], 0).len == 2)
	h.check("a range keeps the readings inside it",
		t.proveGoals(t.SpoTriple.parse("has-temperature-2m(berlin, ?t) ~ [50%, 90%]"),
			sureFacts, [], 0).len == 1)
	h.check("and its ends read either way round",
		t.proveGoals(t.SpoTriple.parse("has-temperature-2m(berlin, ?t) ~ [90%, 50%]"),
			sureFacts, [], 0).len == 1)
	h.check("a written certainty asks for that reading",
		t.proveGoals(t.SpoTriple.parse("has-temperature-2m(berlin, ?t) ~ 40%"),
			sureFacts, [], 0).len == 1)
	named = t.proveGoals(t.SpoTriple.parse("has-temperature-2m(berlin, ?t) ~ [?lo, ?hi]"),
		sureFacts, [], 0)
	h.check("a range with a free end names the certainty of the reading it stands on",
		named.len == 2 and named[0].binds["lo"] == 80 and named[0].binds["hi"] == 80 and
			named[1].binds["lo"] == 40)
	h.check("and each answer keeps the certainty its own reading holds",
		t.answerTriple(t.SpoTriple.parse("has-temperature-2m(berlin, ?t) ~ [?lo, ?hi]"),
			named[0].binds, named[0].at, named[0].confidence).text ==
			"has-temperature-2m(berlin, 4.1) @ 2026-11-22 00:00 ~ 80%")
	h.check("two readings of one claim answer twice, not once",
		t.proveGoals(t.SpoTriple.parse("has-temperature-2m(berlin, 4.1) ~ [?lo, ?hi]"),
			[t.SpoTriple.make("berlin", "has-temperature-2m", 4.1, "2026-11-22 00:00", 80),
				t.SpoTriple.make("berlin", "has-temperature-2m", 4.1, "2026-11-22 00:00", 40)],
			[], 0).len == 2)
	h.check("a written end filters and the free end names what is left",
		t.proveGoals(t.SpoTriple.parse("has-temperature-2m(berlin, ?t) ~ [50%, ?hi]"),
			sureFacts, [], 0)[0].binds["hi"] == 80)

	// A window built in code is a question's too: it says it was stated, where a bare 100 would
	// not, so the line is asked rather than kept as a fact about one reading's certainty.
	madeWindow = t.SpoTriple.make("berlin", "has-temperature-2m", v("t"), null,
		t.ConfidenceSpan.make(50, 90))
	h.check("a window made in code is asked with, not stored as a fact's certainty",
		madeWindow.confidenceStated and t.namesWindow(madeWindow))
	h.check("and it keeps the readings inside it, as a written window does",
		t.proveGoals(madeWindow, sureFacts, [], 0).len == 1)

	// ── The clock: a moment worked out from the time it is ──────────────────
	// A question names its hour as a call: has-time reads the clock into ?now, add-hours moves
	// it, and the moment that comes out matches the reading whose span holds it. The clock is
	// pinned here the way the day is pinned elsewhere, so the check cannot drift.
	t.clock = "2026-11-25 11:45:00"
	clockFacts = [
		t.SpoTriple.make("berlin", "has-temperature-2m", 7.3, "[2026-11-25 17:00, 2026-11-25 18:00]"),
		t.SpoTriple.make("berlin", "has-temperature-2m", 9.8, "[2026-11-25 20:00, 2026-11-25 21:00]"),
		t.SpoTriple.make("berlin", "has-temperature-2m", 10.1, "[2026-11-25 21:00, 2026-11-25 22:00]")]
	clockGoal = t.SpoTriple.parse("has-temperature-2m(berlin, ?t) @ add-hours(has-time(session, ?now), 9)")
	h.check("a question names its hour as a call",
		clockGoal.at isa t.Call and
			clockGoal.at.text == "add-hours(has-time(session, ?now), 9)")
	clockAnswers = t.proveGoals(clockGoal, clockFacts, [], 0)
	h.check("nine hours from the clock is the reading that covers it",
		clockAnswers.len == 1 and clockAnswers[0].binds["t"] == 9.8 and
			clockAnswers[0].binds["now"] == "2026-11-25 11:45:00")
	h.check("a moment a call reaches is matched where no span holds it",
		t.proveGoals(t.SpoTriple.parse("has-temperature-2m(berlin, ?t) @ add-hours(has-time(session, ?now), 2)"),
			clockFacts, [], 0).len == 0)
	// The clock is a value, not a fact: asking it answers, and it is never something to add.
	h.check("the time can be asked for on its own",
		len(t.proveGoals(t.SpoTriple.parse("has-time(session, ?now)"), [], [], 8)) == 1)
	h.check("a clock question asks for no fact at all",
		t.needsFor(t.SpoTriple.parse("has-time(session, ?now)"), [], [], 8).len == 0)
	h.check("a call is not a constraint a rule body checks",
		not t.isConstraint("add-hours") and not t.isConstraint("has-time"))
	h.check("add-hours moves a moment, day and all",
		t.evaluate(t.Call.make("add-hours", ["2026-11-25 20:00:00", 6]), {}).value == "2026-11-26 02:00:00")
	// A body asked with no facts yet still asks for the reading, whose call promises ?now.
	coldBody = t.parseBodyPart("and(has-temperature-2m(berlin, ?t) @ add-hours(has-time(session, ?now), 9))",
		"a cold question")
	coldNeeds = t.needsConditions(coldBody, [], [], 8)
	h.check("a cold body asks for the reading the call settles",
		coldNeeds.len == 1 and coldNeeds[0].needs.len == 1 and
			coldNeeds[0].needs[0].triple.text == "has-temperature-2m(berlin, ?t) @ add-hours(has-time(session, ?now), 9)")
	// ── The place's clock ───────────────────────────────────────────────
	// has-time takes where as well as session: the clock at the place the machine is in is the
	// machine's own, and another place's is that clock moved by how far the two stand from UTC.
	t.sessionPlace = "berlin"
	t.machineOffset = -21600
	t.placeOffsets = {"berlin": -21600, "tokyo": 32400}
	placeClock = function(where)
		return t.evaluate(t.Call.make("has-time", [where, t.var("now")]), {})
	end function
	h.check("the clock at the place the machine is in is its own",
		placeClock("berlin").value == "2026-11-25 11:45:00")
	h.check("another place's clock is moved by how far the two stand from UTC",
		placeClock("tokyo").value == "2026-11-26 02:45:00")
	h.check("a place with no known clock has none", placeClock("lima") == null)
	// ── The window a question asks about ─────────────────────────────────
	// A span's ends can name terms, so a question asks about the hours it wants rather than one
	// instant: '[?now, add-hours(?now, 8)]' is the next eight hours, and a reading is an answer
	// only when its moment stands inside them.
	windowGoal = t.SpoTriple.parse("has-temperature-2m(berlin, ?t) @ [?now, add-hours(?now, 8)]")
	h.check("a span's ends can hold a variable and a call",
		windowGoal.at isa t.AtSpan and windowGoal.text ==
			"has-temperature-2m(berlin, ?t) @ [?now, add-hours(?now, 8)]")
	windowVars = []
	for term in t.unboundVars(windowGoal)
		windowVars.push term.name
	end for
	h.check("both ends of a span name one variable, asked for once", windowVars.join(",") == "t,now")
	clockBinds = {"now": "2026-11-25 11:45:00"}
	h.check("a reading inside the window is an answer",
		t.unify(windowGoal, clockFacts[0], clockBinds) != null)
	h.check("a reading after the window's end is not",
		t.unify(windowGoal, clockFacts[2], clockBinds) == null)
	h.check("a reading before the window's start is not",
		t.unify(windowGoal, t.SpoTriple.make("berlin", "has-temperature-2m", 4.4, "2026-11-25 08:00"),
			clockBinds) == null)
	h.check("the window is worked out under the bindings the question made",
		t.substitute(windowGoal, clockBinds).at == "[2026-11-25 11:45:00, 2026-11-25 19:45:00]")
	// An end still free is the reading's own, so a window names the hour it stands on instead of
	// answering nothing, and a written end beside it is still a bound to stand inside.
	freeWindow = t.SpoTriple.parse("has-temperature-2m(berlin, ?t) @ [?from, ?to]")
	freeBinds = t.unify(freeWindow, clockFacts[0], {})
	h.check("a window with both ends free names the window the reading covers",
		freeBinds != null and freeBinds["from"] == "2026-11-25 17:00:00" and
			freeBinds["to"] == "2026-11-25 18:00:00")
	halfWritten = t.SpoTriple.parse("has-temperature-2m(berlin, ?t) @ [?from, 2026-11-25 18:00:00]")
	halfBinds = t.unify(halfWritten, clockFacts[0], {})
	h.check("one end written still filters while the other names what is left",
		halfBinds != null and halfBinds["from"] == "2026-11-25 17:00:00" and
			t.unify(halfWritten, clockFacts[1], {}) == null)
	pointBinds = t.unify(freeWindow,
		t.SpoTriple.make("berlin", "has-temperature-2m", 4.4, "2026-11-25 08:00"), {})
	h.check("and a reading of one instant names that instant at both ends",
		pointBinds != null and pointBinds["from"] == "2026-11-25 08:00:00" and
			pointBinds["to"] == "2026-11-25 08:00:00")
	t.clock = "2026-11-25 17:45:00"
	threeAtPlace = t.SpoTriple.parse("has-temperature-2m(berlin, ?t) @ add-hours(has-time(berlin, ?now), 3)")
	h.check("three hours from the place's clock is the reading that covers it",
		t.proveGoals(threeAtPlace, clockFacts, [], 0).len == 1 and
			t.proveGoals(threeAtPlace, clockFacts, [], 0)[0].binds["t"] == 9.8)
	t.sessionPlace = null
	t.machineOffset = null
	t.placeOffsets = {}
	// ── A call in a constraint field is a value ─────────────────────────
	fieldCall = t.constraintOf("equal(?x, add-hours(2026-11-25 20:00:00, 2))")
	bound = t.applyConstraint(fieldCall, {})
	h.check("a call in a constraint field is worked out before it is compared",
		bound != null and bound["x"] == "2026-11-25 22:00:00")
	h.check("and the check reads the value it yields",
		t.holdsConstraint(t.constraintOf("not-equal(add-hours(2026-11-25 20:00:00, 2), 2026-11-25 20:00:00)"), {}) and
			not t.holdsConstraint(t.constraintOf("not-equal(add-hours(2026-11-25 20:00:00, 2), 2026-11-25 22:00:00)"), {}))
	h.check("a call written with the wrong number of fields is refused where it is read",
		t.constraintOf("equal(?x, add-hours(1))") isa error and
			t.parseBodyPart("and(has-temperature-2m(berlin, ?t) @ add-hours(1))", "a bad call") isa error)
	t.clock = null

	// ── Number arithmetic is a call too ─────────────────────────────────
	// add, subtract, multiply and divide work out a number where a value is wanted, which is a
	// constraint field: '@' holds a moment, so a conversion is written beside the reading it
	// converts rather than in its place.
	arithmetic = function(name, a, b)
		called = t.evaluate(t.Call.make(name, [a, b]), {})
		if called == null then return null
		return called.value
	end function
	h.check("the four arithmetic calls work out their two fields",
		arithmetic("add", 2, 3) == 5 and arithmetic("subtract", 2, 3) == -1 and
			arithmetic("multiply", 2, 3) == 6 and arithmetic("divide", 6, 4) == 1.5)
	h.check("and nest, which is how a conversion is written",
		arithmetic("add", arithmetic("divide", arithmetic("multiply", 10.4, 9), 5), 32) == 50.72)
	h.check("a field that is not a number has no value at all",
		arithmetic("add", "berlin", 2) == null and
			arithmetic("multiply", "2026-11-25 20:00:00", 2) == null)
	h.check("and a division by zero is no value rather than an infinity",
		arithmetic("divide", 1, 0) == null)
	h.check("arithmetic is not a constraint a body checks, nor a fact a line stores",
		not t.isConstraint("add") and t.isCallName("add") and
			t.callProblem(t.Call.make("add", [1])) != null)
	h.check("round cuts a value to the places it is given",
		arithmetic("round", 2.567, 2) == 2.57 and
			arithmetic("round", 10.400000000000006, 6) == 10.4)
	h.check("while a value that is not a number has nothing to round",
		arithmetic("round", "berlin", 2) == null)
	// A log is the other direction of the arithmetic and the way into log space: the base is the
	// second field, a number or the word e, so a file of probabilities needs no loader to convert it.
	h.check("a log takes a value and a base, so a stored probability reaches log space",
		round(arithmetic("log", 100, 10), 6) == 2 and
			round(arithmetic("log", 0.3, "e"), 6) == -1.203973 and
			arithmetic("log", 1, "e") == 0)
	h.check("while a log of nothing, or in a base of one, has no value",
		arithmetic("log", 0, "e") == null and arithmetic("log", 0.5, 1) == null and
			arithmetic("log", 0.5, "wet") == null)
	h.check("and exp is the way back out, the log's own base and value",
		arithmetic("exp", 3, 2) == 8 and
			round(arithmetic("exp", arithmetic("log", 0.3, "e"), "e"), 6) == 0.3)
	h.check("while a power that will not fit a double has no value to print either",
		arithmetic("exp", 1000, "e") == null and arithmetic("exp", "wet", "e") == null and
			arithmetic("exp", 1, 0) == null)
	// ── A body folded into a value ───────────────────────────────────────
	// sum(?each, <body>) is a value the way add(a, b) is, so 'equal' is what binds it: the fold is
	// worked out over every proof of its body, where the facts are.
	sumFacts = [spo("slice-1", "has-weight", 0.25), spo("slice-1", "has-weight", 0.5),
		spo("slice-2", "has-weight", 0.125)]
	totalRule = t.parseRule("slice-weight(?s, ?total) => equal(?total, sum(?w, has-weight(?s, ?w)))")
	sliceTotal = t.proveGoals(t.SpoTriple.parse("slice-weight(slice-1, ?t)"), sumFacts, [totalRule], 3)
	h.check("a sum adds every proof of its body",
		sliceTotal.len == 1 and sliceTotal[0].binds["t"] == 0.75)
	h.check("and adds only the proofs its body's own variables select",
		t.proveGoals(t.SpoTriple.parse("slice-weight(slice-2, ?t)"), sumFacts, [totalRule], 3)[0].binds["t"] == 0.125)
	noRows = t.proveGoals(t.SpoTriple.parse("slice-weight(slice-9, ?t)"), sumFacts, [totalRule], 3)
	h.check("a body with no proof adds up to nothing",
		noRows.len == 1 and noRows[0].binds["t"] == 0)
	writtenTotal = t.parseRule("weighs-three-quarters(?s, yes) => equal(0.75, sum(?w, has-weight(?s, ?w)))")
	h.check("a written total is checked against the fold, not overwritten",
		t.proveGoals(t.SpoTriple.parse("weighs-three-quarters(slice-1, yes)"), sumFacts, [writtenTotal], 3).len == 1 and
			t.proveGoals(t.SpoTriple.parse("weighs-three-quarters(slice-2, yes)"), sumFacts, [writtenTotal], 3).len == 0)
	perProof = t.parseRule("scaled-total(?s, ?t) => equal(?t, sum(?w, and(has-weight(?s, ?raw), " +
		"equal(?w, multiply(?raw, 2)))))")
	h.check("the value summed is worked out for each proof",
		t.proveGoals(t.SpoTriple.parse("scaled-total(slice-1, ?t)"), sumFacts, [perProof], 3)[0].binds["t"] == 1.5)
	worded = t.parseRule("worded-total(?s, ?t) => equal(?t, sum(?w, has-label(?s, ?w)))")
	h.check("a body whose values are not numbers has no total",
		t.proveGoals(t.SpoTriple.parse("worded-total(slice-1, ?t)"), [spo("slice-1", "has-label", "wet")],
			[worded], 3).len == 0)
	// count is the same fold without a value, so it asks nothing of what each proof bound.
	tallyRule = t.parseRule("slice-size(?s, ?n) => equal(?n, count(has-weight(?s, ?w)))")
	h.check("a count is how many proofs its body has",
		t.proveGoals(t.SpoTriple.parse("slice-size(slice-1, ?n)"), sumFacts, [tallyRule], 3)[0].binds["n"] == 2 and
			t.proveGoals(t.SpoTriple.parse("slice-size(slice-2, ?n)"), sumFacts, [tallyRule], 3)[0].binds["n"] == 1)
	none = t.proveGoals(t.SpoTriple.parse("slice-size(slice-9, ?n)"), sumFacts, [tallyRule], 3)
	h.check("and a body with no proof is counted as none",
		none.len == 1 and none[0].binds["n"] == 0)
	// A document outlives a double: a probability per slice multiplies down to nothing in a few
	// hundred, so a chain over one keeps its weights as logs and a slice's mass is a log-sum-exp.
	// Three paths of the first slice are -800 each, which is below the smallest double once it is
	// exponentiated, and the evidence of the second is -700.
	h.check("a chain's product underflows long before a document ends",
		0.3 ^ 700 == 0)
	chain = [
		t.SpoTriple.make("edge-0-to-1", "is-to-slice", 1),
		t.SpoTriple.make("edge-0-to-1", "has-log-weight", -800),
		t.SpoTriple.make("edge-1-to-1", "is-to-slice", 1),
		t.SpoTriple.make("edge-1-to-1", "has-log-weight", -800),
		t.SpoTriple.make("edge-2-to-1", "is-to-slice", 1),
		t.SpoTriple.make("edge-2-to-1", "has-log-weight", -800),
		t.SpoTriple.make("edge-0-to-2", "is-to-slice", 2),
		t.SpoTriple.make("edge-0-to-2", "has-log-weight", -700)]
	logBody = "and(is-to-slice(?edge, ?s), has-log-weight(?edge, ?each))"
	logMass = t.parseRule("slice-log-mass(?s, ?log) => equal(?log, log-sum-exp(?each, " +
		logBody + "))")
	mass = t.proveGoals(t.SpoTriple.parse("slice-log-mass(1, ?log)"), chain, [logMass], 3)
	h.check("a log-sum-exp adds terms whose own probabilities are all zero",
		mass.len == 1 and round(mass[0].binds["log"], 4) == -798.9014)
	summedLogs = t.parseRule("logged-mass(?s, ?log) => equal(?log, sum(?each, " + logBody + "))")
	summedLog = t.proveGoals(t.SpoTriple.parse("logged-mass(1, ?log)"), chain, [summedLogs], 3)
	h.check("and the sum of the logs is a different number, which is why it is not one",
		summedLog.len == 1 and round(summedLog[0].binds["log"], 4) == -2400)
	h.check("while a log-sum-exp over nothing has no mass to take a log of",
		t.proveGoals(t.SpoTriple.parse("slice-log-mass(9, ?log)"), chain, [logMass], 3).len == 0)
	spread = t.proveGoals(t.SpoTriple.parse("slice-log-mass(?s, ?log)"), chain, [logMass], 3)
	spreadMass = {}
	for answer in spread
		spreadMass[answer.binds["s"]] = round(answer.binds["log"], 4)
	end for
	h.check("and a log-sum-exp groups by the slice like a sum, one mass each",
		spread.len == 2 and spreadMass[1] == -798.9014 and spreadMass[2] == -700)
	h.check("and one whose value is not a number ends the branch rather than adding a word",
		t.proveGoals(t.SpoTriple.parse("slice-log-mass(1, ?log)"), [
			t.SpoTriple.make("edge-0-to-1", "is-to-slice", 1),
			t.SpoTriple.make("edge-0-to-1", "has-log-weight", "wet")], [logMass], 3).len == 0)
	// A question names the hour, and the fold's body is read at it: the class has to survive that
	// too, since a fold rebuilt field by field from its body would be a sum again and answer
	// -1600 rather than the mass of the two paths.
	hour = "[2026-11-22 17:00, 2026-11-22 18:00]"
	named = [
		t.SpoTriple.make("edge-0-to-1", "is-to-slice", 1, hour),
		t.SpoTriple.make("edge-0-to-1", "has-log-weight", -800, hour),
		t.SpoTriple.make("edge-1-to-1", "is-to-slice", 1, hour),
		t.SpoTriple.make("edge-1-to-1", "has-log-weight", -800, hour)]
	atHour = t.proveGoals(t.SpoTriple.parse("slice-log-mass(1, ?log) @ 2026-11-22 17:30"),
		named, [logMass], 3)
	h.check("and a question that names an hour keeps the fold in log space",
		atHour.len == 1 and round(atHour[0].binds["log"], 4) == -799.3069)
	// One word among the numbers is not a total: the branch ends rather than adding the rest.
	mixedRule = t.parseRule("mixed-total(?s, ?t) => equal(?t, sum(?w, has-reading(?s, ?w)))")
	h.check("a sum with one value that is not a number has no total",
		t.proveGoals(t.SpoTriple.parse("mixed-total(slice-1, ?t)"),
			[spo("slice-1", "has-reading", 0.25), spo("slice-1", "has-reading", "wet")],
			[mixedRule], 3).len == 0)
	h.check("while the same body of numbers totals",
		t.proveGoals(t.SpoTriple.parse("mixed-total(slice-1, ?t)"),
			[spo("slice-1", "has-reading", 0.25), spo("slice-1", "has-reading", 0.5)],
			[mixedRule], 3)[0].binds["t"] == 0.75)
	// A choice in the fold's body is every proof of every alternative; a fold as one alternative
	// of a choice is one way through the body beside the others.
	eitherBody = t.parseRule("either-total(?s, ?t) => equal(?t, " +
		"sum(?w, or(has-weight(?s, ?w), has-extra(?s, ?w))))")
	h.check("a fold's body can hold a choice",
		t.proveGoals(t.SpoTriple.parse("either-total(slice-1, ?t)"),
			sumFacts + [spo("slice-1", "has-extra", 0.0625)], [eitherBody], 3)[0].binds["t"] == 0.8125)
	eitherWay = t.parseRule("either-way(?s, ?v) => or(equal(?v, count(has-weight(?s, ?w))), " +
		"has-weight(?s, ?v))")
	chosen = t.proveGoals(t.SpoTriple.parse("either-way(slice-1, ?v)"), sumFacts, [eitherWay], 3)
	h.check("a fold can stand as one alternative of a choice",
		chosen.len == 3 and chosen[0].binds["v"] == 2)
	// max settles the argmax in the fold: the value is the largest ?each, and the proof it came
	// from is the one the answer goes on under, so the term that won is read back with the score.
	maxRule = t.parseRule("slice-heaviest(?s, ?best) => equal(?best, max(?w, has-weight(?s, ?w)))")
	heaviest = t.proveGoals(t.SpoTriple.parse("slice-heaviest(?s, ?best)"), sumFacts, [maxRule], 3)
	h.check("a max takes the largest value its body gives",
		heaviest.len == 1 and heaviest[0].binds["best"] == 0.5)
	h.check("and names the proof it won with", heaviest.len == 1 and heaviest[0].binds["s"] == "slice-1")
	h.check("a max over a settled subject is that subject's own",
		t.proveGoals(t.SpoTriple.parse("slice-heaviest(slice-2, ?best)"), sumFacts, [maxRule], 3)[0].binds["best"] == 0.125)
	h.check("a body with no proof has no max to give",
		t.proveGoals(t.SpoTriple.parse("slice-heaviest(slice-9, ?best)"), sumFacts, [maxRule], 3).len == 0)
	h.check("and a value that is not a number is no max either",
		t.proveGoals(t.SpoTriple.parse("slice-heaviest(slice-1, ?best)"),
			[spo("slice-1", "has-weight", 0.25), spo("slice-1", "has-weight", "wet")],
			[maxRule], 3).len == 0)
	tiedMax = t.proveGoals(t.SpoTriple.parse("slice-heaviest(?s, ?best)"),
		[spo("slice-1", "has-weight", 0.5), spo("slice-2", "has-weight", 0.5),
			spo("slice-3", "has-weight", 0.125)], [maxRule], 3)
	h.check("a tie at the top names every proof that won it",
		tiedMax.len == 2 and tiedMax[0].binds["s"] != tiedMax[1].binds["s"])
	// The Viterbi case: the value is worked out per proof, so no fact holds the product the winner
	// was chosen on, and reading the winner back is the fold's to do rather than a later match.
	scaledMax = t.parseRule("heaviest-scaled(?s, ?best) => equal(?best, max(?v, " +
		"and(has-weight(?s, ?raw), equal(?v, multiply(?raw, 2)))))")
	scaledBest = t.proveGoals(t.SpoTriple.parse("heaviest-scaled(?s, ?best)"), sumFacts, [scaledMax], 3)
	h.check("a max compares the value each proof works out",
		scaledBest.len == 1 and scaledBest[0].binds["best"] == 1)
	h.check("and still names the proof the value came from",
		scaledBest.len == 1 and scaledBest[0].binds["s"] == "slice-1")
	// The missing-fact report reads a fold too: a max with nothing to take asks for the facts
	// its body is waiting on, one level down rather than the fold itself.
	heaviestReport = t.neededFactLines(t.SpoTriple.parse("slice-heaviest(slice-9, ?best)"), [],
		[rule(maxRule.head, maxRule.body)], 3).join("|")
	h.check("the report names the fact a max is waiting on",
		heaviestReport.indexOf("through rule slice-heaviest(?s, ?best)") != null and
			heaviestReport.indexOf("has-weight(slice-9, ?w)") != null)
	// A sum over nothing is 0 rather than a gap, so the report carries on past it and says what
	// the conditions after it still need.
	thenExtra = t.parseRule("weighted-extra(?s, ?t) => equal(?t, sum(?w, has-weight(?s, ?w))), " +
		"has-extra(?s, ?e)")
	extraReport = t.neededFactLines(t.SpoTriple.parse("weighted-extra(slice-9, ?t)"), [],
		[rule(thenExtra.head, thenExtra.body)], 3).join("|")
	h.check("a report carries on past a fold that folded nothing",
		extraReport.indexOf("has-extra(slice-9, ?e)") != null)

	conversion = t.parseRule("has-fahrenheit-value(?p, ?f) => has-temperature-2m(?p, ?c), " +
		"equal(?f, add(divide(multiply(?c, 9), 5), 32))")
	reading = t.SpoTriple.make("berlin", "has-temperature-2m", 10.4,
		"[2026-11-25 15:00, 2026-11-25 16:00]")
	converted = t.proveGoals(t.SpoTriple.parse("has-fahrenheit-value(berlin, ?f)"),
		[reading], [rule(conversion.head, conversion.body)], 2)
	h.check("a rule converts through arithmetic, and the value is a number to compare",
		converted.len == 1 and converted[0].binds["f"] == 50.72)
	back = t.parseRule("has-celsius-value(?p, ?c) => has-fahrenheit-value(?p, ?f), " +
		"equal(?c, divide(multiply(subtract(?f, 32), 5), 9))")
	roundTrip = t.proveGoals(t.SpoTriple.parse("has-celsius-value(berlin, ?c)"),
		[spo("berlin", "has-fahrenheit-value", 50.72)], [rule(back.head, back.body)], 2)
	h.check("and the rule back again lands a floating hair from the reading it started from",
		roundTrip.len == 1 and abs(roundTrip[0].binds["c"] - 10.4) < 0.000001)
	rounded = t.parseRule("has-celsius-value(?p, ?c) => has-fahrenheit-value(?p, ?f), " +
		"equal(?c, round(divide(multiply(subtract(?f, 32), 5), 9), 6))")
	exactly = t.proveGoals(t.SpoTriple.parse("has-celsius-value(berlin, ?c)"),
		[spo("berlin", "has-fahrenheit-value", 50.72)], [rule(rounded.head, rounded.body)], 2)
	h.check("rounding the way back makes the pair cancel exactly",
		exactly.len == 1 and exactly[0].binds["c"] == 10.4)
	// The hour a rule's answer holds for is matched the way a fact's is: a question about one hour
	// takes only the derivation whose reading covered it, and ?when takes that hour.
	hourly = [
		t.SpoTriple.make("berlin", "has-temperature-2m", 10.4, "[2026-11-25 15:00, 2026-11-25 16:00]"),
		t.SpoTriple.make("berlin", "has-temperature-2m", 12, "[2026-11-25 16:00, 2026-11-25 17:00]")]
	conversions = [rule(conversion.head, conversion.body)]
	t.clock = "2026-11-25 13:30:00"
	hourOut = t.proveGoals(t.SpoTriple.parse(
		"has-fahrenheit-value(berlin, ?f) @ add-hours(has-time(session, ?now), 3)"),
		hourly, conversions, 2)
	h.check("a question about one hour takes only the conversion whose reading covers it",
		hourOut.len == 1 and hourOut[0].binds["f"] == 53.6)
	spanned = t.proveGoals(t.SpoTriple.parse("has-fahrenheit-value(berlin, ?f) @ ?when"),
		hourly, conversions, 2)
	h.check("and ?when takes the hour the reading it converted held for",
		spanned.len == 2 and spanned[0].binds["when"] == "[2026-11-25 15:00, 2026-11-25 16:00]")
	t.clock = null

	// ── A negation is scoped to the hour the body settled ───────────────────
	// 'not(... @ ?now)' is proved under the bindings the conditions before it made, so it asks
	// about that hour: a reading at another hour neither answers the negation nor rules it out,
	// while one at that hour rules it out. Without the '@' the negation is about every hour, and
	// the same body rules both hours out.
	weather = [
		t.SpoTriple.make("berlin", "has-temperature-2m", 8, "[2026-11-22 17:00, 2026-11-22 18:00]"),
		t.SpoTriple.make("berlin", "has-temperature-2m", 9, "[2026-11-22 18:00, 2026-11-22 19:00]"),
		t.SpoTriple.make("berlin", "has-precipitation-2m", 0.4, "[2026-11-22 17:00, 2026-11-22 18:00]")]
	dryAt = t.parseRule("is-cold-and-dry(?p, ?t) => and(has-temperature-2m(?p, ?t) @ ?now, " +
		"less-than(?t, 10), not(has-precipitation-2m(?p, ?mm) @ ?now))")
	narrowed = t.proveGoals(t.SpoTriple.parse("is-cold-and-dry(berlin, ?t)"), weather,
		[rule(dryAt.head, dryAt.body)], 2)
	h.check("a not(...) in a rule body asks about the hour the body settled",
		narrowed.len == 1 and narrowed[0].binds["t"] == 9)
	everyHour = t.parseRule("is-cold-and-open(?p, ?t) => and(has-temperature-2m(?p, ?t), " +
		"less-than(?t, 10), not(has-precipitation-2m(?p, ?mm)))")
	h.check("while the same body without one is about every hour, and rules both out",
		t.proveGoals(t.SpoTriple.parse("is-cold-and-open(berlin, ?t)"), weather,
			[rule(everyHour.head, everyHour.body)], 2).len == 0)

	// ── A body's window binds its ends through proving ──────────────────────
	// The ends '@ [?from, ?to]' names are bindings the conditions after it read, the way a single
	// '?when' is: one can ask at that hour, and a constraint can compare it.
	windowWeather = [
		t.SpoTriple.make("berlin", "has-temperature-2m", 8, "[2026-11-22 17:00, 2026-11-22 18:00]"),
		t.SpoTriple.make("berlin", "has-temperature-2m", 9, "[2026-11-22 18:00, 2026-11-22 19:00]"),
		t.SpoTriple.make("berlin", "has-precipitation-2m", 0.4, "[2026-11-22 17:00, 2026-11-22 18:00]"),
		t.SpoTriple.make("berlin", "has-precipitation-2m", 0.2, "[2026-11-22 18:00, 2026-11-22 19:00]")]
	wetAtHour = t.parseRule("rained-when-cold(?p, ?mm) => " +
		"and(has-temperature-2m(?p, ?t) @ [?from, ?to], has-precipitation-2m(?p, ?mm) @ ?from)")
	atHour = t.proveGoals(t.SpoTriple.parse("rained-when-cold(berlin, ?mm)"), windowWeather,
		[rule(wetAtHour.head, wetAtHour.body)], 2)
	// One answer per hour, each the rain at that hour: asked every hour it would be four.
	found = []
	for answer in atHour
		found.push(str(answer.binds["mm"]))
	end for
	found.sort
	h.check("a body's window binds the hour a later condition asks at",
		found.join("|") == "0.2|0.4")
	duskOnly = t.parseRule("dusk-rain(?p, ?mm) => " +
		"and(has-temperature-2m(?p, ?t) @ [?from, ?to], equal(?to, 2026-11-22 18:00:00), " +
		"has-precipitation-2m(?p, ?mm) @ ?from)")
	dusk = t.proveGoals(t.SpoTriple.parse("dusk-rain(berlin, ?mm)"), windowWeather,
		[rule(duskOnly.head, duskOnly.body)], 2)
	h.check("and a constraint compares the end it named",
		dusk.len == 1 and dusk[0].binds["mm"] == 0.4)

	// ── The question names one hour for the whole body ──────────────────────
	// A body of two conditions over a day's readings concludes the window that spans the hours they
	// came from, so asking about an hour inside that window used to take an answer the body had
	// drawn from two other hours. The question's '@' is the hour the body stands at instead.
	daybook = [
		t.SpoTriple.make("berlin", "has-temperature-2m", 5, "[2026-11-22 17:00, 2026-11-22 18:00]"),
		t.SpoTriple.make("berlin", "has-temperature-2m", 6, "[2026-11-22 19:00, 2026-11-22 20:00]"),
		t.SpoTriple.make("berlin", "has-precipitation-2m", 0.4, "[2026-11-22 19:00, 2026-11-22 20:00]")]
	dampRule = t.parseRule("damp(?p, yes) => and(has-temperature-2m(?p, ?t), " +
		"has-precipitation-2m(?p, ?mm), greater-than(?mm, 0))")
	damper = [rule(dampRule.head, dampRule.body)]
	wholeDay = t.proveGoals(t.SpoTriple.parse("damp(berlin, ?a)"), daybook, damper, 2)
	wholeDayAt = []
	for answer in wholeDay
		wholeDayAt.push(answer.at)
	end for
	wholeDayAt.sort
	h.check("a body naming no hour reads them all, and concludes the window that spans them",
		wholeDayAt.join("|") ==
			"[2026-11-22 17:00:00, 2026-11-22 20:00:00]|[2026-11-22 19:00, 2026-11-22 20:00]")
	atDusk = t.proveGoals(t.SpoTriple.parse("damp(berlin, ?a) @ 2026-11-22 19:30"), daybook,
		damper, 2)
	h.check("the hour the question names is the hour the body reads",
		atDusk.len == 1 and atDusk[0].at == "[2026-11-22 19:00, 2026-11-22 20:00]")
	h.check("and an hour the body read nothing at is no answer, though the window spans it",
		t.proveGoals(t.SpoTriple.parse("damp(berlin, ?a) @ 2026-11-22 17:30"), daybook, damper,
			2).len == 0)
	// A condition naming its own moment keeps it, so a rule that is about the day still answers the
	// question that names an hour, as long as the reading it names covers that hour.
	ownHour = t.parseRule("was-cold(?p, yes) => has-temperature-2m(?p, ?t) @ 2026-11-22 17:30, " +
		"less-than(?t, 10)")
	h.check("a condition that names its own hour keeps it",
		t.proveGoals(t.SpoTriple.parse("was-cold(berlin, ?a) @ 2026-11-22 17:30"), daybook,
			[rule(ownHour.head, ownHour.body)], 2).len == 1 and
			t.proveGoals(t.SpoTriple.parse("was-cold(berlin, ?a) @ 2026-11-22 19:30"), daybook,
				[rule(ownHour.head, ownHour.body)], 2).len == 0)

	// ── A fold is worked out at the hour too ────────────────────────────────
	// A fold's body is the rule's body: the count and the total are over the readings the question
	// named, not over every hour the session holds. Each rule here stands on one reading as well as
	// folding, so the answer holds for the hour both of them read.
	daysReadings = [
		t.SpoTriple.make("berlin", "has-temperature-2m", 5, "[2026-11-22 17:00, 2026-11-22 18:00]"),
		t.SpoTriple.make("berlin", "has-temperature-2m", 6, "[2026-11-22 18:00, 2026-11-22 19:00]"),
		t.SpoTriple.make("berlin", "has-temperature-2m", 20, "[2026-11-22 19:00, 2026-11-22 20:00]")]
	coldCount = t.parseRule("cold-brief(?p, ?n) => and(has-temperature-2m(?p, ?t), " +
		"equal(?n, count(and(has-temperature-2m(?p, ?temp), less-than(?temp, 10)))))")
	countedAll = t.proveGoals(t.SpoTriple.parse("cold-brief(berlin, ?n)"), daysReadings,
		[rule(coldCount.head, coldCount.body)], 2)
	h.check("a count over the day's cold readings counts them all", countedAll[0].binds["n"] == 2)
	countedDusk = t.proveGoals(t.SpoTriple.parse("cold-brief(berlin, ?n) @ 2026-11-22 18:30"),
		daysReadings, [rule(coldCount.head, coldCount.body)], 2)
	h.check("and the hour the question names is the count it takes",
		countedDusk.len == 1 and countedDusk[0].binds["n"] == 1)
	heatTotal = t.parseRule("heat-so-far(?p, ?t) => and(has-temperature-2m(?p, ?x), " +
		"equal(?t, sum(?temp, has-temperature-2m(?p, ?temp))))")
	totalledDay = t.proveGoals(t.SpoTriple.parse("heat-so-far(berlin, ?t)"), daysReadings,
		[rule(heatTotal.head, heatTotal.body)], 2)
	h.check("a total adds the day's readings", totalledDay[0].binds["t"] == 31)
	totalledHour = t.proveGoals(t.SpoTriple.parse("heat-so-far(berlin, ?t) @ 2026-11-22 18:30"),
		daysReadings, [rule(heatTotal.head, heatTotal.body)], 2)
	h.check("and adds only the hour the question named",
		totalledHour.len == 1 and totalledHour[0].binds["t"] == 6)
	warmest = t.parseRule("warmest-so-far(?p, ?t) => and(has-temperature-2m(?p, ?x), " +
		"equal(?t, max(?temp, has-temperature-2m(?p, ?temp))))")
	bestDay = t.proveGoals(t.SpoTriple.parse("warmest-so-far(berlin, ?t)"), daysReadings,
		[rule(warmest.head, warmest.body)], 2)
	h.check("a max keeps the day's warmest reading", bestDay[0].binds["t"] == 20)
	bestDusk = t.proveGoals(t.SpoTriple.parse("warmest-so-far(berlin, ?t) @ 2026-11-22 18:30"),
		daysReadings, [rule(warmest.head, warmest.body)], 2)
	h.check("and keeps the warmest at the hour the question named",
		bestDusk.len == 1 and bestDusk[0].binds["t"] == 6)
	// A body that is only a fold has no reading of its own, so the fold's proof carries the readings
	// it stood on: the answer holds for the hours they cover, and an hour the question names is read
	// by the fold rather than filtering an answer that had no hour to offer.
	onlyFold = t.parseRule("cold-count(?p, ?n) => equal(?n, " +
		"count(and(has-temperature-2m(?p, ?t), less-than(?t, 10))))")
	countedDay = t.proveGoals(t.SpoTriple.parse("cold-count(berlin, ?n)"), daysReadings,
		[rule(onlyFold.head, onlyFold.body)], 2)
	h.check("a body that is only a count holds for the hours it counted",
		countedDay.len == 1 and countedDay[0].binds["n"] == 2 and
			countedDay[0].at == "[2026-11-22 17:00:00, 2026-11-22 19:00:00]")
	countedAtHour = t.proveGoals(t.SpoTriple.parse("cold-count(berlin, ?n) @ 2026-11-22 18:30"),
		daysReadings, [rule(onlyFold.head, onlyFold.body)], 2)
	h.check("and answers the hour the question names rather than being dropped by it",
		countedAtHour.len == 1 and countedAtHour[0].binds["n"] == 1 and
			countedAtHour[0].at == "[2026-11-22 18:00, 2026-11-22 19:00]")
	// Those readings are the proofs the answer stands on, so it is only as sure as the least sure of
	// them - the weakest link a rule's own body already answers by.
	tinted = [
		t.SpoTriple.make("berlin", "has-temperature-2m", 5, "[2026-11-22 17:00, 2026-11-22 18:00]", 90),
		t.SpoTriple.make("berlin", "has-temperature-2m", 6, "[2026-11-22 18:00, 2026-11-22 19:00]", 40)]
	tintedCount = t.proveGoals(t.SpoTriple.parse("cold-count(berlin, ?n)"), tinted,
		[rule(onlyFold.head, onlyFold.body)], 2)
	h.check("a fold's answer is as sure as the least sure reading it counted",
		tintedCount.len == 1 and tintedCount[0].binds["n"] == 2 and
			tintedCount[0].at == "[2026-11-22 17:00:00, 2026-11-22 19:00:00]" and
			tintedCount[0].confidence == 40)
	// Both sides of an 'equal' can be folds, and the hour the question names is every fold's: the
	// count of the hour's readings matches the count of its cold ones only at an hour that holds
	// one of each, so a right-hand count still reading the whole day answers nothing.
	pairedCount = t.parseRule("paired-count(?p, yes) => equal(" +
		"count(and(has-temperature-2m(?p, ?t), less-than(?t, 10))), " +
		"count(and(has-temperature-2m(?p, ?w))))")
	pairedHour = t.proveGoals(t.SpoTriple.parse("paired-count(berlin, ?v) @ 2026-11-22 18:30"),
		daysReadings, [rule(pairedCount.head, pairedCount.body)], 2)
	h.check("a fold on either side of an 'equal' reads at the hour the question names",
		pairedHour.len == 1 and pairedHour[0].binds["v"] == "yes" and
			pairedHour[0].at == "[2026-11-22 18:00, 2026-11-22 19:00]")
	pairedDay = t.proveGoals(t.SpoTriple.parse("paired-count(berlin, ?v)"), daysReadings,
		[rule(pairedCount.head, pairedCount.body)], 2)
	h.check("and the two totals are compared, so two cold readings are not three",
		pairedDay.len == 0)
	// A sum groups by the names the answer already holds, so a subject the rule leaves free gets a
	// total each rather than one total over every subject's readings. A count is the same fold
	// without a value, so it groups by those names the same way.
	weights = [
		t.SpoTriple.make("slice-1", "has-weight", 5, null),
		t.SpoTriple.make("slice-1", "has-weight", 7, null),
		t.SpoTriple.make("slice-2", "has-weight", 100, null)]
	sliceWeight = t.parseRule("slice-weight(?s, ?total) => " +
		"equal(?total, sum(?w, has-weight(?s, ?w)))")
	groupedGoal = t.SpoTriple.parse("slice-weight(?s, ?total)")
	grouped = []
	for answer in t.proveGoals(groupedGoal, weights, [rule(sliceWeight.head, sliceWeight.body)], 2)
		grouped.push(answerText(groupedGoal, answer))
	end for
	grouped.sort
	namedSlice = t.proveGoals(t.SpoTriple.parse("slice-weight(slice-1, ?total)"), weights,
		[rule(sliceWeight.head, sliceWeight.body)], 2)
	h.check("a fold groups by the subject the rule leaves free, one total each",
		grouped.join("|") == "slice-weight(slice-1, 12)|slice-weight(slice-2, 100)" and
			namedSlice.len == 1 and namedSlice[0].binds["total"] == 12)
	groupedCountGoal = t.SpoTriple.parse("slice-size(?s, ?n)")
	groupedCounts = []
	for answer in t.proveGoals(groupedCountGoal, weights, [tallyRule], 2)
		groupedCounts.push(answerText(groupedCountGoal, answer))
	end for
	groupedCounts.sort
	h.check("and a count groups by the same name, one tally per subject",
		groupedCounts.join("|") == "slice-size(slice-1, 2)|slice-size(slice-2, 1)")
end function
