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
// rather than printing one. data/dbn/zero/ holds doc-dbn's answers with one sentence carrying no
// evidence, which is what the counterfactuals below are held against: the knowledge base zeroes
// that sentence's rows itself and derives the rest of the chain. The bench in DONE.md prices a
// step; this is the claim itself, on numbers nobody here worked out. data/dbn/paper/ is a paper's
// own chain - four states over the first five sentences of arXiv 2110.04480v1, written by the same
// tool from its HTML - and it is here so one check can ask a bullet of doc-dbn's summary what it
// stood on. data/dbn/whole/ is the same document over all 282 sentences, which is the walk its
// twelve drawn bullets sit on.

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
		types.hasIndex("has-log-transition-to-*") and types.indexes.len == 8)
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
	// schema file read a four-state model as readily as the six-state one. What it returns is the
	// model as it stepped it, so a counterfactual can start from the slices already derived.
	parity = function(h, one)
		"Steps one model's slices, holding each against doc-dbn's answers, and returns what it did."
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
		last = slices - 1
		h.check(one["label"] + "the reference answers every state of every slice",
			wanted.len == states * slices and answers.len == 2 * states * slices)

		// The CPT and the names are the same for every slice, so they are held apart from the rows.
		// A row's evidence is only held for the slice it is about: once that slice is derived, its
		// alpha is a fact, and a filter that kept the evidence could derive the same alpha a second
		// time - a fold adds a term per proof, so the second one would double the cell.
		chain = []
		rows = {}
		start = []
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
				start.push(fact)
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

		kept = chain + start
		// Slice 0's alphas are facts rather than a derivation, so they are held here: the writer
		// writes them from the prior times that slice's evidence, and doc-dbn's answers carry the
		// same four numbers.
		worstStart = 0
		for fact in start
			d = abs(fact.object - wanted[fact.subject]["alpha"])
			if d > worstStart then worstStart = d
		end for
		h.check(one["label"] + "slice 0's alphas are doc-dbn's", worstStart <= 1e-9)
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
		derived = {}
		// The proofs of what each slice answered, as they are made: a slice's query proves every row,
		// so the trees collected here name every sentence of the document and every cell of the CPT,
		// and collecting them costs the tree walk rather than a second proof search.
		trace = []
		for slice in range(1, last)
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
			for answer in answered
				for proof in answer.proofs
					trace = trace + t.proofLines(proof)
				end for
			end for
			// What the slice concludes becomes the fact the next one reads.
			derived[slice] = []
			for answer in answered
				derived[slice].push(spo(answer.binds["row"], "at-slice", slice))
				derived[slice].push(spo(answer.binds["row"], "is-state", answer.binds["state"]))
				derived[slice].push(spo(answer.binds["row"], "has-log-alpha", answer.binds["log"]))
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
		return {"alpha": worstAlpha, "posterior": worstPosterior, "rows": rows, "start": start,
			"chain": chain, "derived": derived, "wanted": wanted, "trace": trace}
	end function

	// ── What one sentence's evidence is worth ───────────────────────────────
	// A sentence that says nothing has an emission row of 0 for every state, which is a walk that
	// mutates nothing: the slices before it stand as the filter already answered them, and the
	// rest is derived again. doc-dbn answers the same question through the same model with that
	// row zeroed, in zero/<t>.kb - a matrix the document never had, which is why the harness can
	// be asked and the knowledge base cannot be handed it.

	pair = function(number)
		"A number for a check's name: four places, and a small one said to be small."
		if number > 0 and number < 0.0001 then return "<1e-4"
		return str(round(number * 10000) / 10000)
	end function

	silent = function(facts, quiet)
		"One slice's rows, with its evidence set to nothing when it is the silent one."
		out = []
		for fact in facts
			if quiet and fact.predicate == "has-log-likelihood" then
				out.push(spo(fact.subject, "has-log-likelihood", 0))
			else
				out.push(fact)
			end if
		end for
		return out
	end function

	// One sentence at a time, every later slice held against doc-dbn's answer for the same walk.
	// The sentence before the first is left out on purpose: slice 0's alphas are facts, with its
	// own evidence already inside them, so the facts hold no starting point without it.
	counterfactual = function(h, one, base)
		"Re-derives the chain with one sentence silent, holding every later slice against doc-dbn."
		states = one["states"]
		last = one["slices"] - 1
		moved = {}
		worst = 0
		for zeroed in range(1, last)
			reference = parser.loadFacts(one["t"], here, one["folder"] + "/zero/" + zeroed + ".kb")
			h.check(one["label"] + "doc-dbn's answers for sentence " + zeroed + " silent load",
				not (reference isa error))
			if reference isa error then continue
			answerOf = {}
			for fact in reference
				if not answerOf.hasIndex(fact.subject) then answerOf[fact.subject] = {}
				if fact.predicate == "has-reference-log-alpha" then
					answerOf[fact.subject]["alpha"] = fact.object
				else if fact.predicate == "has-reference-posterior" then
					answerOf[fact.subject]["posterior"] = fact.object
				end if
			end for

			// What the silent sentence cannot have changed: the chain's own facts and the alphas of
			// the slices before it. A while loop rather than range(1, zeroed - 1), which counts down
			// when the two ends meet and would ask for a slice nothing derived.
			prior = base["chain"] + base["start"]
			for fact in base["rows"][0]
				if fact.predicate != "has-log-likelihood" then prior.push(fact)
			end for
			slice = 1
			while slice < zeroed
				prior = prior + base["derived"][slice]
				slice = slice + 1
			end while

			for slice in range(zeroed, last)
				held = prior + silent(base["rows"][slice], slice == zeroed)
				asked = [spo(v("row"), "at-slice", slice), spo(v("row"), "is-state", v("state")),
					spo(v("row"), "has-log-alpha", v("log"))]
				answered = t.proveConditions(asked, held, steps, 4, {})
				h.check(one["label"] + "sentence " + zeroed + " silent: slice " + slice +
					" answers a log alpha for every state", answered.len == states)
				if answered.len != states then break
				hopeless = 0
				for answer in answered
					d = abs(answer.binds["log"] - answerOf[answer.binds["row"]]["alpha"])
					if d > hopeless then hopeless = d
					prior.push(spo(answer.binds["row"], "at-slice", slice))
					prior.push(spo(answer.binds["row"], "is-state", answer.binds["state"]))
					prior.push(spo(answer.binds["row"], "has-log-alpha", answer.binds["log"]))
				end for
				h.check(one["label"] + "sentence " + zeroed + " silent: slice " + slice +
					" reaches doc-dbn's log alphas", hopeless <= 1e-9)
				if hopeless > worst then worst = hopeless
				if slice == last then
					// How far this silent sentence moves the last slice, in the log alphas rather than
					// the posteriors: a trained model's posteriors saturate at 1 and 0, so a moved
					// belief would read as no movement at all. Each vector is taken from its own best
					// state first, which is the same belief without a mass the slice scale carries.
					derivedTop = null
					wantedTop = null
					for answer in answered
						here_log = answer.binds["log"]
						here_wanted = base["wanted"][answer.binds["row"]]["alpha"]
						if derivedTop == null or here_log > derivedTop then derivedTop = here_log
						if wantedTop == null or here_wanted > wantedTop then wantedTop = here_wanted
					end for
					shift = 0
					for answer in answered
						shift = shift + abs((answer.binds["log"] - derivedTop) -
							(base["wanted"][answer.binds["row"]]["alpha"] - wantedTop))
					end for
					moved[zeroed] = shift
					// The posterior the last slice ends on, which is what a reader is shown.
					asked = [spo(v("row"), "at-slice", last), spo(v("row"), "is-state", v("state")),
						spo(v("row"), "has-posterior", v("probability"))]
					answered = t.proveConditions(asked, prior, steps, 4, {})
					h.check(one["label"] + "sentence " + zeroed + " silent: the last slice answers a" +
						" posterior for every state", answered.len == states)
					if answered.len != states then break
					slide = 0
					for answer in answered
						slide = slide + abs(answer.binds["probability"] -
							answerOf[answer.binds["row"]]["posterior"])
					end for
					h.check(one["label"] + "sentence " + zeroed + " silent: the last slice reaches" +
						" doc-dbn's posteriors", slide <= 1e-9)
				end if
			end for
		end for

		h.check(one["label"] + "every silent sentence reaches doc-dbn's answers (worst " +
			str(worst) + ")", worst <= 1e-9)

		// Ranked by how far the last slice's posterior moves, which is the question a reader of a
		// document has, and the check's own name carries what it came to.
		rank = []
		for key in moved.indexes
			at = 0
			while at < rank.len and moved[rank[at]] >= moved[key]
				at = at + 1
			end while
			rank.insert(at, key)
		end for
		if rank.len >= 3 then
			text = "the last slice leans on sentences " + (rank[0] + 1) + ", " + (rank[1] + 1) +
				" and " + (rank[2] + 1) + " (moves " + pair(moved[rank[0]]) + ", " +
				pair(moved[rank[1]]) + " and " + pair(moved[rank[2]]) + ")"
			h.check(one["label"] + text, moved[rank[0]] >= moved[rank[1]] and
				moved[rank[1]] >= moved[rank[2]] and moved[rank[2]] > 0)
		end if
		return moved
	end function


	// ── What the last slice's posterior stood on ─────────────────────────────
	// The attribution the item is for: doc-dbn returns the number and nothing behind it, and a
	// posterior's proof tree here names the row, the words that row read, the cell every
	// predecessor moved through and the alphas those cells moved from. It is one slice deep on
	// purpose. A slice is what this filter derives at a time, so the slice before the last is a
	// fact by the time the last is asked, and the tree says so rather than claiming a walk it did
	// not take: all eight slices in one query was tried and does not finish, because a slice's
	// alpha is proved once per predecessor and the branches multiply.
	attribution = function(h, one, base)
		"Proves one posterior of the last slice and says what its tree names."
		last = one["slices"] - 1
		state = 3
		held = base["chain"] + base["start"]
		for fact in base["rows"][0]
			if fact.predicate != "has-log-likelihood" then held.push(fact)
		end for
		slice = 1
		while slice < last
			held = held + base["derived"][slice]
			slice = slice + 1
		end while
		held = held + base["rows"][last]

		found = t.proveGoals(spo("row-" + last + "-state-" + state, "has-posterior",
			v("probability")), held, steps, 4)
		if found isa map then found = found.list
		h.check(one["label"] + "the last slice's posterior has one proof tree", found.len == 1)
		if found.len != 1 then return
		lines = t.proofLines(found[0])

		names = function(wanted)
			"Says whether any line of the tree names this text."
			for line in lines
				if line.indexOf(wanted) != null then return true
			end for
			return false
		end function

		// The words every row of the slice read: a posterior needs the whole slice's mass, so all
		// six rows' evidence is in the tree, not only the row the question named.
		read = 0
		for fact in base["rows"][last]
			if fact.predicate == "has-log-likelihood" and names(fact.text) then read = read + 1
		end for
		h.check(one["label"] + "its tree names the " + read + " sentences the slice read",
			read == one["states"])

		// The CPT row the asked state names - a cell for every predecessor - and the alphas those
		// cells moved from.
		cells = 0
		named = 0
		for fact in base["chain"]
			if fact.predicate == "has-log-transition-to-" + state then
				cells = cells + 1
				if names(fact.text) then named = named + 1
			end if
		end for
		h.check(one["label"] + "its tree names all " + named + " of the " + cells +
			" cells that state names", cells == one["states"] and named == cells)

		anchored = 0
		for fact in base["derived"][last - 1]
			if fact.predicate == "has-log-alpha" and names(fact.text) then anchored = anchored + 1
		end for
		h.check(one["label"] + "and the " + anchored + " alphas it moved from",
			anchored == one["states"])
		h.check(one["label"] + "the name the cells are read by is named too",
			names("has-transition-name(" + state + ", has-log-transition-to-" + state + ")"))

		// Where the walk stops is part of the claim, so it is checked: the slice before this one is
		// a fact here, which is why its own evidence is not in this tree.
		h.check(one["label"] + "the walk stops at the slice before it, which is a fact",
			not names("has-log-likelihood(row-" + (last - 1) + "-state-"))

		h.check(one["label"] + "its tree is a walk and not one line (" + lines.len + " lines)",
			lines.len > 10 * one["states"])

		// The walk continues past the facts the first tree stopped at by asking each slice the same
		// way: the trees parity kept while it stepped the chain, stitched, read back to sentence 2.
		trace = base["trace"]

		seen = function(wanted)
			"Says whether the stitched trace names this text anywhere."
			for line in trace
				if line.indexOf(wanted) != null then return true
			end for
			return false
		end function

		// Every sentence the slices stepped read, each naming its own six. Slice 1's six are facts by
		// the time the trace starts, the same boundary the counterfactuals stop at, and slice 7's six
		// are in the tree above.
		read = 0
		at = 0
		while at < last
			for fact in base["rows"][at]
				if fact.predicate == "has-log-likelihood" and seen(fact.text) then read = read + 1
			end for
			at = at + 1
		end while
		h.check(one["label"] + "the trace names the " + read + " sentences of slices 2 to " + last,
			read == one["states"] * (last - 1))

		cells = 0
		for fact in base["chain"]
			if fact.predicate.indexOf("has-log-transition-to-") == 0 and seen(fact.text) then
				cells = cells + 1
			end if
		end for
		h.check(one["label"] + "and " + cells + " of the CPT's cells",
			cells == one["states"] * one["states"])
		h.check(one["label"] + "stitched over " + trace.len + " lines", trace.len > lines.len)
	end function

	shipped = parity(h, {"label": "", "folder": "../data/dbn", "states": 6, "slices": 8, "t": t})
	// The second network: four states over five sentences, written by the same tool with no change
	// to it, and filtered by the same rules and the same schema file.
	alternate = parity(h, {"label": "the four-state model's ", "folder": "../data/dbn/alt",
		"states": 4, "slices": 5, "t": t})
	h.check("the second model reaches doc-dbn's answers too", alternate != null and
		alternate["alpha"] <= 1e-9 and alternate["posterior"] <= 1e-9)

	counterfactual(h, {"label": "", "folder": "../data/dbn", "states": 6, "slices": 8, "t": t},
		shipped)
	counterfactual(h, {"label": "the four-state model's ", "folder": "../data/dbn/alt", "states": 4,
		"slices": 5, "t": t}, alternate)

	attribution(h, {"label": "", "folder": "../data/dbn", "states": 6, "slices": 8, "t": t},
		shipped)
	// The four-state model gets the same question, because a proof tree is no more a property of
	// this chain than the counterfactuals are: it is a walk over a network, whichever one.
	attribution(h, {"label": "the four-state model's ", "folder": "../data/dbn/alt", "states": 4,
		"slices": 5, "t": t}, alternate)

	// ── One of a paper's summary bullets ───────────────────────────────────
	// doc-dbn's REPL writes a summary as bullet points and nothing behind them, so a bullet is
	// what these facts get asked about instead. 2110.04480v1's "We introduce Bayesian Active
	// Summarization (BAS), as a method of combining active learning methods with state-of-the-art
	// summarization models" is one of them - the fifth sentence the reader finds in the paper -
	// and the tree under its posterior names the row, the words that row read and the cells it
	// moved through. The chain is doc-dbn's own, written by tools/dbnref from the paper's text
	// rather than from a sample written for the purpose.
	paper = {"label": "the paper's BAS bullet: ", "folder": "../data/dbn/paper", "states": 4,
		"slices": 5, "t": t}
	bullets = parity(h, paper)

	// Which sentence the slice is, read back out of the facts rather than assumed: the writer was
	// asked for the words with --words, so a document whose sentences move fails here.
	said = "nothing"
	for fact in bullets["chain"]
		if fact.predicate == "has-sentence" and fact.subject == 4 then said = fact.object
	end for
	h.check(paper["label"] + "slice 4 is the BAS bullet the summary prints: " + said,
		said.indexOf("introduce bayesian active summarization bas") != null and
			said.indexOf("combining active learning methods") != null)

	attribution(h, paper, bullets)

	// ── The boxes a drawing drew ─────────────────────────────────────────────
	// A picture cannot be read by a check: belief.svg is what it is, and --svg --check only
	// compares it with what the same code would draw again, which is drift rather than
	// agreement. drawn.kb is the boxes that picture drew, as facts, so a box can be asked what
	// data/dbn/rules.kb answers for its sentence: whether the state it settles on carries the
	// most mass there, and whether the posterior it prints is that mass to the four places it
	// prints. data/dbn/legend is the case - six of that document's nine sentences, drawn over
	// the whole chain, with a facts.kb of the same chain - so a box's own sentence and this
	// derivation are two readings of one walk.
	legend = {"label": "the legend case's ", "folder": "../data/dbn/legend", "states": 4,
		"slices": 9, "t": t}
	stepped = parity(h, legend)
	h.check("the legend case reaches doc-dbn's answers too", stepped != null and
		stepped["alpha"] <= 1e-9 and stepped["posterior"] <= 1e-9)

	drawing = function(h, one, base)
		"Reads a drawing's boxes and holds each to the posterior the rules derive for it."
		slices = one["slices"]
		facts = parser.loadFacts(one["t"], here, one["folder"] + "/drawn.kb")
		h.check(one["label"] + "the drawing's boxes load", not (facts isa error))
		if facts isa error then return

		box = {}
		order = []
		for fact in facts
			if not box.hasIndex(fact.subject) then
				box[fact.subject] = {}
				order.push(fact.subject)
			end if
			box[fact.subject][fact.predicate] = fact.object
		end for

		// A box says four things, and one that leaves one out is a box nothing can be held to
		// rather than a box with a default in it.
		complete = facts.len == 4 * order.len
		for key in order
			one_box = box[key]
			if not one_box.hasIndex("has-drawn-box") or
				not one_box.hasIndex("has-drawn-sentence") or
				not one_box.hasIndex("has-drawn-state") or
				not one_box.hasIndex("has-drawn-posterior") then complete = false
		end for
		h.check(one["label"] + "every box says its number, sentence, state and posterior", complete)

		// The box's number is its place in the drawing and its sentence is the chain's own
		// index, so a box that names another sentence fails here rather than passing on a
		// posterior that happens to agree with it.
		numbered = true
		inside = true
		for at in range(0, order.len - 1)
			if box[order[at]]["has-drawn-box"] != at + 1 then numbered = false
			if box[order[at]]["has-drawn-sentence"] < 0 or
				box[order[at]]["has-drawn-sentence"] >= slices then inside = false
		end for
		h.check(one["label"] + "the boxes are numbered in the order they are drawn", numbered)
		h.check(one["label"] + "and each names a sentence the chain has", inside)

		// The drawing draws the summary's bullets, in the summary's order: a box a bullet, and
		// the same bullet at the same place. bullets.kb is a summary's record rather than a
		// knowledge base - its facts carry one field, which the reader refuses - so its lines are
		// read the way --bullets reads them, a bullet being the number inside its call.
		summary = parser.readLines(parser.resolvePath(one["folder"] + "/bullets.kb", here))
		h.check(one["label"] + "the summary records its bullets", not (summary isa error))
		if summary isa error then return
		bullets = []
		for line in summary
			if line.indexOf("has-summary-bullet(") == 0 then
				bullets.push(val(line.split("(")[1].split(")")[0]))
			end if
		end for
		h.check(one["label"] + "the drawing has a box a bullet", order.len == bullets.len)
		same = order.len == bullets.len
		for at in range(0, order.len - 1)
			if same and box[order[at]]["has-drawn-sentence"] != bullets[at] then same = false
		end for
		h.check(one["label"] + "and the boxes are the bullets in the summary's order", same)

		// parity steps the chain up to the last slice's evidence, which is where its own work
		// stops; a box can be the last slice, so the chain is stepped once more here, and the
		// last slice's alphas are facts like the ones before it.
		held = base["chain"] + base["start"]
		for fact in base["rows"][0]
			if fact.predicate != "has-log-likelihood" then held.push(fact)
		end for
		slice = 1
		while slice < slices
			if slice < slices - 1 then
				held = held + base["derived"][slice]
			else
				asked = [spo(v("row"), "at-slice", slice), spo(v("row"), "is-state", v("state")),
					spo(v("row"), "has-log-alpha", v("log"))]
				answered = t.proveConditions(asked, held + base["rows"][slice], steps, 4, {})
				h.check(one["label"] + "the last slice answers a log alpha for every state",
					answered.len == one["states"])
				if answered.len != one["states"] then return
				for answer in answered
					held.push(spo(answer.binds["row"], "at-slice", slice))
					held.push(spo(answer.binds["row"], "is-state", answer.binds["state"]))
					held.push(spo(answer.binds["row"], "has-log-alpha", answer.binds["log"]))
				end for
			end if
			slice = slice + 1
		end while

		// What each box's sentence answers, keyed by the sentence rather than by the box, so a
		// second drawing of the same chain - data/dbn/words is this one with words on it - can be
		// held to numbers instead of to a picture.
		showed = {}
		wrong = 0
		worst = 0
		for at in range(0, order.len - 1)
			key = order[at]
			sentence = box[key]["has-drawn-sentence"]
			asked = [spo(v("row"), "at-slice", sentence), spo(v("row"), "is-state", v("state")),
				spo(v("row"), "has-posterior", v("probability"))]
			answered = t.proveConditions(asked, held, steps, 4, {})
			h.check(one["label"] + "box " + (at + 1) + "'s slice answers a posterior for" +
				" every state", answered.len == one["states"])
			if answered.len != one["states"] then continue
			most = null
			bestRow = ""
			for answer in answered
				if most == null or answer.binds["probability"] > most then
					most = answer.binds["probability"]
					bestRow = answer.binds["row"]
				end if
			end for
			if bestRow != "row-" + sentence + "-state-" + box[key]["has-drawn-state"] then
				wrong = wrong + 1
			end if
			// The box prints its posterior at four places, so that is what it is held to: the
			// chain's own number, rounded the way the drawing rounds it.
			d = abs(round(most * 10000) / 10000 - box[key]["has-drawn-posterior"])
			if d > worst then worst = d
			showed[sentence] = {"state": box[key]["has-drawn-state"], "p": most}
		end for
		h.check(one["label"] + "every box settles on the state with the most mass", wrong == 0)
		h.check(one["label"] + "and prints the chain's own posterior (worst " +
			str(worst) + ")", worst <= 1e-9)
		return showed
	end function

	if stepped != null then legendShowed = drawing(h, legend, stepped)

	// ── The chain the paper's twelve boxes sit on ───────────────────────────
	// drawn.kb says what the drawing drew, so a box held to it is a drawing agreeing with its own
	// ledger. The paper's twelve boxes fall on sentences 3 to 275 of a 282-sentence paper, and a
	// filter reaches 275 only by carrying every slice before it, so data/dbn/whole is that walk
	// written out - the same document, four states, every sentence - and it is what the boxes are
	// held to: doc-dbn's answers at each of its 282 slices, then the state and the posterior each
	// box prints. A slice is given its own rows and the slice before, since that is all the rules
	// read: held whole, the same walk takes minutes in the search rather than the seconds this
	// does.
	whole = function(h, one)
		"Walks a whole document's chain against doc-dbn, and holds a drawing's boxes to it."
		states = one["states"]
		model = factsLoader.build(one["t"], one["folder"] + "/facts.kb", types)
		h.check(one["label"] + "facts load under the schema", not (model isa error))
		if model isa error then return null
		reference = parser.loadFacts(one["t"], here, one["folder"] + "/reference.kb")
		h.check(one["label"] + "doc-dbn's answers load", not (reference isa error))
		if reference isa error then return null

		wanted = {}
		for fact in reference
			if not wanted.hasIndex(fact.subject) then wanted[fact.subject] = {}
			if fact.predicate == "has-reference-log-alpha" then
				wanted[fact.subject]["alpha"] = fact.object
			else if fact.predicate == "has-reference-posterior" then
				wanted[fact.subject]["posterior"] = fact.object
			end if
		end for

		// The CPT, a row a slice and the alphas it starts from, read the way parity reads them.
		chain = []
		rows = {}
		start = []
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
				start.push(fact)
			else
				chain.push(fact)
			end if
		end for

		// How long the chain is, read off its own facts rather than off a count beside them.
		slices = 0
		for key in rows.indexes
			if key >= slices then slices = key + 1
		end for
		h.check(one["label"] + "the chain is " + slices + " slices, and doc-dbn answers every" +
			" state of every one", rows.len == slices and wanted.len == states * slices and
			reference.len == 2 * states * slices)
		if rows.len != slices then return null

		// Slice 0 is a fact: the prior times its own evidence. Every later one is derived, from
		// its own rows and the slice before.
		derived = {}
		derived[0] = start
		for fact in rows[0]
			if fact.predicate != "has-log-likelihood" then derived[0].push(fact)
		end for
		worstAlpha = 0
		worstPosterior = 0
		reached = 0
		for slice in range(1, slices - 1)
			asked = [spo(v("row"), "at-slice", slice), spo(v("row"), "is-state", v("state")),
				spo(v("row"), "has-log-alpha", v("log"))]
			answered = t.proveConditions(asked, chain + rows[slice] + derived[slice - 1],
				steps, 4, {})
			derived[slice] = []
			for answer in answered
				d = abs(answer.binds["log"] - wanted[answer.binds["row"]]["alpha"])
				if d > worstAlpha then worstAlpha = d
				derived[slice].push(spo(answer.binds["row"], "at-slice", slice))
				derived[slice].push(spo(answer.binds["row"], "is-state", answer.binds["state"]))
				derived[slice].push(spo(answer.binds["row"], "has-log-alpha", answer.binds["log"]))
			end for
			asked = [spo(v("row"), "at-slice", slice), spo(v("row"), "is-state", v("state")),
				spo(v("row"), "has-posterior", v("probability"))]
			answered = t.proveConditions(asked, chain + derived[slice], steps, 4, {})
			for answer in answered
				d = abs(answer.binds["probability"] - wanted[answer.binds["row"]]["posterior"])
				if d > worstPosterior then worstPosterior = d
			end for
			if derived[slice].len == 3 * states and answered.len == states then
				reached = reached + 1
			end if
		end for
		h.check(one["label"] + "every slice answers a log alpha and a posterior for every state" +
			" (" + reached + " of " + (slices - 1) + ")", reached == slices - 1)
		h.check(one["label"] + "and reaches doc-dbn's answers (worst alpha " + str(worstAlpha) +
			", worst posterior " + str(worstPosterior) + ")",
			worstAlpha <= 1e-9 and worstPosterior <= 1e-9)

		// The boxes the drawing drew, held to that walk: a box's sentence is one the chain
		// carried, the state it settles on is the one with the most mass there, and the number it
		// prints is that mass to the four places it prints it.
		boxes = parser.loadFacts(one["t"], here, one["boxes"])
		h.check(one["label"] + "the drawing's boxes load", not (boxes isa error))
		if boxes isa error then return null
		ledger = {}
		order = []
		for fact in boxes
			if not ledger.hasIndex(fact.subject) then
				ledger[fact.subject] = {}
				order.push(fact.subject)
			end if
			ledger[fact.subject][fact.predicate] = fact.object
		end for

		inside = 0
		wrong = 0
		worst = 0
		showed = {}
		for key in order
			sentence = ledger[key]["has-drawn-sentence"]
			state = ledger[key]["has-drawn-state"]
			if sentence < 0 or sentence >= slices then continue
			inside = inside + 1
			asked = [spo(v("row"), "at-slice", sentence), spo(v("row"), "is-state", v("state")),
				spo(v("row"), "has-posterior", v("probability"))]
			answered = t.proveConditions(asked, chain + derived[sentence], steps, 4, {})
			if answered.len != states then
				wrong = wrong + 1
				continue
			end if
			most = null
			bestRow = ""
			for answer in answered
				if most == null or answer.binds["probability"] > most then
					most = answer.binds["probability"]
					bestRow = answer.binds["row"]
				end if
			end for
			if bestRow != "row-" + sentence + "-state-" + state then wrong = wrong + 1
			d = abs(round(most * 10000) / 10000 - ledger[key]["has-drawn-posterior"])
			if d > worst then worst = d
			showed[sentence] = {"state": state, "p": most}
		end for
		h.check(one["label"] + "every box names a sentence the chain walked (" + inside + " of " +
			order.len + ")", inside == order.len)
		h.check(one["label"] + "and settles on the state the chain derives (" + wrong + " of " +
			inside + " differ)", wrong == 0)
		h.check(one["label"] + "and prints that state's mass to the four places it prints (worst " +
			str(worst) + ")", worst <= 1e-9)
		return showed
	end function

	// The paper's own drawing: twelve boxes from sentence 3 to 275, and the chain that reaches
	// them, held to doc-dbn at every slice on the way.
	paperChain = whole(h, {"label": "the paper's whole chain: ",
		"folder": "../data/dbn/whole", "boxes": "../data/dbn/paper/drawn.kb", "states": 4, "t": t})

	// ── The Mermaid a drawing prints ───────────────────────────────────────
	// chain.mmd is pinned by --check, which holds it to what the same code would print again:
	// drift, not agreement. Here its numbers are read against the chain - the cells to the CPT
	// the facts carry, the boxes to the boxes the drawing drew, and, where the chain reaches that
	// sentence, to the posteriors data/dbn/rules.kb derives - so the graph and the chain it draws
	// cannot part company. The paper's twelve boxes are held to the posteriors its whole chain
	// derives, so a graph of bullets is read against the walk that reached them rather than
	// only against the ledger drawn beside it.
	mermaid = function(h, one)
		"Reads a chain.mmd and holds its numbers to the chain it draws."
		q = char(34)
		lines = parser.readLines(parser.resolvePath(one["folder"] + "/chain.mmd", here))
		h.check(one["label"] + "Mermaid reads", not (lines isa error))
		if lines isa error then return

		// The boxes that drawing drew, as facts, which is what says how many there are and what
		// each one prints - a graph that drew another number of boxes is a graph of something else.
		ledger = {}
		drawn = parser.loadFacts(one["t"], here, one["folder"] + "/drawn.kb")
		h.check(one["label"] + "drawing's ledger reads", not (drawn isa error))
		if drawn isa error then return
		for fact in drawn
			if not ledger.hasIndex(fact.subject) then ledger[fact.subject] = {}
			ledger[fact.subject][fact.predicate] = fact.object
		end for

		cells = transitions(one["base"]["chain"])

		slices = []
		edges = []
		for line in lines
			if line.indexOf("-->|") != null then
				edges.push(line)
			else if line.indexOf("<br/>state ") != null then
				slices.push(line)
			end if
		end for
		h.check(one["label"] + "Mermaid draws a box a drawn box, and a cell an arrow",
			slices.len == ledger.len and edges.len == one["states"] * one["states"])

		// A cell is the exp of the log under it, to the three places the arrow prints.
		bad = 0
		worstCell = 0
		for line in edges
			bar = line.indexOf("|" + q)
			head = line[:bar]
			from = val(head[head.indexOf("t") + 1:])
			tail = line[bar + 2:]
			printed = tail[:tail.indexOf(q + "|")]
			rest = tail[tail.indexOf(q + "|") + 2:]
			to = val(rest[rest.indexOf("t") + 1:])
			log = cells["has-log-transition-to-" + to + "/" + from]
			if log == null then
				bad = bad + 1
				continue
			end if
			d = apart(printed, log)
			if d > worstCell then worstCell = d
			if d > 1e-9 then bad = bad + 1
		end for
		h.check(one["label"] + "Mermaid's cells are the chain's CPT, to the three places they" +
			" print (worst " + str(worstCell) + ")", bad == 0)

		// A box's words and number are the drawing's: the slice the graph draws is the box the
		// plate drew, so a graph that settles on another state or prints another posterior is
		// saying something its own drawing does not.
		moved = 0
		worstBox = 0
		said = 0
		wrong = 0
		worstHeld = 0
		for at in range(0, slices.len - 1)
			line = slices[at]
			mark = line.indexOf("<br/>state ")
			rest = line[mark + 11:]
			label = rest[:rest.indexOf(",")]
			tail = rest[rest.indexOf("p=") + 2:]
			printed = val(tail[:tail.indexOf("]")])
			own = ledger["box-" + (at + 1)]
			if own == null then
				moved = moved + 1
				continue
			end if
			index = own["has-drawn-state"]
			same = val(label) == index
			if one["names"] != null then same = one["names"][index] == label
			d = abs(own["has-drawn-posterior"] - printed)
			if d > worstBox then worstBox = d
			if not same or d > 1e-9 then moved = moved + 1

			// Where the chain was derived over this sentence, the box is held to the derivation
			// rather than to the ledger that was drawn beside it.
			sentence = own["has-drawn-sentence"]
			if one["showed"] == null or not one["showed"].hasIndex(sentence) then continue
			shown = one["showed"][sentence]
			said = said + 1
			same = shown["state"] == index
			if one["names"] != null then same = one["names"][index] == label
			d = abs(round(shown["p"] * 10000) / 10000 - printed)
			if d > worstHeld then worstHeld = d
			if not same or d > 1e-9 then
				moved = moved + 1
				wrong = wrong + 1
			end if
		end for
		h.check(one["label"] + "Mermaid's boxes print what the drawing drew (" + moved + " of " +
			slices.len + " differ, worst " + str(worstBox) + ")", moved == 0)
		if one["showed"] != null then
			h.check(one["label"] + "and are the chain's own answers on " + said + " of them (" +
				wrong + " differ, worst " + str(worstHeld) + ")", said > 0 and wrong == 0)
		end if
	end function


	// ── The plate a drawing puts beside the chain ───────────────────────────
	// A plate's circles are as wide as the names they carry, which is what a chain of indexes
	// cannot show: data/dbn/words is the legend's chain again with the four names --names gave
	// it. The SVG is read here because a name wider than its circle is a picture nobody can
	// read, and --svg --check would hold the file steady while saying nothing about it. The
	// numbers are held off the circles the same way, since one drawn inside a state's circle
	// reads as that state's own label, and off the curves too: the drawing's own audit measures
	// the same gaps before it writes, and a file only the code that would rewrite it has checked
	// is a file nobody has read. Spacing is not the whole of it: the numbers are held to the cells
	// their arcs join as well, since two cells that changed places are still well spaced.
	quote = char(34)

	// MiniScript has neither exp nor e, so the base is written out once for both readers that turn
	// a cell's log into the number a drawing prints: an eighth of a digit of error is nowhere
	// near the three places they round to.
	euler = 2.718281828459045

	// A cell as a drawing prints it, against the log its fact carries: three places, and "small"
	// where three places would say zero and the drawing says it is not.
	apart = function(text, log)
		"How far a printed cell is from the log it should have come from."
		if text == "<0.001" then
			if euler ^ log < 0.0005 then return 0
			return 1
		end if
		return abs(round((euler ^ log) * 1000) / 1000 - val(text))
	end function

	// The CPT as the facts carry it: a cell is log P(to | from), written under the destination
	// state's name with the predecessor as its subject.
	transitions = function(facts)
		"One entry a cell, keyed by its destination and the state it came from."
		cells = {}
		for fact in facts
			if fact.predicate.indexOf("has-log-transition-to-") == 0 then
				cells[fact.predicate + "/" + fact.subject] = fact.object
			end if
		end for
		return cells
	end function

	attribute = function(line, name)
		"Reads an attribute out of an SVG element's line."
		at = line.indexOf(name + "=" + quote)
		if at == null then return null
		rest = line[at + name.len + 2:]
		return rest[:rest.indexOf(quote)]
	end function

	plateParts = function(h, one)
		"Reads a plate into its circles, the names they carry and the numbers with their arcs."
		lines = parser.readLines(parser.resolvePath(one["folder"] + "/belief.svg", here))
		h.check(one["label"] + "'s drawing reads", not (lines isa error))
		if lines isa error then return null

		circles = []
		names = []
		numbers = []
		arcs = []
		cells = []
		arc = null
		for line in lines
			size = attribute(line, "font-size")
			path = attribute(line, "d")
			if path != null and path.indexOf("Q") != null then
				// A quadratic: the move, the control point and the end, as six numbers. The
				// arrowheads in <defs> have a d as well, and none of them is a curve.
				points = path.replace("M", " ").replace("Q", " ").replace(",", " ").split(" ")
				curve = []
				for point in points
					if point.len > 0 then curve.push(val(point))
				end for
				if curve.len == 6 then
					arcs.push(curve)
					arc = curve
				end if
			else if line.indexOf("<circle cx=") != null then
				circles.push({"cx": val(attribute(line, "cx")), "cy": val(attribute(line, "cy")),
					"r": val(attribute(line, "r"))})
			else if size == "12" then
				names.push({"x": val(attribute(line, "x")),
					"text": line[line.indexOf(">") + 1:line.indexOf("</text>")]})
			else if size == "11" then
				number = {"x": val(attribute(line, "x")), "y": val(attribute(line, "y")),
					"text": line[line.indexOf(">") + 1:line.indexOf("</text>")]}
				numbers.push(number)
				// The walk writes a number straight after the arc it belongs to, so the arc still
				// open is the one the number is drawn beside.
				if arc != null then
					cells.push({"arc": arc, "x": number["x"], "y": number["y"],
						"text": number["text"]})
					arc = null
				end if
			end if
		end for
		h.check(one["label"] + " draws a circle a state", circles.len == 4)
		h.check(one["label"] + " draws a number a cell, twelve of them and four loops",
			numbers.len == 16 and arcs.len == 16)
		h.check(one["label"] + " draws each number beside its own arc (" + cells.len + " of " +
			arcs.len + ")", cells.len == arcs.len)
		return {"circles": circles, "names": names, "numbers": numbers, "arcs": arcs,
			"cells": cells}
	end function

	// The row is drawn left to right and the circles are written in that order, so a circle's place
	// is its state's index - which is the order --names was given in.
	stateNames = function(parts)
		"Names each state from the circle the plate draws it in, in the order the row is drawn."
		ordered = []
		for circle in parts["circles"]
			own = null
			for candidate in parts["names"]
				if candidate["x"] == circle["cx"] then own = candidate
			end for
			if own == null then return null
			ordered.push(own["text"])
		end for
		return ordered
	end function

	plate = function(h, one)
		"Reads a drawing's plate: a name fits its circle, and no number reaches into one."
		parts = plateParts(h, one)
		if parts == null then return null
		circles = parts["circles"]
		names = parts["names"]
		numbers = parts["numbers"]
		arcs = parts["arcs"]

		// The circle and the name are drawn at one x, so that is what pairs them; the caption
		// is the plate's title rather than a state and pairs with no circle.
		carried = true
		fitted = true
		words = true
		longest = 0
		for circle in circles
			own = null
			for candidate in names
				if candidate["x"] == circle["cx"] then own = candidate
			end for
			if own == null then
				carried = false
				continue
			end if
			// 3.3 pixels a character at font-size 12, so this is the text's half width.
			if 3.3 * own["text"].len > circle["r"] then fitted = false
			if "0123456789".indexOf(own["text"][0]) != null then words = false
			if own["text"].len > longest then longest = own["text"].len
		end for
		h.check("every circle carries the name of its state", carried)
		h.check("and the name is drawn inside the circle it was sized for", fitted)
		h.check("the states are words rather than the indexes doc-dbn gives them", words)
		h.check("the longest of them is a word rather than a digit (" + longest + " letters)",
			longest >= 10)

		// The number's own box - half its text either side, eleven pixels tall - against the
		// circle's edge, which is the same measure the drawing's own audit makes.
		clear = true
		for number in numbers
			half = 3.1 * number["text"].len + 1
			for circle in circles
				dx = 0
				if number["x"] + half < circle["cx"] then dx = circle["cx"] - (number["x"] + half)
				if number["x"] - half > circle["cx"] then dx = (number["x"] - half) - circle["cx"]
				dy = 0
				if number["y"] + 2 < circle["cy"] then dy = circle["cy"] - (number["y"] + 2)
				if number["y"] - 9 > circle["cy"] then dy = (number["y"] - 9) - circle["cy"]
				if sqrt(dx * dx + dy * dy) < circle["r"] then clear = false
			end for
		end for
		h.check("and no number is drawn inside a state's circle", clear)

		// The curves are measured too, so the drawing's audit is not the only thing saying a
		// number sits in a gap: fifty steps a curve is fine for a minimum nowhere near zero.
		closest = 1000
		for number in numbers
			half = 3.1 * number["text"].len + 1
			for arc in arcs
				for step in range(0, 50)
					t = step / 50
					u = 1 - t
					px = u * u * arc[0] + 2 * u * t * arc[2] + t * t * arc[4]
					py = u * u * arc[1] + 2 * u * t * arc[3] + t * t * arc[5]
					dx = 0
					if px < number["x"] - half then dx = number["x"] - half - px
					if px > number["x"] + half then dx = px - (number["x"] + half)
					dy = 0
					if py < number["y"] - 9 then dy = number["y"] - 9 - py
					if py > number["y"] + 2 then dy = py - (number["y"] + 2)
					gap = sqrt(dx * dx + dy * dy)
					if gap < closest then closest = gap
				end for
			end for
		end for
		h.check("and no number is drawn on an arc either (closest " +
			round(closest * 10) / 10 + " pixels)", closest > 1)
		return {"names": stateNames(parts), "parts": parts}
	end function

	// ── Each number, held to the cell its own arc joins ───────────────────────
	// A plate can be well spaced and still be the wrong picture: two cells that changed places
	// are two numbers clear of every line, and --svg --check holds the file to what the same code
	// would draw again rather than to the chain. So the picture is read for its own geometry - an
	// arc's two ends land on the circles of the states the cell joins, which names the pair, and
	// the number drawn beside that arc is held to the CPT the facts carry for that pair. A number
	// is also placed on its arc's apex, so one that kept its text and moved to another slot is a
	// number off its own arc rather than a number nobody asked about.

	touching = function(circles, x, y)
		"Which circle an arc's end lands on, or null when it lands on none."
		best = null
		near = 1000
		for at in range(0, circles.len - 1)
			circle = circles[at]
			d = abs(sqrt((x - circle["cx"]) ^ 2 + (y - circle["cy"]) ^ 2) - circle["r"])
			if d < near then
				near = d
				best = at
			end if
		end for
		if near > 0.5 then return null
		return best
	end function

	plateCells = function(h, one)
		"Holds a plate's numbers to the cells their own arcs join."
		parts = one["parts"]
		cells = transitions(one["base"]["chain"])
		strangers = 0
		wrong = 0
		off = 0
		worst = 0
		for cell in parts["cells"]
			arc = cell["arc"]
			from = touching(parts["circles"], arc[0], arc[1])
			to = touching(parts["circles"], arc[4], arc[5])
			// The curve's apex, which is where the layout puts the number: a quadratic's peak is a
			// quarter of the two ends plus half the control point.
			apex = {"x": (arc[0] + 2 * arc[2] + arc[4]) / 4,
				"y": (arc[1] + 2 * arc[3] + arc[5]) / 4}
			if sqrt((cell["x"] - apex["x"]) ^ 2 + (cell["y"] - apex["y"]) ^ 2) > 30 then
				off = off + 1
			end if
			log = null
			if from != null and to != null then
				log = cells["has-log-transition-to-" + to + "/" + from]
			end if
			if log == null then
				strangers = strangers + 1
				continue
			end if
			d = apart(cell["text"], log)
			if d > worst then worst = d
			if d > 1e-9 then wrong = wrong + 1
		end for
		h.check(one["label"] + "'s arcs land on the states whose cell they draw (" + strangers +
			" of " + parts["cells"].len + " do not)", strangers == 0)
		h.check(one["label"] + "'s numbers are those cells, to the three places they print (" +
			wrong + " of " + parts["cells"].len + " differ, worst " + str(worst) + ")", wrong == 0)
		h.check(one["label"] + "'s numbers sit on their own arcs' apexes (" + off + " of " +
			parts["cells"].len + " do not)", off == 0)
	end function

	// data/dbn/words is the legend's chain with four words on its states: the Mermaid takes its
	// names from the circles the same drawing carries rather than from a list here, so a word there
	// and a word in a circle cannot part company, and its numbers are held to that chain's
	// derivation like the legend's own.
	// The numbers on both plates, each held to the cell its own arc joins: the word-name plate is
	// held to the facts of the legend's chain it is drawn from, the paper's plate to its own.
	words = plate(h, {"label": "the word-name plate", "folder": "../data/dbn/words"})
	paperParts = plateParts(h, {"label": "the paper's plate", "folder": "../data/dbn/paper"})
	wordNames = null
	if words != null then
		wordNames = words["names"]
		plateCells(h, {"label": "the word-name plate", "base": stepped,
			"parts": words["parts"]})
	end if
	if paperParts != null then
		plateCells(h, {"label": "the paper's plate", "base": bullets, "parts": paperParts})
	end if
	mermaid(h, {"label": "the paper's ", "folder": "../data/dbn/paper", "t": t, "states": 4,
		"base": bullets, "names": null, "showed": paperChain})
	mermaid(h, {"label": "the legend case's ", "folder": "../data/dbn/legend", "t": t,
		"states": 4, "base": stepped, "names": null, "showed": legendShowed})
	if wordNames != null then
		mermaid(h, {"label": "the word-name ", "folder": "../data/dbn/words", "t": t,
			"states": 4, "base": stepped, "names": wordNames, "showed": legendShowed})
	end if
end function
