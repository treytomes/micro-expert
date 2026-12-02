// bench/logchain.ms — what one slice of a log-space forward chain costs through the search.
//
// Run from the project root:
//
//   "3rd-party/miniscript-linux/miniscript" bench/logchain.ms
//
// An argument is how many slices to step, each of them one query:
//
//   "3rd-party/miniscript-linux/miniscript" bench/logchain.ms 400
//
// A second argument is how many slices the network row steps, 40 unless it says otherwise:
//
//   "3rd-party/miniscript-linux/miniscript" bench/logchain.ms 200 40
//
// The network row's cost a slice still rises as the chain grows, so stepping it as far as the
// search would make a long run dearer than the comparison needs - though a slice is now cheaper
// through the network than through the search. What it costs, what it was, and why it climbs are
// DONE.md's to state, in the entries for the group node and the two indexes; a figure here would
// be one stand's and go stale. It steps a shorter chain by default and the run stays quick; the
// search is then stepped that same number of slices as well, so the ratio printed below the table
// is one size against one size. A run that wants the before and after read off one table gives
// both arguments the same number: `bench/logchain.ms 40` steps both at 40, and
// `bench/logchain.ms 100 100` does it at 100.
// A first argument shorter than the network row's default - `bench/logchain.ms 20` - steps that
// many slices for every row, since a short run is asking about a short chain.
//
// A slice is what doc-dbn's forward filter does per token: the slice's own rows, the alphas the
// slice before it answered, and a log-sum-exp over the predecessors between them. One query
// answers a whole slice - the rows are joined to their alphas by the rule, three answers for a
// three-state chain - so the figure printed is what one step of a filter costs here.
//
// Four rows are measured - five when the network steps a shorter chain, the fifth being the
// search on that same chain - and the second is the floor the first pays on top of. The arithmetic
// row steps the same chain with nothing but add and the log-sum-exp, its logs precomputed as a
// file of CPT cells holds them; what the search, the fold and the proof records add is the
// difference. The third is the search with its CPT's cells named by destination instead of joined
// through an edge - one fact a predecessor where the first asks three - which is the fold body
// TODO.md item 10 records. The fourth steps the same chain through the network instead, a slice
// added at a time and the slice behind it closed, which is what the forward chain's fold node and
// a caller closing a slice cost: DONE.md's group-node entry carries the figure it had when the
// node fired on every reading, and this row is what compares that with what it costs now. All four
// stand the same chain up from the same alphas, and the last slice's log alpha is printed for
// each, because a fast chain that answers the wrong number is not a measurement.
//
// The facts for one slice are built inside the timed loop, since a filter builds them too. One
// untimed warm-up runs first and then `benchRuns` timed runs, and the median is quoted - this
// machine's timings swing by tens of percent run to run, and the per-slice figure is the whole run
// divided by its steps.
//
// The comparison this exists for is doc-dbn's: its forward filter and its Viterbi step take a few
// hundred microseconds a slice in C# over a K-state chain, where the search here costs 33 to 37 ms
// one at both 200 and 400 slices. An earlier stand of this bench, before it carried the third row,
// gave 41 to 57 ms for the same slice, and the work a slice carries has not changed, so that spread
// is this machine's clock - it swings by tens of percent between stands. TODO.md item 10 carries
// both figures and says which is which.

env["MS_IMPORT_PATH"] = "src"

import "triples"
import "rete"

// The base log space keeps, taken from the module so the two cannot drift apart.
euler = triples.eulerNumber

ln = function(value)
	return log(value, euler)
end function

spo = function(s, p, o)
	return triples.SpoTriple.make(s, p, o)
end function

logSumExp = function(values)
	"The fold's arithmetic written out: the largest carries the sum and the rest are scaled to it."
	best = values[0]
	for value in values
		if value > best then best = value
	end for
	total = 0
	for value in values
		total = total + euler ^ (value - best)
	end for
	return best + ln(total)
end function

stateCount = 3
matrix = [[0.5, 0.3, 0.2], [0.2, 0.6, 0.2], [0.1, 0.3, 0.6]]
evidence = 0.1
start = [0.6, 0.3, 0.1]

// The logs the arithmetic row starts from, as a file of CPT cells holds them: the KB's own rule
// takes the same numbers as facts and never computes a log of its own.
logMatrix = []
for from in range(0, stateCount - 1)
	row = []
	for to in range(0, stateCount - 1)
		row.push(ln(matrix[from][to]))
	end for
	logMatrix.push(row)
end for
logEvidence = ln(evidence)

slices = 200
netSlices = 40
if shellArgs.len > 1 then slices = floor(val(shellArgs[1]))
if shellArgs.len > 2 then netSlices = floor(val(shellArgs[2]))
if slices < 2 then
	print "error: the argument is how many slices to step, as in bench/logchain.ms 400"
	exit 1
end if
if netSlices < 2 then
	print "error: the second argument is how many slices the network row steps, as in " +
		"bench/logchain.ms 400 40"
	exit 1
end if
// A run shorter than the network row's default steps that many slices for every row: the short
// argument is the one that says how long a chain to measure.
if shellArgs.len <= 2 and netSlices > slices then netSlices = slices

benchRuns = 5
// A slice's body reaches the fold, and the fold reaches the slice before it: one level each, and
// the previous slice's alphas are facts rather than another rule firing.
depth = 4
steps = slices - 1
// The same accounting for a row stepped a different number of slices.
stepsFor = function(count)
	return count - 1
end function

step = triples.parseRule("has-log-alpha(?row, ?log) => and(at-slice(?row, ?t), " +
	"equal(?previous-slice, subtract(?t, 1)), is-state(?row, ?to), " +
	"is-state(?likelihood, ?to), has-log-likelihood(?likelihood, ?evidence), " +
	"equal(?log-total, log-sum-exp(?term, and(at-slice(?previous, ?previous-slice), " +
	"is-state(?previous, ?from), has-log-alpha(?previous, ?before), is-to(?edge, ?to), " +
	"is-from(?edge, ?from), has-log-transition(?edge, ?transition), " +
	"equal(?term, add(?before, ?transition))))), " +
	"equal(?log, add(?evidence, ?log-total)))")
if step isa error then
	print "error: " + step
	exit 1
end if

// The same step with the CPT's cells named by destination: a state's cells take a predicate of
// their own, one fact a state says which, and the body asks for that name rather than for an edge.
namedStep = triples.parseRule("has-log-alpha(?row, ?log) => and(at-slice(?row, ?t), " +
	"equal(?previous-slice, subtract(?t, 1)), is-state(?row, ?to), " +
	"is-state(?likelihood, ?to), has-log-likelihood(?likelihood, ?evidence), " +
	"equal(?log-total, log-sum-exp(?term, and(at-slice(?previous, ?previous-slice), " +
	"is-state(?previous, ?from), has-log-alpha(?previous, ?before), " +
	"has-transition-name(?to, ?name), ?name(?from, ?transition), " +
	"equal(?term, add(?before, ?transition))))), " +
	"equal(?log, add(?evidence, ?log-total)))")
if namedStep isa error then
	print "error: " + namedStep
	exit 1
end if

// The chain's own facts: the CPT as logs, and one likelihood per state.
constants = []
for from in range(0, stateCount - 1)
	for to in range(0, stateCount - 1)
		edge = "edge-" + from + "-to-" + to
		constants.push(spo(edge, "is-from", from))
		constants.push(spo(edge, "is-to", to))
		constants.push(spo(edge, "has-log-transition", logMatrix[from][to]))
	end for
end for
likelihoods = []
for to in range(0, stateCount - 1)
	likelihoods.push(spo("likelihood-" + to, "is-state", to))
	likelihoods.push(spo("likelihood-" + to, "has-log-likelihood", logEvidence))
end for
constants = constants + likelihoods

// The same CPT as cells a state names, and one fact a state holding the name: what the fold body
// asks for instead of an edge, so one fact answers a predecessor where the first asks three.
namedConstants = []
for from in range(0, stateCount - 1)
	for to in range(0, stateCount - 1)
		namedConstants.push(spo(from, "has-log-transition-to-" + to, logMatrix[from][to]))
	end for
end for
for to in range(0, stateCount - 1)
	namedConstants.push(spo(to, "has-transition-name", "has-log-transition-to-" + to))
end for
namedConstants = namedConstants + likelihoods

chainThrough = function(step, constants, count)
	"Steps the chain one query a slice with this step and these constants."
	facts = []
	for to in range(0, stateCount - 1)
		facts.push(spo("row-0-state-" + to, "at-slice", 0))
		facts.push(spo("row-0-state-" + to, "is-state", to))
		facts.push(spo("row-0-state-" + to, "has-log-alpha", ln(start[to])))
	end for
	t0 = time
	for slice in range(1, count)
		// The rows this slice answers for, beside the alphas the last one left: the question names
		// the slice, so the older answers are not what it asks for.
		held = facts[:] + constants
		for to in range(0, stateCount - 1)
			held.push(spo("row-" + slice + "-state-" + to, "at-slice", slice))
			held.push(spo("row-" + slice + "-state-" + to, "is-state", to))
		end for
		asked = [spo(triples.var("row"), "at-slice", slice),
			spo(triples.var("row"), "is-state", triples.var("to")),
			spo(triples.var("row"), "has-log-alpha", triples.var("log"))]
		answered = triples.proveConditions(asked, held, [step], depth, {})
		facts = []
		last = null
		for answer in answered
			facts.push(spo(answer.binds["row"], "at-slice", slice))
			facts.push(spo(answer.binds["row"], "is-state", answer.binds["to"]))
			facts.push(spo(answer.binds["row"], "has-log-alpha", answer.binds["log"]))
			if answer.binds["to"] == 1 then last = answer.binds["log"]
		end for
	end for
	return {"micros": (time - t0) * 1000000 / stepsFor(count), "answers": answered.len,
		"last": last}
end function

searchChain = function
	return chainThrough(step, constants, slices)
end function

searchAtNet = function
	"The search stepped as many slices as the network row, which is what its figure is compared with."
	return chainThrough(step, constants, netSlices)
end function

// The same chain through the network: the alphas of a slice are what the rule derived from the
// slice before, so nothing is carried in by hand and a slice is one `add`.
sliceRows = function(slice)
	"The rows a slice answers for: one per state, at that slice."
	rows = []
	for to in range(0, stateCount - 1)
		rows.push(spo("row-" + slice + "-state-" + to, "at-slice", slice))
		rows.push(spo("row-" + slice + "-state-" + to, "is-state", to))
	end for
	return rows
end function

firstRows = function
	"The first slice's rows, with the alphas the filter starts from."
	rows = sliceRows(0)
	for to in range(0, stateCount - 1)
		rows.push(spo("row-0-state-" + to, "has-log-alpha", ln(start[to])))
	end for
	return rows
end function

networkChain = function
	"A slice at a time through the network, which derives the next slice's alphas itself."
	network = rete.Rete.make(triples, [step])
	network.add(constants + firstRows)
	t0 = time
	for slice in range(1, netSlices)
		network.add(sliceRows(slice))
		// The chain knows the slice before this one is done: nothing more will be said about a row
		// in it or a predecessor out of it, so the tokens waiting on one are let go.
		network.forgetBefore(["t", "previous-slice"], slice)
	end for
	micros = (time - t0) * 1000000 / stepsFor(netSlices)
	// The same answer the search row ends on: the loop above stops at the slice the search does.
	lastRow = "row-" + netSlices + "-state-"
	answers = 0
	last = null
	for fact in network.derivedOf("has-log-alpha")
		if fact.subject.indexOf(lastRow) != 0 then continue
		answers = answers + 1
		if fact.subject == lastRow + "1" then last = fact.object
	end for
	return {"micros": micros, "answers": answers, "last": last}
end function

namedChain = function
	return chainThrough(namedStep, namedConstants, slices)
end function

plainChain = function
	"Steps the same chain with nothing but the arithmetic, which is what the search adds to."
	logs = []
	for to in range(0, stateCount - 1)
		logs.push(ln(start[to]))
	end for
	t0 = time
	for slice in range(1, slices)
		next = []
		for to in range(0, stateCount - 1)
			terms = []
			for from in range(0, stateCount - 1)
				terms.push(logs[from] + logMatrix[from][to])
			end for
			next.push(logEvidence + logSumExp(terms))
		end for
		logs = next
	end for
	return {"micros": (time - t0) * 1000000 / steps, "answers": logs.len, "last": logs[1]}
end function

padRight = function(text, width)
	"text, then spaces, so a column lines up."
	padding = width - text.len
	if padding <= 0 then return text
	return text + " " * padding
end function

measure = function(run, label)
	"One untimed warm-up, then the timed runs: fastest, median and slowest a slice."
	warm = run()
	samples = []
	for attempt in range(1, benchRuns)
		samples.push run().micros
	end for
	samples.sort
	median = samples[floor(samples.len / 2)]
	print padRight(label, 34) + padRight(str(warm.answers), 9) +
		padRight(str(round(samples[0])), 9) + padRight(str(round(median)), 9) + str(round(samples[-1]))
	return {"micros": median, "last": warm.last}
end function

if netSlices == slices then
	print "slices " + slices + ", " + stateCount + " states, " + benchRuns +
		" runs after a warm-up; microseconds a slice"
else
	print "slices " + slices + ", the network row " + netSlices + ", " + stateCount + " states, " +
		benchRuns + " runs after a warm-up; microseconds a slice"
end if
print ""
print padRight("what one slice costs", 34) + padRight("answers", 9) + padRight("fastest", 9) +
	padRight("median", 9) + "slowest"

searched = measure(@searchChain, "the chain through the search")
named = measure(@namedChain, "the search with named cells")
arithmetic = measure(@plainChain, "the same arithmetic alone")
// The network's figure is one slice of a shorter chain, so it is compared with the search on that
// same chain: a row of its own when the two sizes differ, and the row above when they do not.
compared = searched
if netSlices != slices then compared = measure(@searchAtNet, "the search, at its slices")
networked = measure(@networkChain, "the chain through the network")

print ""
difference = abs(searched.last - arithmetic.last)
// The network steps its own chain, so its answer is printed beside the search's on that same
// chain: the four agree at one size, and at two sizes each pair agrees on its own.
if netSlices == slices then
	print "the last slice, state 1: " + round(searched.last, 9) + " through the search, " +
		round(named.last, 9) + " with named cells, " + round(arithmetic.last, 9) + " alone, " +
		round(networked.last, 9) + " through the network"
else
	print "the last slice, state 1: " + round(searched.last, 9) + " through the search, " +
		round(named.last, 9) + " with named cells, " + round(arithmetic.last, 9) + " alone"
	print "the network's slice " + netSlices + ", state 1: " + round(networked.last, 9) +
		" through the network, " + round(compared.last, 9) + " through the search"
end if
print "the two searches " + abs(searched.last - named.last) + " apart, the search and the " +
	"arithmetic " + difference + " apart, the network and the search at its own slices " +
	abs(networked.last - compared.last) + " apart"
if netSlices != slices then
	print "at " + netSlices + " slices the network costs " +
		round(networked.micros / compared.micros, 2) + " times the search: " +
		round(networked.micros) + " against " + round(compared.micros) + " microseconds a slice"
end if
print "whole run: " + round(searched.micros * steps / 1000) + " ms through the search, " +
	round(named.micros * steps / 1000) + " ms with named cells, " +
	round(arithmetic.micros * steps / 1000) + " ms alone, " +
	round(networked.micros * stepsFor(netSlices) / 1000) + " ms through the network"
