// Cases for the filter over a real network: doc-dbn's own content model, written out as facts,
// held against doc-dbn's own answers slice by slice.
//
// The model is doc-dbn/src/DocDbn.Core/Sequence/ContentModel.cs, trained on
// samples/bayesian_networking/bayesian_network.md with the settings appsettings.yaml ships: six
// latent states, seed 1, 40 EM iterations, four restarts, smoothing 0.1, topicWeight 1. Its
// transition cells live under one predicate per destination state, so the schema declares them
// in one family line and this module checks that the line does what a line per state would:
// type the cell, make it one per pair, and refuse a second one by name.
//
// data/dbn/facts.kb and data/dbn/reference.kb are the model and doc-dbn's answers as facts, and
// data/dbn/alt/ is a second network - four states over five sentences - written by the same tool
// and read by the same rules and the same schema, which is what says the bridge walks a network
// rather than printing one. The bench in DONE.md prices a step; this is the claim itself, on
// numbers nobody here worked out.

run = function(t, factsLoader, rulesLoader, schemaLoader, parser, h)
	"Checks the model's schema, its filter against doc-dbn's, and the family line the cells need."

	spo = function(s, p, o)
		return t.SpoTriple.make(s, p, o)
	end function

	v = function(name)
		return t.var(name)
	end function

	// ── The schema the cells are held to ────────────────────────────────────

	types = schemaLoader.build("../data/dbn/schema.kb")
	h.check("the model's schema loads", not (types isa error))
	if types isa error then return

	// One line for the whole CPT rather than one per destination state: six here, and any number
	// a model of its own training arrives with.
	h.check("the cells are declared by one family line",
		types.hasIndex("has-log-transition-to-*") and types.indexes.len == 7)
	h.check("and the family line says one cell per pair",
		types["has-log-transition-to-*"][1] == "unique(number)")

	// A line per state would leave a hole when a state is added; this is the hole. The star ends
	// the line's name rather than naming anything, so the prefix before it is what has to be a
	// name, and a star anywhere else is not a family.
	named = parser.parseSchema(["has-log-transition-to-*(number, unique(number))"])
	h.check("a family line's star is not part of the name", schemaLoader.misnamed(t, named) == null)
	inside = parser.parseSchema(["has-*-to-1(number, unique(number))"])
	h.check("a star inside the prefix is refused", schemaLoader.misnamed(t, inside) isa error)
	leading = parser.parseSchema(["*(number, number)"])
	h.check("a family names a prefix before its star", schemaLoader.misnamed(t, leading) isa error)
	trailing = parser.parseSchema(["has-*-to-1*(number, number)"])
	h.check("and there is one star, at the end", schemaLoader.misnamed(t, trailing) isa error)

	// The cell a state names is typed by the family, which is what a fold reading it by name
	// relies on: without a declaration it is taken as written, so a word where a log belongs
	// would be stored and the sum would end in a type error rather than a refusal.
	h.check("a cell under the family is held to the family's type",
		parser.schemaMisfit(types, spo(0, "has-log-transition-to-2", "half")) ==
			"the object should be a number")
	h.check("and a cell that is a number fits",
		parser.schemaMisfit(types, spo(0, "has-log-transition-to-2", -0.6059982397824828)) == null)
	h.check("the family covers names under its prefix, not the prefix itself",
		parser.schemaMisfit(named, spo(0, "has-log-transition-to", "x")) == null)

	// A line of its own is the narrower declaration, so it is the one a predicate is held to.
	mixed = parser.parseSchema([
		"has-log-transition-to-*(number, number)",
		"has-log-transition-to-1(number, text)",
	])
	h.check("a line of its own keeps its own type",
		parser.schemaMisfit(mixed, spo(0, "has-log-transition-to-1", "x")) == null)
	h.check("while its siblings take the family's",
		parser.schemaMisfit(mixed, spo(0, "has-log-transition-to-2", "x")) ==
			"the object should be a number")

	// ── What the family costs, and what it saves ────────────────────────────
	// A fold adds a term per proof, so a predicate nobody declares takes a second value without
	// complaint: the corrected cell stands beside the one it corrects and the alpha is wrong with
	// nothing reported. The family line is what makes the second one a contradiction.

	first = spo(2, "has-log-transition-to-3", -5.567724561419789)
	second = spo(2, "has-log-transition-to-3", -4)
	h.check("two cells for one pair contradict under the family line",
		t.contradicts(first, second, types))
	h.check("and not without a schema, where nothing says how many a pair takes",
		not t.contradicts(first, second, null))
	h.check("the loader refuses the second cell for that pair",
		parser.uniqueClash(types, [first], second) != null)
	h.check("while another predecessor's cell is another pair",
		parser.uniqueClash(types, [first], spo(3, "has-log-transition-to-3", -5.567724561419789)) == null)

	// ── The filter, against doc-dbn's own ───────────────────────────────────

	// Where this module is, so a reference file's path resolves from the module rather than the cwd.
	here = info(@run).sourceLoc
	steps = rulesLoader.build(t, "../data/dbn/rules.kb")
	h.check("the model's rules load", not (steps isa error))
	if steps isa error then return

	// One pass over one model: the facts the writer produced, doc-dbn's answers for the same rows,
	// and the two counts the chain was written at. A second network is another call rather than a
	// second body, which is what a bridge that walks the network buys - these rules and this
	// schema file read a four-state model as readily as the six-state one.
	parity = function(h, one)
		"Steps one model's slices, holding each against doc-dbn's answers, and returns the worst."
		model = factsLoader.build(one["t"], one["folder"] + "/facts.kb", types)
		h.check(one["label"] + "the model's facts load under its schema", not (model isa error))
		if model isa error then return null
		answers = parser.loadFacts(one["t"], here, one["folder"] + "/reference.kb")
		h.check(one["label"] + "doc-dbn's answers load", not (answers isa error))
		if answers isa error then return null

		wanted = {}
		for fact in answers
			if not wanted.hasIndex(fact.subject) then wanted[fact.subject] = {}
			if fact.predicate == "has-reference-log-alpha" then
				wanted[fact.subject]["alpha"] = fact.object
			else if fact.predicate == "has-reference-posterior" then
				wanted[fact.subject]["posterior"] = fact.object
			end if
		end for

		states = one["states"]
		slices = one["slices"]
		h.check(one["label"] + "the reference answers every state of every slice",
			wanted.len == states * slices and answers.len == 2 * states * slices)

		// The CPT and the names are the same for every slice, so they are held apart from the rows.
		// A row's evidence is only held for the slice it is about: once that slice is derived, its
		// alpha is a fact, and a filter that kept the evidence could derive the same alpha a second
		// time - a fold adds a term per proof, so the second one would double the cell.
		chain = []
		rows = {}
		started = []
		sliceOf = {}
		for fact in model
			if fact.predicate == "at-slice" then sliceOf[fact.subject] = fact.object
		end for
		for fact in model
			if fact.predicate == "at-slice" then
				if not rows.hasIndex(fact.object) then rows[fact.object] = []
				rows[fact.object].push(fact)
			else if fact.predicate == "is-state" or fact.predicate == "has-log-likelihood" then
				rows[sliceOf[fact.subject]].push(fact)
			else if fact.predicate == "has-log-alpha" then
				started.push(fact)
			else
				chain.push(fact)
			end if
		end for

		sliceWorst = function(answerList, slot, reference)
			"The worst a slice's answers sit from doc-dbn's, as an absolute difference."
			worst = 0
			for answer in answerList
				d = abs(answer.binds[slot] - wanted[answer.binds["row"]][reference])
				if d > worst then worst = d
			end for
			return worst
		end function

		kept = chain + started
		for fact in rows[0]
			if fact.predicate != "has-log-likelihood" then kept.push(fact)
		end for

		asked = [spo(v("row"), "at-slice", 0), spo(v("row"), "is-state", v("state")),
			spo(v("row"), "has-posterior", v("probability"))]
		answered = t.proveConditions(asked, kept, steps, 4, {})
		h.check(one["label"] + "slice 0 answers a posterior for every state", answered.len == states)
		h.check(one["label"] + "slice 0's posteriors are doc-dbn's",
			sliceWorst(answered, "probability", "posterior") <= 1e-9)

		worstAlpha = 0
		worstPosterior = 0
		for slice in range(1, slices - 1)
			// This slice's evidence, on top of what the slices before it concluded.
			held = kept + rows[slice]
			asked = [spo(v("row"), "at-slice", slice), spo(v("row"), "is-state", v("state")),
				spo(v("row"), "has-log-alpha", v("log"))]
			answered = t.proveConditions(asked, held, steps, 4, {})
			h.check(one["label"] + "slice " + str(slice) + " answers a log alpha for every state",
				answered.len == states)
			if answered.len != states then continue
			worst = sliceWorst(answered, "log", "alpha")
			h.check(one["label"] + "slice " + str(slice) + " reaches doc-dbn's log alphas", worst <= 1e-9)
			if worst > worstAlpha then worstAlpha = worst
			// What the slice concludes becomes the fact the next one reads.
			for answer in answered
				kept.push(spo(answer.binds["row"], "at-slice", slice))
				kept.push(spo(answer.binds["row"], "is-state", answer.binds["state"]))
				kept.push(spo(answer.binds["row"], "has-log-alpha", answer.binds["log"]))
			end for
			asked = [spo(v("row"), "at-slice", slice), spo(v("row"), "is-state", v("state")),
				spo(v("row"), "has-posterior", v("probability"))]
			answered = t.proveConditions(asked, kept, steps, 4, {})
			h.check(one["label"] + "slice " + str(slice) + " answers a posterior for every state",
				answered.len == states)
			if answered.len != states then continue
			worst = sliceWorst(answered, "probability", "posterior")
			h.check(one["label"] + "slice " + str(slice) + " reaches doc-dbn's posteriors", worst <= 1e-9)
			if worst > worstPosterior then worstPosterior = worst
		end for

		h.check(one["label"] + "every log alpha is within 1e-9 of doc-dbn's", worstAlpha <= 1e-9)
		h.check(one["label"] + "every posterior is within 1e-9 of doc-dbn's", worstPosterior <= 1e-9)
		return {"alpha": worstAlpha, "posterior": worstPosterior}
	end function

	shipped = parity(h, {"label": "", "folder": "../data/dbn", "states": 6, "slices": 8, "t": t})
	// The second network: four states over five sentences, written by the same tool with no change
	// to it, and filtered by the same rules and the same schema file.
	alternate = parity(h, {"label": "the four-state model's ", "folder": "../data/dbn/alt",
		"states": 4, "slices": 5, "t": t})
	h.check("the second model reaches doc-dbn's answers too", alternate != null and
		alternate["alpha"] <= 1e-9 and alternate["posterior"] <= 1e-9)
end function
