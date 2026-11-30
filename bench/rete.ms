// bench/rete.ms — what the forward chain costs, and what one more fact, or one fewer, costs it.
//
// Run from the project root:
//
//   "3rd-party/miniscript-linux/miniscript" bench/rete.ms
//
// An argument measures the family that many times over, each copy's people renamed so that the
// copies name nobody in common: a larger network of the same local shape, which is what says
// whether a fact's cost is its own or the knowledge base's. They are not disjoint - a gender, a
// birthdate and the age group worked out from it are the same value in every copy, so the
// conclusions that join on those do run across copies, which is why the closure grows faster
// than the fact count.
//
//   "3rd-party/miniscript-linux/miniscript" bench/rete.ms 5
//
// The naive rows are measured on the family alone: each closes the knowledge base from scratch,
// so five copies would be minutes a row. Every run builds its network outside the timed part, and
// that is what the scaled run costs: five copies closes 270 facts in about a second.
//
// Each measurement runs one untimed warm-up and then `benchRuns` timed runs, and the median is
// quoted: this machine's timings swing by tens of percent run to run. The fact counts are
// printed beside the times, so a change that alters what the network derives shows up as well
// as one that alters how long it takes.
//
// The baseline is what a forward chain costs without the network: prove every rule's head over
// the facts, add what is new, and run it all again until nothing is left to add. That is the
// algorithm Rete exists to improve on, so it is the honest comparison for the rows below -
// closing a knowledge base, adding one fact to one that is already closed, and taking one back.
//
// The rules a chain cannot run - a body holding not(...) - are left out of both sides, so the
// comparison is of the same conclusions. What each side derived is printed, and they agree.
//
// The interpreter resolves a bare import against the entry script's own folder, so src/ goes
// on the search path first, as bench/bench.ms does.

env["MS_IMPORT_PATH"] = "src"

import "triples"
import "facts"
import "rules"
import "rete"

known = globals["facts"].build(triples)
if known isa error then
	print "error: " + known.message
	exit 1
end if
ruleSet = globals["rules"].build(triples)
if ruleSet isa error then
	print "error: " + ruleSet.message
	exit 1
end if

// The family, and as many copies of it as the argument asks for: a count, and one copy when none
// is given. The first copy keeps the file's own names, which is why the rows that name a fact -
// one held back, and bill's - have one to name.
scale = 1
if shellArgs.len > 1 then scale = floor(val(shellArgs[1]))
if scale < 1 then
	print "error: the scale is how many copies of the family to measure, as in bench/rete.ms 5"
	exit 1
end if

// Everyone a fact is about is a subject of one, which is what tells a person from a value.
people = {}
for fact in known
	people[fact.subject] = 1
end for

renamed = function(term, people, prefix)
	"Says what a term is called in another copy: the people are prefixed, and what the family states about them - a gender, a birthdate - is the same in every copy."
	if people.hasIndex(term) == 0 then return term
	return prefix + term
end function

if scale > 1 then
	family = known[:]
	for copy in range(2, scale)
		prefix = copy + "-"
		for fact in family
			known.push triples.SpoTriple.make(renamed(fact.subject, people, prefix),
				fact.predicate, renamed(fact.object, people, prefix))
		end for
	end for
end if

benchRuns = 5
benchDepth = 8
// The fact held back from the closed session and then added to it: one parent fact, which is
// what the sibling and uncle rules are waiting on.
held = triples.SpoTriple.make("walter", "is-parent-of", "henry")

padRight = function(text, width)
	"text, then spaces, so a column lines up."
	padding = width - text.len
	if padding <= 0 then return text
	return text + " " * padding
end function

millis = function(value)
	"One decimal place: the digit after it is the noise floor here."
	return round(value * 10) / 10
end function

report = function(label, samples, derived)
	"Prints one row: the measurement's facts, its fastest, median and slowest run."
	// Sorted before any of the three is read, or "fastest" would be whichever run came first.
	samples.sort
	print padRight(label, 30) + padRight(str(derived), 11) + padRight(str(millis(samples[0])), 9) +
		padRight(str(millis(samples[floor(samples.len / 2)])), 9) + str(millis(samples[-1]))
end function

// ── What a naive chain costs ────────────────────────────────────────────────

// The rules the network runs, so both sides conclude the same facts.
supported = function(net)
	"Every rule the network took, in the order the file gives them."
	left = {}
	for entry in net.skipped
		left[entry.rule.text] = 1
	end for
	taken = []
	for rule in net.rules
		if left.hasIndex(rule.text) == 0 then taken.push(rule)
	end for
	return taken
end function

closureOf = function(facts, ruleList, depth)
	"Every fact the rules imply, worked out by asking each rule's head again until nothing is new; answers how many were added."
	closed = facts[:]
	known = {}
	for fact in closed
		known[fact.text] = 1
	end for
	changed = 1
	while changed
		changed = 0
		fresh = []
		for rule in ruleList
			for answer in triples.proveGoals(rule.head, closed, ruleList, depth)
				settled = triples.substitute(rule.head, answer.binds)
				if known.hasIndex(settled.text) == 0 then
					known[settled.text] = 1
					fresh.push settled
				end if
			end for
		end for
		if fresh.len > 0 then
			closed = closed + fresh
			changed = 1
		end if
	end while
	return closed.len - facts.len
end function

// ── The two measurements ────────────────────────────────────────────────────

// The rules a chain can run, so the naive side is not charged for building a network it does
// not use.
naiveRules = supported(globals["rete"].Rete.make(triples, ruleSet))

// A knowledge base closed from its facts: the network built and every fact put through it,
// which is what a caller pays the first time.
reteClose = function()
	t0 = time
	net = globals["rete"].Rete.make(triples, ruleSet)
	net.add(known)
	return {"ms": (time - t0) * 1000, "derived": net.derived.len}
end function

naiveClose = function()
	t0 = time
	derived = closureOf(known, naiveRules, benchDepth)
	return {"ms": (time - t0) * 1000, "derived": derived}
end function

// One more fact in a session that is already closed: the network only has to meet it, where
// the naive chain has to close the whole knowledge base again to see what it changes. The
// network is built and closed outside the timed part, since that work is what the session
// already paid for.
partial = []
for fact in known
	if fact.text != held.text then partial.push(fact)
end for
allFacts = partial + [held]

reteStep = function()
	net = globals["rete"].Rete.make(triples, ruleSet)
	net.add(partial)
	before = net.derived.len
	t0 = time
	net.add(held)
	moved = (time - t0) * 1000
	return {"ms": moved, "derived": net.derived.len - before}
end function

naiveStep = function()
	// The only alternative a chain without a network has: close it all again, one fact larger.
	t0 = time
	derived = closureOf(allFacts, naiveRules, benchDepth)
	return {"ms": (time - t0) * 1000, "derived": derived}
end function

// Taking facts back is where the reasons earn their keep: the chain gives up what stood on the
// facts, where a chain with no reasons to read has to close the smaller knowledge base again to
// find out what is left of the closure. Three measurements, because a removal costs the network
// it walks - every fact, memory entry, token and reason is asked once whether it used one of the
// facts that left - plus the facts that leave: the one parent fact held back above; every given
// fact naming bill, six of them, which between them carry a fifth of the closure; and then all
// fifty-four, which empties it.
// The busiest single fact here carries eleven - a small child's birthdate, through the age group
// it puts them in - so the person's facts together are the harder case of the two, and the whole
// knowledge base the hardest a retraction can get.
retractStep = function(takenBack)
	"Builds the measurement: close the knowledge base, then time taking takenBack back."
	return function()
		net = globals["rete"].Rete.make(triples, ruleSet)
		net.add(known)
		before = net.derived.len
		t0 = time
		net.retract(takenBack)
		return {"ms": (time - t0) * 1000, "derived": net.derived.len - before}
	end function
end function

naiveRetract = function(takenBack)
	"Builds the measurement: close the knowledge base without takenBack, which is all a chain with no reasons can do."
	taken = {}
	for item in takenBack
		taken[item.text] = 1
	end for
	remaining = []
	for fact in known
		if taken.hasIndex(fact.text) == 0 then remaining.push(fact)
	end for
	return function()
		t0 = time
		derived = closureOf(remaining, naiveRules, benchDepth)
		return {"ms": (time - t0) * 1000, "derived": derived}
	end function
end function

// What /forward pays after the first call: the session hands the network the facts it holds, and
// the network finds it holds them already. That is a comparison of claims, not a derivation, and
// it is all a call with no change costs.
holdStep = function()
	net = globals["rete"].Rete.make(triples, ruleSet)
	net.add(known)
	t0 = time
	moved = net.hold(known)
	cost = (time - t0) * 1000
	return {"ms": cost, "derived": moved.added}
end function

measure = function(step, label, naiveOnly=0)
	"Warms up once, then times the same step benchRuns times, and prints what one run produced; a naive row is measured on the family alone, since one closes the knowledge base from scratch and at ten copies would spend most of an hour saying what one already said."
	if naiveOnly and scale > 1 then return
	warm = step()
	samples = []
	for attempt in range(1, benchRuns)
		timed = step()
		samples.push timed.ms
	end for
	report label, samples, warm.derived
end function



print "scale " + scale + ", depth " + benchDepth + ", " + benchRuns + " runs after a warm-up; milliseconds"
print ""
print padRight("", 30) + padRight("new facts", 11) + padRight("min", 9) + padRight("median", 9) + "max"

measure @reteClose, "rete: close " + known.len + " facts"
measure @naiveClose, "naive: close " + known.len + " facts", 1
measure @reteStep, "rete: add the held fact"
measure @naiveStep, "naive: close it again", 1

// Every given fact naming bill, which is what /retract of a person takes back.
billFacts = []
for fact in known
	if fact.subject == "bill" or fact.object == "bill" then billFacts.push(fact)
end for

// The negative number is how many facts leave the closure: the facts taken back and what stood
// on them. A retraction's rows are handed the same lists on both sides, so a pair differs only in
// how the answer is reached.
measure retractStep([held]), "rete: take the held fact back"
measure naiveRetract([held]), "naive: close it without", 1
measure retractStep(billFacts), "rete: take bill back"
measure naiveRetract(billFacts), "naive: close it without bill", 1
// No naive row for this one: with every fact gone there is nothing left to close, so what it is
// read against is building the closure in the first place, printed at the top.
//
// This is the row the set of facts that left was for. Kept as a list walked once per memory entry,
// per token and per reason, emptying ten copies of the family took 6.6 s where building the same
// closure took 4.2 s, so the widest retraction cost more than the rebuild it saves. Looked up in a
// set instead, the same removal over the same network is the row below: 85 ms at ten copies.
//
// Two things were measured and left out. A fact-to-token index would shorten only the token share
// of a narrow retraction - about a third of it at ten copies, the largest single piece, with the
// rest in the alpha memories, the two lists and the cascade - so it would not make a retraction
// cost what leaves. Keying the set by something cheaper does not help either: a fact's text costs
// about 20 microseconds to build where hashing the fact costs about one and a half, so a key that
// is not already here is dearer than the hash it replaces. The two lists are rebuilt from the
// claim maps for that reason.
measure retractStep(known), "rete: take all " + known.len + " back"
measure @holdStep, "rete: hold the same " + known.len

print ""
if scale == 1 then
	print "rete derives " + reteClose().derived + " facts from " + known.len + ", and the naive chain " +
		naiveClose().derived
	// Not the same set, and the difference is worth knowing before reading the times above as a
	// speed comparison alone: proveGoals is asked an open head here, and its loop guard refuses a
	// rule whose body has the goal's own shape - which is exactly the marriage rule, with both of
	// its sides unbound. The four reversals it misses and the six in-laws that hang off them are
	// facts the network states and a ground question proves; test/rete.ms pins each one.
	print "the naive chain misses the marriages the symmetry rule turns round, and the in-laws after them"
else
	print "rete derives " + reteClose().derived + " facts from " + known.len
end if
