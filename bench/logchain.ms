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
// A slice is what doc-dbn's forward filter does per token: the slice's own rows, the alphas the
// slice before it answered, and a log-sum-exp over the predecessors between them. One query
// answers a whole slice - the rows are joined to their alphas by the rule, three answers for a
// three-state chain - so the figure printed is what one step of a filter costs here.
//
// Two rows are measured, and the second is the floor the first pays on top of. The arithmetic row
// steps the same chain with nothing but add and the log-sum-exp, its logs precomputed as a file of
// CPT cells holds them; the difference is what the search, the fold and the proof records cost.
// Both rows stand the same chain up from the same alphas, and the last slice's log alpha is
// printed for both, because a fast chain that answers the wrong number is not a measurement.
//
// Every run steps the whole chain outside the timed part of nothing: the facts for one slice are
// built in the timed loop, since a filter builds them too. One untimed warm-up runs first and then
// `benchRuns` timed runs, and the median is quoted - this machine's timings swing by tens of
// percent run to run, and the per-slice figure is the whole run divided by its steps.
//
// The comparison this exists for is doc-dbn's: its forward filter and its Viterbi step take a few
// hundred microseconds a slice in C# over a K-state chain, where a three-state chain here costs
// about 48 ms one - the arithmetic below says how much of that is the fold. TODO.md item 10
// carries both numbers.

env["MS_IMPORT_PATH"] = "src"

import "triples"

spo = function(s, p, o)
	return triples.SpoTriple.make(s, p, o)
end function

euler = 2.718281828459045

ln = function(value)
	return log(value, euler)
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
if shellArgs.len > 1 then slices = floor(val(shellArgs[1]))
if slices < 2 then
	print "error: the argument is how many slices to step, as in bench/logchain.ms 400"
	exit 1
end if

benchRuns = 5
// A slice's body reaches the fold, and the fold reaches the slice before it: one level each, and
// the previous slice's alphas are facts rather than another rule firing.
depth = 4
steps = slices - 1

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
for to in range(0, stateCount - 1)
	constants.push(spo("likelihood-" + to, "is-state", to))
	constants.push(spo("likelihood-" + to, "has-log-likelihood", logEvidence))
end for

searchChain = function
	"Steps the chain one query a slice: the slice's rows, the alphas before them, the fold between."
	facts = []
	for to in range(0, stateCount - 1)
		facts.push(spo("row-0-state-" + to, "at-slice", 0))
		facts.push(spo("row-0-state-" + to, "is-state", to))
		facts.push(spo("row-0-state-" + to, "has-log-alpha", ln(start[to])))
	end for
	byState = {}
	t0 = time
	for slice in range(1, slices - 1)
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
		byState = {}
		for answer in answered
			facts.push(spo(answer.binds["row"], "at-slice", slice))
			facts.push(spo(answer.binds["row"], "is-state", answer.binds["to"]))
			facts.push(spo(answer.binds["row"], "has-log-alpha", answer.binds["log"]))
			byState[answer.binds["to"]] = answer.binds["log"]
		end for
	end for
	return {"micros": (time - t0) * 1000000 / steps, "byState": byState}
end function

plainChain = function
	"Steps the same chain with nothing but the arithmetic, which is what the search adds to."
	logs = []
	for to in range(0, stateCount - 1)
		logs.push(ln(start[to]))
	end for
	t0 = time
	for slice in range(1, slices - 1)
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
	byState = {}
	for to in range(0, stateCount - 1)
		byState[to] = logs[to]
	end for
	return {"micros": (time - t0) * 1000000 / steps, "byState": byState}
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
	print padRight(label, 34) + padRight(str(warm.byState.len), 9) +
		padRight(str(round(samples[0])), 9) + padRight(str(round(median)), 9) + str(round(samples[-1]))
	return {"micros": median, "byState": warm.byState}
end function

print "slices " + slices + ", " + stateCount + " states, " + benchRuns + " runs after a warm-up; " +
	"microseconds a slice"
print ""
print padRight("what one slice costs", 34) + padRight("answers", 9) + padRight("fastest", 9) +
	padRight("median", 9) + "slowest"

searched = measure(@searchChain, "the chain through the search")
arithmetic = measure(@plainChain, "the same arithmetic alone")

print ""
difference = abs(searched.byState[1] - arithmetic.byState[1])
print "the last slice, state 1: " + round(searched.byState[1], 9) + " through the search, " +
	round(arithmetic.byState[1], 9) + " alone, " + difference + " apart"
print "whole run: " + round(searched.micros * steps / 1000) + " ms through the search, " +
	round(arithmetic.micros * steps / 1000) + " ms alone"
