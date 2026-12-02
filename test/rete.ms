// Cases for the forward chain: what a rule set derives once, how a fact that arrives later
// only meets what it can, and which bodies a chain cannot run.
//
// The last group runs the family's own rules and holds the network against the backward
// search: the two have to agree about what is true, and where they do not - a symmetric rule
// asked as an open question, a body that concludes from an absence - the difference is the
// point rather than a fault.

run = function(t, ruleModule, reteModule, factsLoader, rulesLoader, h)
	"Checks the network on hand-built knowledge bases and against the family's own rules."

	spo = function(s, p, o)
		return t.SpoTriple.make(s, p, o)
	end function
	v = function(name)
		return t.var(name)
	end function
	rule = function(head, body)
		return ruleModule.Rule.make(head, body)
	end function
	build = function(ruleList, factList)
		net = reteModule.Rete.make(t, ruleList)
		net.add(factList)
		return net
	end function
	texts = function(items)
		out = []
		for item in items
			out.push(item.text)
		end for
		out.sort
		return out
	end function
	holds = function(items, wanted)
		for text in items
			if text == wanted then return true
		end for
		return false
	end function
	derivedTexts = function(net)
		"What the chain concluded, as lines, since an entry carries the fact and the reasons for it."
		out = []
		for entry in net.derived
			out.push(entry.fact.text)
		end for
		out.sort
		return out
	end function
	orderedFacts = function(net)
		"Every fact in working memory in the order it arrived, which a rebuild out of the claim maps has to keep."
		out = []
		for fact in net.facts
			out.push(fact.text)
		end for
		return out
	end function
	orderedDerived = function(net)
		"Every conclusion in the order it was drawn, rather than sorted the way derivedTexts gives it."
		out = []
		for entry in net.derived
			out.push(entry.fact.text)
		end for
		return out
	end function
	without = function(items, goneTexts)
		"The items whose text is not one that left, in the order they were in."
		out = []
		for item in items
			if not holds(goneTexts, item) then out.push(item)
		end for
		return out
	end function
	occurrences = function(items, wanted)
		found = 0
		for item in items
			if item.text == wanted then found = found + 1
		end for
		return found
	end function

	// ── A chain derives once, and only once ─────────────────────────────────

	// The simplest chain there is: every parent fact is also a child fact, the other way round.
	childRule = rule(spo(v("x"), "is-child-of", v("y")), [spo(v("y"), "is-parent-of", v("x"))])
	childNet = build([childRule], [spo("walter", "is-parent-of", "bill"),
		spo("doris", "is-parent-of", "bill")])

	h.check("a chain concludes from the facts it is given",
		holds(texts(childNet.derivedOf("is-child-of")), "is-child-of(bill, walter)"))
	h.check("and concludes each one once", childNet.derived.len == 2)
	h.check("the fact the rule read is still there", childNet.facts.len == 4)
	h.check("the working memory holds what was given and what was derived",
		holds(texts(childNet.facts), "is-parent-of(doris, bill)"))
	h.check("a fact no condition asks about joins nothing", childNet.stats.joins == 2)

	// Adding a fact already known is not a second fact, and sets nothing off.
	again = childNet.add(spo("walter", "is-parent-of", "bill"))
	h.check("a fact already known is not added again", again == 0)
	h.check("and it derives nothing further", childNet.derived.len == 2)

	// A reading and a typed fact that say the same thing are one claim, whatever answered it.
	claimNet = build([childRule], [spo("walter", "is-parent-of", "bill"),
		t.SpoTriple.make("walter", "is-parent-of", "bill", null, 100, "ipwho.is/lookup", "2026-11-21")])
	h.check("a service's reading and a typed fact are one claim",
		occurrences(claimNet.facts, "is-parent-of(walter, bill)") == 1)
	h.check("the claim still answers as a fact", occurrences(claimNet.facts, "is-child-of(bill, walter)") == 1)

	// ── What a conclusion inherits from its body ────────────────────────────

	// A rule's head is written bare, so what a conclusion says about its own moment, certainty
	// and source is what the readings its body stood on said: the first of them, and the weakest
	// confidence - the rule the backward search answers by, applied on this side too.
	readFact = function(line)
		return t.SpoTriple.parse(line)
	end function
	prizeRule = rule(spo(v("x"), "prize-holder", "sprint"), [spo(v("x"), "won-prize", "sprint")])
	annotatedNet = build([prizeRule],
		[readFact("won-prize(bill, sprint) @ 2026-05-05 ~ 80% # open-meteo/forecast 2026-05-01")])
	h.check("an annotated fact derives a conclusion with its window and certainty, and no service",
		holds(texts(annotatedNet.derivedOf("prize-holder")),
			"prize-holder(bill, sprint) @ 2026-05-05 ~ 80%"))

	// Two readings that disagree about how sure they are: the conclusion is only as sure as the
	// least sure of them, and speaks for the window they share - here they never meet, so the
	// span between them - with the service of the first.
	detailsRule = rule(spo(v("x"), "prize-details", v("c")),
		[spo(v("x"), "won-prize", "sprint"), spo(v("x"), "has-prize-city", v("c"))])
	mixedNet = build([detailsRule],
		[readFact("won-prize(bill, sprint) @ 2026-05-05 ~ 80% # open-meteo/forecast 2026-05-01"),
		readFact("has-prize-city(bill, dallas) @ 2026-05-06 ~ 40% # ipwho.is/lookup 2026-05-02")])
	h.check("the conclusion is as sure as the least sure reading",
		holds(texts(mixedNet.derivedOf("prize-details")),
			"prize-details(bill, dallas) @ [2026-05-05, 2026-05-06] ~ 40%"))
	picked = mixedNet.derivedOf("prize-details")
	h.check("and holds the shared window and certainty as its own, naming no service",
		picked.len == 1 and picked[0].at == "[2026-05-05, 2026-05-06]" and picked[0].confidence == 40 and
			picked[0].source == null and picked[0].fetched == null)

	// Two hours that abut share no instant: the first stops where the second starts, so the
	// conclusion covers both hours rather than the seam between them - the search's rule, on
	// this side too.
	hoursRule = rule(spo("berlin", "has-icy-road", "yes"),
		[spo("berlin", "has-temperature-2m", v("t")), spo("berlin", "has-precipitation", v("mm"))])
	hoursNet = build([hoursRule],
		[readFact("has-temperature-2m(berlin, -2) @ [2026-11-22 17:00, 2026-11-22 18:00]"),
			readFact("has-precipitation(berlin, 0.4) @ [2026-11-22 18:00, 2026-11-22 19:00]")])
	h.check("two hours that abut conclude over both",
		holds(texts(hoursNet.derivedOf("has-icy-road")),
			"has-icy-road(berlin, yes) @ [2026-11-22 17:00:00, 2026-11-22 19:00:00]"))

	// A body of bare facts carries nothing, so its conclusion is the bare head it always was.
	bareNet = build([prizeRule], [spo("bill", "won-prize", "sprint")])
	bareTexts = texts(bareNet.derivedOf("prize-holder"))
	h.check("a body of bare facts concludes a fact with no annotations",
		bareTexts.len == 1 and bareTexts[0] == "prize-holder(bill, sprint)")

	// ── Incremental: a fact meets what is already waiting ───────────────────

	// Two children of one parent are not yet siblings: the token waits in the chain until the
	// second parent fact arrives, which is the half of Rete a re-run of the closure would pay
	// for again.
	siblingRule = rule(spo(v("x"), "is-sibling-of", v("y")),
		[spo(v("p"), "is-parent-of", v("x")), spo(v("p"), "is-parent-of", v("y")),
			t.NotEqual.make(v("x"), v("y"))])
	siblingNet = reteModule.Rete.make(t, [siblingRule])
	siblingNet.add(spo("walter", "is-parent-of", "bill"))
	h.check("one parent fact proves no siblings yet", siblingNet.derived.len == 0)
	joinsBefore = siblingNet.stats.joins
	siblingNet.add(spo("walter", "is-parent-of", "george"))
	h.check("the second parent fact makes the pair",
		holds(texts(siblingNet.derivedOf("is-sibling-of")), "is-sibling-of(bill, george)"))
	h.check("both directions are derived", siblingNet.derived.len == 2)
	// The new fact is one token against the parent it meets, and the pair it makes, on down the
	// chain: a constant amount of work, not the knowledge base again.
	h.check("and the fact that arrived is joined a handful of times, not a closure's worth",
		siblingNet.stats.joins - joinsBefore <= 8)

	// ── A memory a token can look up ────────────────────────────────────────

	// A token that has settled a field walks only the facts under it. Bill has two siblings among
	// nine of the shape, and the parent fact arriving meets those two: a memory walked whole would
	// join all nine.
	auntRule = rule(spo(v("x"), "has-aunt", v("a")),
		[spo(v("x"), "is-parent-of", v("p")), spo(v("p"), "is-sibling-of", v("a"))])
	auntNet = reteModule.Rete.make(t, [auntRule])
	auntNet.add([spo("bill", "is-sibling-of", "zoe"), spo("bill", "is-sibling-of", "yan"),
		spo("anna", "is-sibling-of", "bob"), spo("cara", "is-sibling-of", "dana"),
		spo("eli", "is-sibling-of", "fay"), spo("gus", "is-sibling-of", "hal"),
		spo("ivy", "is-sibling-of", "jon"), spo("kim", "is-sibling-of", "lou"),
		spo("mel", "is-sibling-of", "ned")])
	joinsBefore = auntNet.stats.joins
	auntNet.add(spo("walter", "is-parent-of", "bill"))
	// One join where nothing is bound yet, and the two siblings of bill's beside it.
	h.check("a token walks only the facts its settled field can meet",
		auntNet.stats.joins - joinsBefore == 3)
	h.check("and it concludes the aunts those facts give", auntNet.derived.len == 2)

	// What is taken back leaves the lists a token walks: the sister that left is not looked up
	// again, so the token that arrives afterwards walks what is held and no more.
	auntNet.retract(spo("bill", "is-sibling-of", "zoe"))
	h.check("a sibling taken back takes its aunt with it", auntNet.derived.len == 1)
	joinsBefore = auntNet.stats.joins
	auntNet.add(spo("bill", "is-sibling-of", "wes"))
	h.check("and the fact arriving after it is joined once", auntNet.stats.joins - joinsBefore == 1)
	joinsBefore = auntNet.stats.joins
	auntNet.add(spo("doris", "is-parent-of", "bill"))
	h.check("a token walks what is left of the memory, and no more",
		auntNet.stats.joins - joinsBefore == 3)
	dorisAunts = texts(auntNet.derivedOf("has-aunt"))
	h.check("and the aunts it concludes are the ones still held",
		holds(dorisAunts, "has-aunt(doris, yan)") and holds(dorisAunts, "has-aunt(doris, wes)") and
			not holds(dorisAunts, "has-aunt(doris, zoe)"))

	// The other direction: a fact arriving walks only the tokens that can meet it. Two parents are
	// waiting on different children, and the sibling fact is bill's, so lisa's token is not tried.
	strangerNet = reteModule.Rete.make(t, [auntRule])
	strangerNet.add([spo("walter", "is-parent-of", "bill"), spo("doris", "is-parent-of", "lisa")])
	joinsBefore = strangerNet.stats.joins
	strangerNet.add(spo("bill", "is-sibling-of", "wes"))
	h.check("a fact walks only the tokens that can meet it",
		strangerNet.stats.joins - joinsBefore == 1)
	h.check("and concludes the aunt the pair gives",
		holds(texts(strangerNet.derivedOf("has-aunt")), "has-aunt(walter, wes)"))

	// And a token taken back is not walked again: lisa's parent fact leaves, so a sibling fact for
	// lisa meets nothing, whichever list it would have been looked up in.
	strangerNet.retract(spo("doris", "is-parent-of", "lisa"))
	joinsBefore = strangerNet.stats.joins
	strangerNet.add(spo("lisa", "is-sibling-of", "wes"))
	h.check("a token taken back is not walked again", strangerNet.stats.joins - joinsBefore == 0)
	h.check("so no aunt is concluded for the parent that left",
		strangerNet.derivedOf("has-aunt").len == 1)

	// ── A caller closing a slice ────────────────────────────────────────

	// The tokens waiting on a number below the one it names go, since it has said nothing more
	// will arrive about what lies before it.
	sliceRule = rule(spo(v("r"), "has-value", v("v")),
		[spo(v("r"), "at-slice", v("t")), spo(v("r"), "has-input", v("v"))])
	sliceNet = reteModule.Rete.make(t, [sliceRule])
	sliceNet.add([spo("a", "at-slice", 0), spo("b", "at-slice", 1), spo("c", "at-slice", 1)])
	joinsBefore = sliceNet.stats.joins
	sliceNet.add(spo("a", "has-input", 10))
	h.check("a token waits with the slice it read", sliceNet.stats.joins - joinsBefore == 1)
	h.check("and the fact it met concludes", sliceNet.derived.len == 1)
	closed = sliceNet.forgetBefore(["t"], 1)
	h.check("closing below a slice lets the tokens behind it go", closed == 1)
	h.check("so a fact about what is closed concludes nothing",
		sliceNet.add(spo("a", "has-input", 11)) == 1 and sliceNet.derived.len == 1)
	h.check("while a fact about an open slice still does",
		sliceNet.add(spo("b", "has-input", 20)) == 2 and sliceNet.derived.len == 2)

	// The constraint is a node of its own: a person is never their own sibling, and the
	// candidate the join makes is dropped by the test rather than by a search.
	h.check("nobody is their own sibling",
		holds(texts(siblingNet.derivedOf("is-sibling-of")), "is-sibling-of(bill, bill)") == false)

	// ── The alpha layer is shared ───────────────────────────────────────────

	// Two rules asking the same condition share one memory for it: the variable names belong
	// to the rules that wrote them, not to the shape of the condition.
	shared = build([
		rule(spo(v("x"), "one", v("y")), [spo(v("x"), "p", v("y"))]),
		rule(spo(v("x"), "two", v("y")), [spo(v("x"), "p", v("y")), spo(v("x"), "q", v("y"))]),
	], [spo("a", "p", "b")])
	h.check("two rules asking one shape share one memory", shared.alphaByShape.len == 2)
	h.check("each condition still has its own join node", shared.betas.len == 3)

	// A settled field is part of the shape: has-gender(?x, male) is not has-gender(?x, ?g).
	genderShape = build([
		rule(spo(v("x"), "is-male", "male"), [spo(v("x"), "has-gender", "male")]),
	], [spo("bill", "has-gender", "male"), spo("clara", "has-gender", "female")])
	h.check("a settled field narrows the memory it belongs to",
		genderShape.alphaByShape.len == 1 and genderShape.derived.len == 1)
	h.check("and only the fact that passes it is used",
		holds(texts(genderShape.derivedOf("is-male")), "is-male(bill, male)"))

	// ── a body that offers a choice ─────────────────────────────────────────

	// or(...) is lowered before the network is built: each alternative is one way through the
	// body, so a rule with two readings is two chains with one head.
	inLawRule = rule(spo(v("x"), "is-in-law-of", v("y")), [t.Or.make([
		[spo(v("x"), "married-to", v("p")), spo(v("p"), "is-sibling-of", v("y"))],
		[spo(v("x"), "is-sibling-of", v("p")), spo(v("p"), "married-to", v("y"))],
	])])
	inLawNet = build([inLawRule, rule(spo(v("y"), "married-to", v("x")), [spo(v("x"), "married-to", v("y"))])], [
		spo("bill", "married-to", "susan"),
		spo("bill", "is-sibling-of", "george"),
		spo("george", "is-sibling-of", "bill"),
		spo("george", "married-to", "diane"),
	])
	h.check("a rule read two ways is two chains", inLawNet.terminals.len == 3)
	h.check("the first reading answers", holds(texts(inLawNet.derivedOf("is-in-law-of")), "is-in-law-of(susan, george)"))
	h.check("and the second does too", holds(texts(inLawNet.derivedOf("is-in-law-of")), "is-in-law-of(bill, diane)"))
	h.check("every pair the two readings give is concluded once",
		inLawNet.derivedOf("is-in-law-of").len == 4)

	// ── bodies a chain cannot run ───────────────────────────────────────────

	// A negation is not part of the network: a chain only adds, so a conclusion drawn from an
	// absence could not be taken back when a fact fills it.
	onlyChildRule = rule(spo(v("x"), "is-only-child-of", v("y")),
		[spo(v("y"), "is-parent-of", v("x")), t.Not.make([spo(v("x"), "is-sibling-of", v("q"))])])
	skipping = build([onlyChildRule, childRule], [spo("bill", "is-parent-of", "tim")])
	h.check("a body holding not(...) is left out of the network", skipping.skipped.len == 1)
	h.check("and says so", skipping.skipped[0].reason.indexOf("not(...)") != null)
	h.check("the rules that can run still run", skipping.derived.len == 1)
	h.check("nothing is concluded from an absence",
		skipping.derivedOf("is-only-child-of").len == 0)
	// Naming the hour inside the negation makes it no more runnable: the chain still cannot take a
	// conclusion back, so the rule is left out rather than run against every hour at once.
	scopedAbsence = rule(spo("berlin", "is-dry", "yes"),
		[t.SpoTriple.parse("has-temperature-2m(berlin, ?t) @ ?now"),
			t.constraintOf("less-than(?t, 10)"),
			t.Not.make([t.SpoTriple.parse("has-precipitation-2m(berlin, ?mm) @ ?now")])])
	scopedNet = build([scopedAbsence], [
		t.SpoTriple.make("berlin", "has-temperature-2m", 8, "[2026-11-22 17:00, 2026-11-22 18:00]"),
		t.SpoTriple.make("berlin", "has-precipitation-2m", 0.4, "[2026-11-22 18:00, 2026-11-22 19:00]")])
	h.check("a negation naming an hour is left out of the network",
		scopedNet.skipped.len == 1 and scopedNet.skipped[0].reason.indexOf("not(...)") != null)
	h.check("so no hour is concluded for it at all",
		scopedNet.derivedOf("is-dry").len == 0)

	// A head that concludes a variable its body never binds is not a fact any chain can state.
	unsafeRule = rule(spo(v("x"), "has-age", v("n")), [spo(v("x"), "has-birthdate", v("b"))])
	unsafeNet = build([unsafeRule], [spo("tim", "has-birthdate", "2002-04-05")])
	h.check("a head that concludes an unbound variable is left out", unsafeNet.skipped.len == 1)
	h.check("and says which rule and why",
		unsafeNet.skipped[0].reason.indexOf("never binds") != null and
			unsafeNet.skipped[0].reason.indexOf("has-age(?x, ?n)") != null)
	h.check("a chain with nothing to conclude derives nothing", unsafeNet.derived.len == 0)

	// A fold's body folds again: one fold at a time is what a group node works out, so the rule is
	// named rather than half-run.
	nestedRule = rule(spo(v("s"), "heaviest", v("b")), [t.Equal.make(v("b"),
		t.Max.make(v("w"), [t.Equal.make(v("w"),
			t.Sum.make(v("x"), [spo(v("s"), "has-weight", v("x"))]))]))])
	nestedNet = build([nestedRule], [spo("slice-1", "has-weight", 0.25)])
	h.check("a fold inside a fold is left out of the network", nestedNet.skipped.len == 1)
	h.check("and says so", nestedNet.skipped[0].reason.indexOf("folds again") != null)
	h.check("while the search still answers it", nestedNet.derived.len == 0)
	absentFold = rule(spo(v("s"), "weights", v("t")), [spo(v("s"), "has-weight", v("w")),
		t.Equal.make(v("t"), t.Sum.make(v("w"),
			[t.Not.make([spo(v("s"), "has-weight", v("w"))])]))])
	h.check("and a fold whose body asks for an absence",
		build([absentFold], []).skipped[0].reason.indexOf("not(...)") != null)

	// ── A fold's body as a subnetwork ───────────────────────────────────────
	// A fold is a node of its own now: its body is a chain of its own, every reading that chain
	// ends with goes into the group it belongs to, and the node fires one conclusion per group. A
	// value moves when a fact arrives or leaves, so the node withdraws what the old value
	// concluded before it fires the new one - the one thing a chain of joins cannot say.
	weightRule = rule(spo(v("s"), "weights", v("t")), [t.Equal.make(v("t"),
		t.Sum.make(v("w"), [spo(v("s"), "has-weight", v("w"))]))])
	weighted = build([weightRule], [spo("slice-1", "has-weight", 0.25),
		spo("slice-1", "has-weight", 0.5)])
	h.check("a fold's body is run as its own subnetwork",
		derivedTexts(weighted) == ["weights(slice-1, 0.75)"])
	// Both readings arrived in the one pass, and the value is claimed once at the end of it: the
	// conclusion is the total, not the first reading's value and then the total.
	h.check("and its value is claimed when the pass ends",
		weighted.derived.len == 1 and weighted.derived[0].reasons.len == 1)
	h.check("and the rule is no longer named as one to leave out", weighted.skipped.len == 0)
	logRule = rule(spo(v("s"), "log-of", v("l")), [t.Equal.make(v("l"),
		t.LogSum.make(v("w"), [spo(v("s"), "has-log", v("w"))]))])
	logSum = build([logRule], [spo("s", "has-log", 0), spo("s", "has-log", -0.5)])
	h.check("a log-sum-exp adds its readings in log space",
		round(logSum.derived[0].fact.object, 4) == 0.4741)

	// A group is the names the head asks for: one count per subject, each a conclusion of its own,
	// and the group the fold body bound is the one it is grouped by.
	childCount = rule(spo(v("p"), "has-child-count", v("n")), [t.Equal.make(v("n"),
		t.Count.make([spo(v("p"), "is-parent-of", v("c"))]))])
	counts = build([childCount], [spo("walter", "is-parent-of", "bill"),
		spo("walter", "is-parent-of", "tim"), spo("bill", "is-parent-of", "tim")])
	h.check("a fold concludes one fact per group", derivedTexts(counts) ==
		["has-child-count(bill, 1)", "has-child-count(walter, 2)"])
	// A value that moved withdraws what the old value concluded; the group that reads the same is
	// not touched, so its conclusion keeps its place in the order the chain derived them.
	counts.add(spo("walter", "is-parent-of", "bo"))
	h.check("a value that moved withdraws the conclusion it produced", derivedTexts(counts) ==
		["has-child-count(bill, 1)", "has-child-count(walter, 3)"])
	h.check("while a group that reads the same is left alone",
		counts.derived[0].fact.subject == "bill" and counts.derived[0].reasons.len == 1)
	counts.retract(spo("walter", "is-parent-of", "bo"))
	h.check("and a value that moves back concludes the old one again", derivedTexts(counts) ==
		["has-child-count(bill, 1)", "has-child-count(walter, 2)"])

	// Closing part of a chain leaves a fold alone. Its own token is what keeps its groups' claims,
	// so a slice behind it going takes the fold's body tokens and neither the conclusion nor the
	// withdrawal that a moved value needs.
	sliceWeights = rule(spo(v("s"), "weights", v("t")),
		[spo(v("s"), "at-slice", v("slice")),
			t.Equal.make(v("t"), t.Sum.make(v("w"), [spo(v("s"), "has-weight", v("w"))]))])
	closedWeights = build([sliceWeights], [spo("a", "at-slice", 1),
		spo("a", "has-weight", 0.5), spo("a", "has-weight", 0.25)])
	h.check("a fold concludes beside the slice it read",
		derivedTexts(closedWeights) == ["weights(a, 0.75)"])
	gone = closedWeights.forgetBefore(["slice"], 2)
	folds = 0
	for node in closedWeights.betas
		if node.kind == "group" then folds = node.left.len
	end for
	h.check("closing the slice behind a fold takes only the body's tokens, and leaves the fold",
		gone > 0 and folds == 1 and derivedTexts(closedWeights) == ["weights(a, 0.75)"])
	closedWeights.retract(spo("a", "has-weight", 0.25))
	h.check("and a retraction after that still withdraws what the moved value concluded",
		derivedTexts(closedWeights) == ["weights(a, 0.5)"])

	// A max picks one reading rather than adding them up, so the value comes with the bindings of
	// the reading it came from.
	heaviestRule = rule(spo(v("s"), "heaviest", v("b")), [t.Equal.make(v("b"),
		t.Max.make(v("w"), [spo(v("s"), "has-weight", v("w"))]))])
	h.check("a max concludes the largest of its readings",
		derivedTexts(build([heaviestRule], [spo("s", "has-weight", 0.25),
			spo("s", "has-weight", 0.5)])) == ["heaviest(s, 0.5)"])

	// The shape doc-dbn's own step has: conditions before the fold, the fold meeting a call, and a
	// condition after it. Two slices of two states, one edge per pair, one likelihood per state.
	stepRule = t.parseRule("has-log-alpha(?row, ?log) => and(at-slice(?row, ?t), " +
		"equal(?previous-slice, subtract(?t, 1)), is-state(?row, ?to), " +
		"is-state(?likelihood, ?to), has-log-likelihood(?likelihood, ?evidence), " +
		"equal(?log-total, log-sum-exp(?term, and(at-slice(?previous, ?previous-slice), " +
		"is-state(?previous, ?from), has-log-alpha(?previous, ?before), is-to(?edge, ?to), " +
		"is-from(?edge, ?from), has-log-transition(?edge, ?transition), " +
		"equal(?term, add(?before, ?transition))))), " +
		"equal(?log, add(?evidence, ?log-total)))")
	chainFacts = [spo("row-1", "at-slice", 1), spo("row-2", "at-slice", 2),
		spo("row-1", "has-log-alpha", 0)]
	for state in range(0, 1)
		chainFacts.push(spo("row-1", "is-state", state))
		chainFacts.push(spo("row-2", "is-state", state))
		chainFacts.push(spo("like-" + state, "is-state", state))
		chainFacts.push(spo("like-" + state, "has-log-likelihood", -0.5 - state))
		for from in range(0, 1)
			edge = "edge-" + from + "-" + state
			chainFacts.push(spo(edge, "is-from", from))
			chainFacts.push(spo(edge, "is-to", state))
			chainFacts.push(spo(edge, "has-log-transition", 0.5))
		end for
	end for
	stepped = build([stepRule], chainFacts)
	h.check("the chain's own step runs forwards, a fold meeting a call",
		stepped.derivedOf("has-log-alpha").len == 2 and
			round(stepped.derived[1].fact.object, 4) == -0.3069)
	h.check("and the other state's log is the log-sum-exp and its evidence",
		round(stepped.derived[0].fact.object, 4) == 0.6931)
	// A rule read from a file is a plain map with no text of its own, so a conclusion drawn with
	// one is explained by the rule's own text rather than by a field it does not have.
	explainedStep = stepped.explain(stepped.derived[0].fact).join(char(10))
	h.check("a parsed rule's conclusion explains the rule it came from",
		explainedStep.indexOf("=> rule has-log-alpha(?row, ?log) => at-slice(?row, ?t), ") != null)

	// ── Saying where a fact came from ───────────────────────────────────────

	explained = childNet.explain(spo("bill", "is-child-of", "walter")).join(char(10))
	h.check("an explained fact names the rule that concluded it",
		explained.indexOf("rule is-child-of(?x, ?y) => is-parent-of(?y, ?x)") != null)
	h.check("and the fact it stood on", explained.indexOf("is-parent-of(walter, bill)  => fact") != null)
	h.check("a fact that was given rather than derived says so",
		childNet.explain(spo("walter", "is-parent-of", "bill")).join("|").indexOf("=> fact") != null)

	// ── Taking a fact back ──────────────────────────────────────────────────
	// A conclusion keeps the reason it was drawn for, so a fact taken back takes with it what
	// stood on it and nothing else - which is the difference between a chain that can be
	// corrected and one that has to be built again.

	grandRule = rule(spo(v("x"), "is-grandparent-of", v("z")),
		[spo(v("x"), "is-parent-of", v("y")), spo(v("y"), "is-parent-of", v("z"))])
	lineage = build([childRule, grandRule], [spo("walter", "is-parent-of", "bill"),
		spo("bill", "is-parent-of", "tim"), spo("doris", "is-parent-of", "bill")])
	before = derivedTexts(lineage)
	// Three conclusions stand on the fact taken back - the child fact it makes and the two
	// grandparent facts that need it - and the fact itself makes four.
	taken = lineage.retract(spo("bill", "is-parent-of", "tim"))
	h.check("a fact taken back takes what stood on it", taken == 4 and lineage.derived.len == 2)
	h.check("and leaves what did not stand on it",
		holds(derivedTexts(lineage), "is-child-of(bill, walter)") and
			not holds(derivedTexts(lineage), "is-grandparent-of(walter, tim)"))
	h.check("the fact taken back is out of working memory",
		not holds(texts(lineage.facts), "is-parent-of(bill, tim)"))

	// Two rules that agree on what follows are two ways to take it back, not two facts.
	parentRead = rule(spo(v("x"), "is-family", v("y")), [spo(v("x"), "is-parent-of", v("y"))])
	spouseRead = rule(spo(v("x"), "is-family", v("y")), [spo(v("x"), "is-spouse-of", v("y"))])
	agreed = build([parentRead, spouseRead], [spo("anna", "is-parent-of", "bo"),
		spo("anna", "is-spouse-of", "bo")])
	h.check("a fact two rules agree on is one fact with two reasons",
		agreed.derived.len == 1 and agreed.derived[0].reasons.len == 2)
	agreed.retract(spo("anna", "is-parent-of", "bo"))
	h.check("taking one reason back leaves the fact the other concludes",
		agreed.derived.len == 1 and
			agreed.explain(spo("anna", "is-family", "bo")).join("|").indexOf("is-spouse-of") != null)
	agreed.retract(spo("anna", "is-spouse-of", "bo"))
	h.check("and the last reason takes it", agreed.derived.len == 0)

	// Putting the fact back builds the same closure again, since the memories it left are
	// exactly the ones the remaining facts support.
	lineage.add(spo("bill", "is-parent-of", "tim"))
	h.check("putting the fact back gives the closure it had", derivedTexts(lineage) == before)

	// ── Withdrawing a conclusion the chain drew ─────────────────────────────
	// A fold's value moves when a fact arrives, so the conclusion the old value produced has to
	// leave although every fact it stood on is still held. A retraction cannot say that - it is
	// seeded from what the caller holds - so a conclusion is withdrawn by naming it instead.
	offspringRule = rule(spo(v("x"), "is-offspring-of", v("y")), [spo(v("x"), "is-child-of", v("y"))])
	withdrawn = build([childRule, grandRule, offspringRule],
		[spo("walter", "is-parent-of", "bill"), spo("bill", "is-parent-of", "tim")])
	h.check("the chain drew the child facts, what stands on them and the grandparent",
		withdrawn.derived.len == 5)
	tookWith = withdrawn.withdraw(spo("tim", "is-child-of", "bill"))
	h.check("a withdrawn conclusion takes what stood on it",
		tookWith == 2 and withdrawn.derived.len == 3)
	h.check("and leaves the fact it stood on",
		holds(texts(withdrawn.facts), "is-parent-of(bill, tim)"))
	h.check("while what did not stand on it stays",
		holds(derivedTexts(withdrawn), "is-child-of(bill, walter)") and
			holds(derivedTexts(withdrawn), "is-grandparent-of(walter, tim)"))
	h.check("and nothing of what left is still in working memory",
		not holds(texts(withdrawn.facts), "is-child-of(tim, bill)") and
			not holds(texts(withdrawn.facts), "is-offspring-of(tim, bill)"))

	// A claim the caller holds is theirs whether a rule concluded it too or not, so a withdrawal
	// leaves it alone; one only the caller holds was never the chain's to withdraw.
	givenToo = build([childRule], [spo("walter", "is-parent-of", "bill"),
		spo("bill", "is-child-of", "walter")])
	h.check("a claim the caller also holds is not withdrawn",
		givenToo.withdraw(spo("bill", "is-child-of", "walter")) == 0 and
			holds(texts(givenToo.facts), "is-child-of(bill, walter)"))
	h.check("and one only the caller holds is not the chain's either",
		givenToo.withdraw(spo("walter", "is-parent-of", "bill")) == 0 and
			holds(texts(givenToo.facts), "is-parent-of(walter, bill)"))

	// A rule rebuilt from its text is the same rule: a caller holding the line rather than the
	// object still finds the reason to drop, which is what a fold's node does with a parsed rule.
	rebuiltNet = build([childRule], [spo("walter", "is-parent-of", "bill")])
	h.check("a rule rebuilt from its text still names its reason",
		rebuiltNet.withdraw(spo("bill", "is-child-of", "walter"), t.parseRule(childRule.text)) ==
			1 and rebuiltNet.derived.len == 0)

	// The rule named drops only its own reason, so a claim another rule still draws stays - which
	// is what a group node needs, since the claim it withdraws is its own.
	agreedAgain = build([parentRead, spouseRead], [spo("anna", "is-parent-of", "bo"),
		spo("anna", "is-spouse-of", "bo")])
	h.check("with the rule named only its reason goes",
		agreedAgain.withdraw(spo("anna", "is-family", "bo"), parentRead) == 0 and
			agreedAgain.derived.len == 1 and agreedAgain.derived[0].reasons.len == 1)
	h.check("and the claim with no rule named is withdrawn",
		agreedAgain.withdraw(spo("anna", "is-family", "bo")) == 1 and agreedAgain.derived.len == 0)

	// The lists the network answers with are rebuilt from the claim maps when a fact leaves,
	// rather than filtered, so what is left is only the same list if the maps keep the order
	// their keys arrived in. It is the assumption the bench's numbers rest on and the order the
	// README promises, so it is pinned here: the facts stay in arrival order, the conclusions in
	// the order they were drawn, and what a re-add brings back goes on the end rather than into
	// the place it had - a fact that arrives again is a new arrival.
	ordering = build([childRule, grandRule], [spo("walter", "is-parent-of", "bill"),
		spo("bill", "is-parent-of", "tim"), spo("doris", "is-parent-of", "bill")])
	factsBefore = orderedFacts(ordering)
	derivedBefore = orderedDerived(ordering)
	// The fact taken back, and the three conclusions that stood on it.
	leaving = ["is-parent-of(bill, tim)", "is-child-of(tim, bill)",
		"is-grandparent-of(walter, tim)", "is-grandparent-of(doris, tim)"]
	goneCount = ordering.retract(spo("bill", "is-parent-of", "tim"))
	// One of the four is the fact itself, so the other three are the conclusions drawn for it -
	// the ones a re-add has to draw again.
	drawnAnew = goneCount - 1
	h.check("a retraction leaves the facts in the order they arrived",
		orderedFacts(ordering) == without(factsBefore, leaving) and
			orderedFacts(ordering).len == factsBefore.len - goneCount)
	h.check("and leaves the conclusions in the order they were drawn",
		orderedDerived(ordering) == without(derivedBefore, leaving) and
			orderedDerived(ordering).len == derivedBefore.len - drawnAnew)

	ordering.add(spo("bill", "is-parent-of", "tim"))
	againFacts = orderedFacts(ordering)
	againDerived = orderedDerived(ordering)
	// The survivors keep the places the rebuild gave them, and what a re-add brings is added at
	// the end: passing a fact through the network never reorders the list a caller reads, so the
	// order stays arrival order with the gaps closed up.
	h.check("putting it back adds the fact at the end, not in the place it left",
		againFacts[:factsBefore.len - goneCount] == without(factsBefore, leaving) and
			againFacts.len == factsBefore.len and
			againFacts[factsBefore.len - goneCount] == "is-parent-of(bill, tim)")
	backAtTheEnd = againDerived[derivedBefore.len - drawnAnew:]
	backAtTheEnd.sort
	wasDrawn = []
	for text in derivedBefore
		if holds(leaving, text) then wasDrawn.push(text)
	end for
	wasDrawn.sort
	h.check("and draws the same conclusions again, after the ones that stayed",
		againDerived[:derivedBefore.len - drawnAnew] == without(derivedBefore, leaving) and
			backAtTheEnd == wasDrawn)

	// hold is the session's way of saying which facts it holds: what left is retracted with
	// what stood on it, what arrived is added, and the same list costs nothing at all.
	joinsBefore = lineage.stats.joins
	settled = lineage.hold([spo("walter", "is-parent-of", "bill"), spo("bill", "is-parent-of", "tim"),
		spo("doris", "is-parent-of", "bill")])
	h.check("holding the facts it already has changes nothing",
		settled.retracted == 0 and settled.added == 0 and lineage.stats.joins == joinsBefore)
	moved = lineage.hold([spo("walter", "is-parent-of", "bill"), spo("doris", "is-parent-of", "bill")])
	h.check("holding a smaller world takes the rest back", moved.retracted == 4 and
		not holds(derivedTexts(lineage), "is-grandparent-of(walter, tim)"))

	// A fact the caller added is the caller's to take back, not the chain's: it stays even when
	// the rule that also concluded it loses its reason.
	both = build([parentRead], [spo("cy", "is-parent-of", "di")])
	both.add(spo("cy", "is-family", "di"))
	both.retract(spo("cy", "is-parent-of", "di"))
	h.check("a fact the caller added stays when its rule's reason goes",
		both.derived.len == 0 and holds(texts(both.facts), "is-family(cy, di)"))

	// What is left after a retraction is what a network built on the facts that remain holds:
	// the same closure, reached by taking things out rather than by deriving them again. This is
	// the property the memories have to keep, since a match left standing would answer for a
	// world the network no longer holds.
	trimmed = build([childRule, grandRule], [spo("walter", "is-parent-of", "bill"),
		spo("bill", "is-parent-of", "tim"), spo("doris", "is-parent-of", "bill")])
	trimmed.retract(spo("bill", "is-parent-of", "tim"))
	rebuilt = build([childRule, grandRule], [spo("walter", "is-parent-of", "bill"),
		spo("doris", "is-parent-of", "bill")])
	h.check("a retracted network holds what one built on what is left holds",
		derivedTexts(trimmed) == derivedTexts(rebuilt) and
			texts(trimmed.facts) == texts(rebuilt.facts))

	// Taking every given fact back leaves nothing at all: there is no fact left for a conclusion
	// to stand on, so the closure goes with them. What is left has to be what a build on nothing
	// makes, and it is the case the bench measures as its largest retraction.
	everyGiven = [spo("walter", "is-parent-of", "bill"), spo("bill", "is-parent-of", "tim"),
		spo("doris", "is-parent-of", "bill")]
	emptied = build([childRule, grandRule], everyGiven)
	goneAll = emptied.retract(everyGiven)
	nothing = build([childRule, grandRule], [])
	h.check("taking every given fact back empties the closure",
		goneAll == 8 and emptied.facts.len == 0 and emptied.derived.len == 0)
	h.check("and leaves the network a build on nothing makes",
		texts(emptied.facts) == texts(nothing.facts) and
			derivedTexts(emptied) == derivedTexts(nothing))

	// ── What a caller may take back ────────────────────────────────────────
	// A conclusion is the chain's, not the caller's: taking one out would leave the network short
	// of something its own facts still support, so retract passes over it, and the way to remove
	// it is to take back a fact it stood on. A fact the caller added that a rule also concludes is
	// the caller's while they hold it, and a conclusion again when they take it back, since the
	// rule still says so - which is what keeps the closure from losing it.
	claimed = build([childRule], [spo("walter", "is-parent-of", "bill")])
	h.check("a conclusion the caller never added is not theirs to take back",
		claimed.retract(spo("bill", "is-child-of", "walter")) == 0 and
			claimed.derived.len == 1 and claimed.facts.len == 2)
	h.check("and it still says which rule drew it",
		claimed.explain(spo("bill", "is-child-of", "walter")).join("|").indexOf("=> rule") != null)

	claimed.add(spo("bill", "is-child-of", "walter"))
	h.check("a fact the caller adds that a rule had concluded stops being a conclusion",
		claimed.derived.len == 0 and claimed.facts.len == 2)
	h.check("and taking it back hands it to the chain rather than out of working memory",
		claimed.retract(spo("bill", "is-child-of", "walter")) == 0 and claimed.derived.len == 1 and
			claimed.facts.len == 2 and
			claimed.explain(spo("bill", "is-child-of", "walter")).join("|").indexOf("=> rule") != null)
	// It was handed back with the reason it stood on still pointing at that fact, so taking the
	// fact back is still what removes the conclusion.
	claimed.retract(spo("walter", "is-parent-of", "bill"))
	h.check("and the fact it stood on still takes it", claimed.derived.len == 0 and claimed.facts.len == 0)

	// Naming the same fact twice is naming it once: a second pass over a claim that has just been
	// handed back would take it out again, so [f, f] would read as one retraction and one removal.
	twice = build([childRule], [spo("walter", "is-parent-of", "bill")])
	twice.add(spo("bill", "is-child-of", "walter"))
	h.check("the same fact twice is taken once, and a conclusion is handed back once",
		twice.retract([spo("bill", "is-child-of", "walter"),
			spo("bill", "is-child-of", "walter")]) == 0 and
			twice.derived.len == 1 and twice.facts.len == 2)

	// A fact taken back and put back again leaves the index of what was drawn from it older than
	// the fact it names, so a conclusion handed back has to be put into it: otherwise the next
	// retraction of that fact would leave the conclusion standing on nothing.
	again = build([childRule], [spo("walter", "is-parent-of", "bill")])
	again.add(spo("bill", "is-child-of", "walter"))
	again.retract(spo("walter", "is-parent-of", "bill"))
	again.add(spo("walter", "is-parent-of", "bill"))
	again.retract(spo("bill", "is-child-of", "walter"))
	h.check("a conclusion handed back stands on the fact it came back with", again.derived.len == 1)
	again.retract(spo("walter", "is-parent-of", "bill"))
	h.check("and that fact still takes it", again.derived.len == 0 and again.facts.len == 0)

	// The same two facts in the other order: the caller's fact is held before the rule ever
	// concludes it, so no conclusion exists to be set aside - what the rule draws is set aside
	// instead, and the claim is the chain's again once the caller's fact is taken back.
	early = build([childRule], [])
	early.add(spo("bill", "is-child-of", "walter"))
	h.check("a fact the caller holds before the rule concludes it is theirs, not a conclusion",
		early.derived.len == 0 and early.facts.len == 1)
	early.add(spo("walter", "is-parent-of", "bill"))
	h.check("the rule concludes it and it is still the caller's fact",
		early.derived.len == 0 and early.facts.len == 2)
	early.retract(spo("bill", "is-child-of", "walter"))
	h.check("taking that fact back hands the claim to the chain",
		early.derived.len == 1 and early.facts.len == 2 and
			early.explain(spo("bill", "is-child-of", "walter")).join("|").indexOf("=> rule") != null)
	early.retract(spo("walter", "is-parent-of", "bill"))
	h.check("and the fact it stood on still takes it away",
		early.derived.len == 0 and early.facts.len == 0)

	// ── The ceiling is a stop, not a verdict ───────────────────────────────
	// A chain that keeps building facts stops at net.maxFacts rather than running for ever, and
	// the fact that would have crossed it is refused rather than misplaced. Room made by a
	// retraction is room again: the ceiling says how much the chain will hold at once, not how
	// much it will ever hold, so a network that once reached it is not finished for the run.
	capped = reteModule.Rete.make(t, [childRule])
	capped.maxFacts = 4
	capped.add([spo("walter", "is-parent-of", "bill"), spo("doris", "is-parent-of", "bill"),
		spo("anna", "is-parent-of", "bill")])
	// Two parents and the child each concludes fill the four places, so the third parent is the
	// fact that crosses the ceiling and is left out of working memory.
	h.check("a chain stops at its ceiling and refuses the fact that would cross it",
		capped.halted and capped.facts.len == 4 and
			not holds(texts(capped.facts), "is-parent-of(anna, bill)"))

	capped.retract(spo("doris", "is-parent-of", "bill"))
	h.check("a retraction that makes room lets the chain take facts again",
		capped.halted == false and capped.facts.len == 2)

	// The refused fact was never claimed, so it is not a fact already known: offered again with
	// room to hold it, it arrives with the conclusion its rule draws.
	h.check("the refused fact is new when it is offered again, and concludes",
		capped.add(spo("anna", "is-parent-of", "bill")) == 2 and
			holds(texts(capped.derivedOf("is-child-of")), "is-child-of(bill, anna)"))
	h.check("the ceiling still stops a chain that fills up again",
		capped.add(spo("cy", "is-parent-of", "bill")) == 0 and capped.halted)

	// ── The family's own rules, against the backward search ────────────────

	// Both engines over the shipped knowledge base: the network works forward from the 54
	// facts, and proveGoals is asked the same predicate as an open question afterwards.
	family = factsLoader.build(t)
	if family isa error then
		h.check("the family's facts load", false)
		return
	end if
	ruleSet = rulesLoader.build(t)
	if ruleSet isa error then
		h.check("the family's rules load", false)
		return
	end if
	net = reteModule.Rete.make(t, ruleSet)
	net.add(family)

	h.check("the shipped knowledge base derives a closure", net.derived.len > 100)
	h.check("two rules are left to backward chaining", net.skipped.len == 2)
	h.check("the age groups are where the absences are",
		net.skipped[0].rule.head.predicate == "is-only-child-of" and
			net.skipped[1].rule.head.predicate == "belongs-to-age-group")

	backwardTexts = function(predicate)
		goal = spo(v("x"), predicate, v("y"))
		answers = t.proveGoals(goal, family, ruleSet, 8)
		items = []
		for answer in answers
			items.push(t.substitute(goal, answer.binds))
		end for
		return texts(items)
	end function

	// The two agree wherever the network runs the rules: the forward set is the backward set.
	for predicate in ["is-child-of", "is-sibling-of", "is-brother-of", "is-sister-of",
		"is-uncle-of", "is-grandpa-of", "is-grandma-of", "has-age"]
		h.check("the two engines agree about " + predicate,
			texts(net.derivedOf(predicate)) == backwardTexts(predicate))
	end for

	// A symmetric rule asked as an open question is where they part: the search guards against
	// a loop by refusing a rule whose body has the goal's own shape, and with both sides of
	// married-to unbound that is exactly its own body, so the open question misses the in-laws
	// that hang off the derived direction. The chain has no such guard to need.
	inLaws = texts(net.derivedOf("is-in-law-of"))
	h.check("the chain finds every in-law", inLaws.len == 12)
	h.check("the open question reaches only the ones a stored marriage gives", backwardTexts("is-in-law-of").len == 6)
	groundProofs = 0
	for pair in [["diane", "bill"], ["diane", "henry"], ["rachel", "bill"], ["rachel", "george"],
		["susan", "george"], ["susan", "henry"]]
		if t.proveGoals(spo(pair[0], "is-in-law-of", pair[1]), family, ruleSet, 8).len == 1 then
			groundProofs = groundProofs + 1
		end if
	end for
	h.check("and a ground question proves each one the open question missed", groundProofs == 6)

	// What the network leaves out, the search still answers: an absence is true at the moment
	// it is asked, which is what gives not(...) its meaning.
	onlyChildren = t.proveGoals(spo(v("x"), "is-only-child-of", v("y")), family, ruleSet, 8)
	h.check("the search still answers through a negated rule", onlyChildren.len == 2)
	h.check("a child the chain did conclude is the same child", onlyChildren[0].binds["x"] == "tim")

	// The age a birthdate gives is computed once, by the constraint, and the child group with
	// it: the adult group is the negated rule, so it is not here - a fact the report says.
	ages = texts(net.derivedOf("has-age"))
	h.check("an age is worked out for everyone with a birthdate", ages.len == 15)
	h.check("a computed age is a fact the chain states", holds(ages, "has-age(walter, 78)"))
	h.check("the child group is derived", net.derivedOf("belongs-to-age-group").len == 5)
	h.check("and the adult group waits for backward chaining",
		backwardTexts("belongs-to-age-group").len == 15)

	// ── What a fact arriving later costs ───────────────────────────────────

	// A closed session of 53 facts, then the one fact that fills a gap: only the conditions it
	// meets are joined, against the whole closure a re-run would cost.
	missing = spo("walter", "is-parent-of", "henry")
	partial = []
	for fact in family
		if fact.text != missing.text then partial.push(fact)
	end for
	small = reteModule.Rete.make(t, ruleSet)
	small.add(partial)
	derivedBefore = small.derived.len
	joinsBefore = small.stats.joins
	small.add(missing)
	spent = small.stats.joins - joinsBefore
	h.check("a fact arriving later completes the closure",
		small.derived.len == net.derived.len and small.derived.len > derivedBefore)
	// Measured rather than assumed: the whole closure joins 3361 times, and the fact that
	// completes it joins 226 - a tenth of the work for the fifty-fifth fact.
	h.check("and it is joined only with what it can meet", spent > 0 and spent * 10 < net.stats.joins)
end function
