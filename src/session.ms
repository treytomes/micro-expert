// session.ms — a prompt that takes facts and rules, and asks for what is missing.
//
// The session starts from the arrays main.ms already builds and adds to them in
// memory, so a fact or a rule typed at the prompt is searchable straight away, and
// nothing is written back to source unless a /save-* command asks:
//
//   import "session"
//   session.run(session)
//
// Like facts.ms and rules.ms, this module is handed the host's copies of triples.ms
// and rule.ms rather than importing them, for the same reason: a module that imports
// triples.ms gets its own copy of its classes, and the solver only agrees with itself.
//
// A session is one record, so the functions below can hand each other what they share
// without a seven-argument list:
//
//   session = {"triples": triples, "Rule": Rule, "facts": facts, "rules": rules,
//       "depth": 8, "minConfidence": 0, "verbose": 0, "nlp": 0, "style": style,
//       "schema": schema, "types": types, "paths": paths, "knowledge": knowledge,
//       "providers": registry,
//       "io": {"read": reader, "say": writer}, "askWhy": reason, "askType": type,
//       "askKind": kind, "askFact": fact}
//
// verbose prints the proof tree before each answer, and nlp says an answer - and the tree
// above it - as sentences instead of facts. Both are off unless the run asked for them.
//
// minConfidence is --min-confidence, and it hides nothing: an answer less certain than it is
// still answered, and said in words as a guess, since a percentage at the end of a line is
// easy to read past. Zero is no floor at all, which is what a run naming none asked for.
//
// schema is schema.ms, the module that knows the field-type format, and types is what it
// loaded from data/schema.kb - or null for a session that checks nothing. A fact typed
// at the prompt is held against the types before it is stored. Like triples and Rule,
// the module is handed in rather than imported: a bare import resolves against the
// entry script's folder, so this file would find a same-named module of the suite's
// (or a host's) instead of the one beside it.
//
// paths is where each of the three data files came from, and knowledge.ms is the parser
// and writer for their format: it reads and writes the files, and names a file typed at
// the prompt (adding the .kb a bare name leaves off). So /save-* and /load-* work on the
// domain the run started with, or on a file named there.
//
// io is how a session talks, and the reason its checks need no terminal: read takes
// the prompt and returns a line (null ends the session), say takes a finished line.
//
// providers is the registry src/providers.ms builds from the service maps, or null for a
// session that asks nothing of the network: a notebook's. A question needing a fact a service
// declares it can answer asks that service before it asks the reader, and a service that fails
// says so once and leaves the fact to the prompt, which is what a session with no registry
// does for every fact.
//
// askWhy is set while a question waits for a value: what a value there stands for, and the
// question the fact is needed for when it is a rule's. A host that reads at a terminal has
// the report right above the prompt and ignores it; a notebook draws the question in a box
// under its own cell, and the box can outlive that report. askType is set for the same
// moment: the field's schema type, so a host can put up the control the value takes - a
// checkbox for a boolean, a list for an enum, a calendar for a date - rather than a blank
// line the reader has to guess the shape of. Both are cleared again once the value is in.
//
// askKind and askFact are set for the other question a session puts. A fact a question completed
// is offered rather than assumed, and a host can put that offer its own way - Add and Don't add
// rather than a [y/N] line - if it knows which offer it is and which fact it would add: askKind
// says "confirm", askFact names the fact, and both are cleared once the offer is answered.
//
// A line starting with / is a command for the session itself (see commandList); any
// other line is knowledge or a question, and the report already draws the difference:
// a line with => is a rule, a line with a variable in it is a question, and a ground
// line is a fact.
//
// The loop, the talk with the reader, the slash commands and the saving and loading of the
// components described below come from repl/repl.ms, none of which knows what a fact is. It is
// imported rather than handed in - a fallback is a function, not a class, so a second copy would
// still agree with this one - and what this module gives it back is the reading of a line of
// knowledge (session.fallback), the commands the session answers itself, and the three
// components, so the library dispatches a table it was handed rather than names it knows.
//
// Nothing here knows what a color is either: paint comes from triples.ms, and the one
// style map main.ms builds carries the report's roles and the session's alike, so a
// single NO_COLOR leaves the whole run plain.

// The library is a path rather than a name: a two-segment import binds no name of its own inside
// a module in this interpreter, so the map is read from the globals the entry script shares. The
// entry therefore imports "repl/repl" before it imports this module - main.ms and the suite both
// do - and `repl` below is that same map.
import "repl/repl"
// mermaid.ms draws what the session holds and holds no class of its own, so importing it here
// is safe in the way a bare import is not for triples.ms: there is no class identity to agree on.
import "mermaid"
// providers.ms holds no class of its own either, so it is imported for the same reason: the
// registry a session is handed is read through it, and there is nothing for two copies to
// disagree about.
import "providers"
// A schema line may declare a family of predicates, so the type a variable stands in is read
// through family.ms rather than off the exact name.
import "family"

repl = globals["repl/repl"]

// ── What the prompt library is given ────────────────────────────────────────
// The library knows the loop and nothing about a fact, so the session gives it the two
// pointers it asks for - paint and fallback - and the command table it dispatches. They are
// module-level functions, never closures - a function defined inside another cannot see this
// module's own functions in this interpreter, only the one it sits in.

paint = function(session, role, text)
	"One piece of text in a role's color: the style map and the painter both come from the session."
	return session.triples.paint(session.style, role, text)
end function

// What askValue answers when the user changes the knowledge base rather than giving a
// value - taking a fact back, or asserting one. A map, so a typed value can never be
// mistaken for it, and both mean the same thing to the fill: start the round again.
changedMark = {"changed": 1}

// What a question's prompt answers when it was given one of the commands a question honours
// but the command could not do what it asked - nothing to take back, or no such fact. It is
// a second mark rather than changedMark because the two prompts treat it differently: a
// value prompt asks again, while an add-it prompt leaves the question where it stands.
unmovedMark = {"unmoved": 1}

// ── Slash commands ───────────────────────────────────────────────────────────
// One line that starts with / is aimed at the session rather than the knowledge base, and
// the repl library dispatches it: the table below is what this session answers, and /help prints it
// beside the library's own /exit and /help. A command takes the session and whatever
// followed the name, and answers whether the session should end - which none of these do.

commandTable = function()
	"Every command this session answers itself, in the order /help lists them; its saves and loads come from its components."
	return [
		{"name": "/undo", "note": "take back the last change", "run": @undoCommand},
		{"name": "/retract", "note": "take a stored fact out", "run": @retractCommand},
		{"name": "/facts", "note": "list the facts", "run": @listFacts},
		{"name": "/conflicts", "note": "list the claims held twice and the questions answered two ways",
			"run": @conflictsCommand},
		{"name": "/rules", "note": "list the rules", "run": @listRules},
		{"name": "/mermaid", "note": "draw the facts as Mermaid, or write them to a file",
			"parameters": [{"name": "file", "optional": 1}], "run": @mermaidCommand},
		{"name": "/forward", "note": "print what follows from the facts, or for one predicate",
			"parameters": [{"name": "predicate", "optional": 1}], "run": @forwardCommand},
		{"name": "/why", "note": "name the weakest reading behind an answer", "run": @whyCommand},
		{"name": "/verbose", "note": "show the proof tree before each answer, or stop showing it",
			"parameters": [{"name": "on|off", "optional": 1}], "run": @verboseCommand},
		{"name": "/nlp", "note": "say answers as sentences, or as the facts they are",
			"parameters": [{"name": "on|off", "optional": 1}], "run": @nlpCommand},
	]
end function

undoCommand = function(session, command, argument)
	"Takes back the last change, as /undo; the session carries on either way."
	undo(session)
	return false
end function

// ── Changes the session can take back ───────────────────────────────────────
// /undo reverses the last change, and a change is no longer only an add: a value that took
// a unique(...) field's place, and a fact taken out by hand, have to be reversible too or
// the session would offer to take back what it cannot put back. So each one is recorded as
// it happens, and the record is what /undo reads: an add drops the last fact, a replacement
// swaps the old one back into the place it stood in, and a retraction puts its fact back
// where it was. A service's answer is one change too, holding the changes its several facts
// made, so /undo takes a whole answer back rather than a fact at a time; the change also
// remembers the request that answered it, so taking it back lets the question ask that service
// again rather than falling to the reader. The list is why nothing has to compare against a
// starting length.

noteChange = function(session, step)
	"Records a change /undo can reverse."
	if not session.hasIndex("changes") then session.changes = []
	session.changes.push(step)
end function

undo = function(session)
	"Takes back the last change the session made - an added fact, a replacement, a retraction, or an answer a service gave - or says there is none."
	if not session.hasIndex("changes") then session.changes = []
	if session.changes.len == 0 then
		repl.say(session, "warning", "  nothing to take back")
		return false
	end if
	step = session.changes.pop
	if step.kind == "batch" then
		// One answer is one change, so it goes back whole: the changes its facts made are
		// reversed in the order they were made, and the answer is said once rather than once
		// a fact. Reversing each one restores the array it changed, so a replacement inside
		// the answer puts the value it corrected back where that value stood.
		for index in range(step.steps.len - 1, 0, -1)
			undoStep(session, step.steps[index], true)
		end for
		repl.say(session, "added", "  took back " + repl.countText(step.steps.len, "fact") +
			" " + step.service + " answered")
		return true
	end if
	undoStep(session, step)
	return true
end function

undoStep = function(session, step, quiet=false)
	"Puts back what one recorded change did, saying what it put back unless the caller is saying the whole answer; a change a service's answer made also forgets that request."
	if step.hasIndex("attempt") then forgetAttempt(session, step.attempt)
	if step.kind == "replace" then
		session.facts[step.at] = step.held
		if not quiet then
			repl.say(session, "added", "  took back " + step.added.text +
				", putting " + step.held.text + " back")
		end if
		return
	end if
	if step.kind == "retract" then
		session.facts.insert(step.at, step.held)
		if not quiet then repl.say(session, "added", "  put " + step.held.text + " back")
		return
	end if
	session.facts.pop
	if not quiet then repl.say(session, "added", "  took back " + step.added.text)
end function

forgetAttempt = function(session, key)
	"Lets a request an undone change was answered with be made again, so the question it answered can ask the service once more."
	if key == null then return
	if not session.hasIndex("providerCalls") then return
	if session.providerCalls == null then return
	if session.providerCalls.hasIndex(key) then session.providerCalls.remove(key)
end function

// ── Retracting a fact ───────────────────────────────────────────────────────
// /undo reaches only the last change; /retract names the fact to take out, wherever it
// stands. It takes a fact rather than a pattern, since a variable would say which facts to
// look for rather than which one to remove, and it says what it took out so the line can
// be typed back in to put it there.

retractCommand = function(session, command, argument)
	"Takes the fact /retract names out of the session, which carries on either way."
	retract(session, argument)
	return false
end function

retract = function(session, argument)
	"Takes a stored fact out by name, saying which, or why it could not."
	text = session.triples.trimSpace(argument)
	if text == "" then
		repl.say(session, "warning", "  /retract needs a fact, as /retract has-gender(zed, male)")
		return false
	end if
	triple = session.triples.SpoTriple.parse(text)
	if triple isa error then
		repl.say(session, "warning", "  " + triple.message)
		return false
	end if
	if session.triples.hasUnknowns(triple) or session.triples.namesWindow(triple) then
		repl.say(session, "warning", "  /retract takes a fact, not a pattern: " + triple.text)
		return false
	end if
	at = null
	// range(0, -1) counts down here rather than being empty, so a session holding no facts
	// skips the search rather than asking for the first of them.
	if session.facts.len > 0 then
		for index in range(0, session.facts.len - 1)
			if session.facts[index].text == triple.text then
				at = index
				break
			end if
		end for
	end if
	if at == null then
		repl.say(session, "warning", "  no such fact: " + triple.text)
		return false
	end if
	removed = session.facts[at]
	session.facts.remove(at)
	noteChange(session, {"kind": "retract", "at": at, "held": removed})
	repl.say(session, "added", "  retracted " + removed.text)
	return true
end function

// ── Commands a question answers ─────────────────────────────────────────────
// A question puts two kinds of prompt - one for a value, and 'add it? [y/N]' for a fact with
// nothing left to fill in - and both honour the same two commands, because both are ways of
// changing what the session holds rather than of answering it. They are read here once, so
// the two prompts cannot drift into honouring different things: whatever one of them answers,
// the other answers, in the same words, with the same effect on the knowledge base.

questionCommand = function(session, line)
	"Says what a line typed at a question's prompt did: changedMark when it changed the knowledge base, unmovedMark when it was a command the session could not carry out, and null when it is not one of the commands a question answers."
	if line == "/undo" then
		if undo(session) then return changedMark
		return unmovedMark
	end if
	if line[:8] == "/retract" then
		if retract(session, line[8:]) then return changedMark
		return unmovedMark
	end if
	return null
end function

listFacts = function(session, command, argument)
	"Prints every fact the session holds, in the order search tries them."
	repl.say(session, "note", "  " + repl.countText(session.facts.len, "fact"))
	for known in session.facts
		session.io.say("    " + session.triples.paint(session.style, "fact", known.text))
	end for
	return false
end function

// ── Claims the session holds twice ─────────────────────────────────────────
// A fact is identified by what it says and how sure it is, so two answers that agree on the claim
// and disagree on the certainty are two facts, standing side by side and unremarked. That is what
// /conflicts is for: it groups the facts by the claim they make and prints the groups holding more
// than one.
//
// The test is sameClaimAt, the comparison claimFor makes with the certainty left out, and the
// grouping is triples.ms's, so the report and the prompt cannot read one claim two ways.
//
// The day a reading was answered on is not part of the grouping, since a re-answer on another day
// is the case claimFor already replaces. What is left is one claim at two certainties, or from two
// services, and a reader should know the session disagrees with itself before trusting either line.

conflictsCommand = function(session, command, argument)
	"Groups the facts the session holds by the claim they make, printing every claim held more than once and every question answered two ways."
	shared = []
	for claim in session.triples.groupBy(session.facts, ["predicate"],
			@session.triples.sameClaimAt)
		if claim.len > 1 then shared.push(claim)
	end for
	disputed = disputedGroups(session)
	if shared.len == 0 and disputed.len == 0 then
		repl.say(session, "note", "  every claim the session holds, it holds once")
		return false
	end if
	if shared.len > 0 then
		repl.say(session, "note", "  " + repl.countText(shared.len, "claim") +
			" the session holds more than once")
		for held in shared
			// The claim as it reads with no certainty and no service, then each reading of it as
			// it is held, in the order search tries them.
			claim = session.triples.SpoTriple.make(held[0].subject, held[0].predicate,
				held[0].object, held[0].at)
			session.io.say("    " + session.triples.paint(session.style, "fact", claim.text))
			for known in held
				session.io.say("      " + session.triples.paint(session.style, "fact", known.text))
			end for
		end for
	end if
	if disputed.len > 0 then
		repl.say(session, "note", "  " + repl.countText(disputed.len, "question") +
			" the session answers two ways")
		for held in disputed
			// The question the answers belong to, its object left open, then what each one says.
			question = session.triples.SpoTriple.make(held[0].subject, held[0].predicate,
				session.triples.Var.make("?"), held[0].at)
			session.io.say("    " + session.triples.paint(session.style, "fact", question.text))
			for known in held
				session.io.say("      " + session.triples.paint(session.style, "fact", known.text))
			end for
		end for
	end if
	return false
end function

// ── One question answered two ways ────────────────────────────────────────
// Two services can answer one question at one moment with different values. That is not a claim
// held twice - the objects differ, so certainty is not what is at stake and the report above
// cannot see it - and it is the reading a person has to judge, since a rule will use whichever
// fact it meets first. What makes two answers a disagreement rather than one answer with several
// values is contradicts in triples.ms: the same question at the same moment answered two ways,
// with a service's reading on one side.

disputedGroups = function(session)
	"Every question the session holds two answers for at one moment, each with the readings that answer it."
	answered = []
	for question in session.triples.groupBy(session.facts, ["subject", "predicate", "at"],
			@session.triples.sameMomentOf)
		if session.triples.contradictionIn(question, heldTypes(session)) then answered.push(question)
	end for
	return answered
end function

depthCommand = function(session, command, argument)
	"Says how deep the search goes, which --depth set before the loop started."
	repl.say(session, "note", "  searching to depth " + session.depth)
	return false
end function

// ── The two switches a run starts with ──────────────────────────────────────
// --verbose and --nlp are set before the loop starts, and a reader who wants them for a while
// rather than for a whole run asks here instead: each line sets the switch it names, and the
// answers after it read that way. A notebook has no flags to start with, so for its session
// these two lines are also the way in.
//
// A line may name the way it wants - /verbose on, /verbose off - and one that names neither
// switches what it finds. The word is why the two are not switches only: a cell of /verbose is
// run twice easily enough, and a switch run twice ends where it began, while the explicit word
// leaves the session where the first run put it. The name /help prints is "on|off" for the
// same reason - it says what words the line takes - and the command reads the word itself.

switchRequested = function(parameters, current)
	"The setting a command line asked for: 1 or 0 when it names one, and the other way when it names neither; null for a word that names neither."
	if parameters.len == 0 then return 1 - current
	word = parameters[0].lower
	if word == "on" then return 1
	if word == "off" then return 0
	return null
end function

verboseCommand = function(session, command, parameters)
	"Sets the proof tree before each answer: on, off, or the other way when the line names neither."
	wanted = switchRequested(parameters, session.verbose)
	if wanted == null then
		repl.say(session, "warning", "  /verbose takes on or off, or nothing to switch it; not " + parameters[0])
		return false
	end if
	session.verbose = wanted
	if wanted then
		repl.say(session, "note", "  verbose on: each answer comes after the tree that reaches it")
	else
		repl.say(session, "note", "  verbose off: an answer is the fact it proves")
	end if
	return false
end function

nlpCommand = function(session, command, parameters)
	"Sets how each answer is said: as a sentence, as the fact it is, or the other way when the line names neither."
	wanted = switchRequested(parameters, session.nlp)
	if wanted == null then
		repl.say(session, "warning", "  /nlp takes on or off, or nothing to switch it; not " + parameters[0])
		return false
	end if
	session.nlp = wanted
	if wanted then
		repl.say(session, "note", "  nlp on: an answer is said as a sentence")
	else
		repl.say(session, "note", "  nlp off: an answer is the fact it is")
	end if
	return false
end function

listRules = function(session, command, argument)
	"Prints every rule the session holds, in the order search tries them."
	repl.say(session, "note", "  " + repl.countText(session.rules.len, "rule"))
	for candidate in session.rules
		session.io.say("    " + session.triples.paint(session.style, "rule", candidate.text))
	end for
	return false
end function

mermaidCommand = function(session, command, parameters)
	"Prints the facts the session holds as a Mermaid flowchart, or writes the diagram to a file with its picture beside it."
	// The session's own field types are handed on, so a value the schema types stays on its
	// subject's label and only a text object becomes a node; a session with no schema draws
	// every object as a node, which is the reading the schema itself takes of an unknown name.
	// Its rules go with them for the one thing the facts cannot say: a relation a rule gives
	// both ways round is drawn without an arrow.
	if parameters.len == 0 then
		for line in mermaid.build(session.facts, heldTypes(session), session.rules)
			session.io.say(line)
		end for
		return false
	end if
	// A file named at the prompt is written, and the picture from the same diagram beside it:
	// the Mermaid text for a renderer, the SVG for a browser, neither of which needs one here.
	path = diagramPath(parameters[0])
	lines = mermaid.build(session.facts, heldTypes(session), session.rules)
	problem = repl.writeLines(path, lines)
	if problem isa error then
		repl.say(session, "warning", "  could not write " + path + ": " + problem.message)
		return false
	end if
	repl.say(session, "file", "  wrote " + repl.countText(lines.len, "line") + " to " + path)
	picture = picturePath(path)
	problem = repl.writeLines(picture, mermaid.svg(session.facts, heldTypes(session), session.rules))
	if problem isa error then
		repl.say(session, "warning", "  could not write " + picture + ": " + problem.message)
		return false
	end if
	repl.say(session, "file", "  drew " + picture)
	return false
end function

diagramPath = function(name)
	"A name typed at the prompt as the file to write: .mmd is added to one that has no extension, the way /save-facts adds .kb."
	if name == "" then return name
	if file.name(name).indexOf(".") == null then return name + ".mmd"
	return name
end function

picturePath = function(path)
	"The diagram's file as the picture beside it: the same name, with a .svg extension."
	if path.len > 4 and path[-4:] == ".mmd" then return path[:-4] + ".svg"
	return path + ".svg"
end function

// ── What the facts imply ────────────────────────────────────────────────────
// /forward runs the same rules the other way round: src/rete.ms derives what follows from
// everything the session holds, so the command prints a closure rather than answering one
// question. The network is kept between calls, which is what the structure is for, and it is
// held to the session's facts rather than to the facts it happened to be given.
//
// Holding it costs a comparison of claims: a fact the session no longer holds is retracted,
// and everything that stood on nothing else goes with it, while a fact that arrived since is
// added. So /retract, /undo, a corrected unique(...) value and a file loaded over the facts are
// all the same change to the chain - what left and what arrived - and none of them is a reason
// to build the network again. The rules are: a chain's nodes are a rule's conditions in the
// order it wrote them, so a rule added, replaced or loaded is a new network.

forwardCommand = function(session, command, parameters)
	"Prints the facts that follow from what the session holds, or the ones that follow for one predicate."
	wanted = null
	if parameters.len > 0 then
		wanted = parameters[0]
		problem = session.triples.predicateProblem(wanted)
		if problem != null then
			repl.say(session, "warning", "  " + problem + ": " + wanted)
			return false
		end if
	end if
	net = forwardNetwork(session)
	// A rule set that builds a new value on every pass runs until the network's own ceiling
	// stops it, and a session handed more facts than that stops there too. Saying so is what
	// keeps an incomplete closure from passing for a whole one.
	if net.halted then
		repl.say(session, "warning", "  the chain stopped at its ceiling of " +
			repl.countText(net.facts.len, "fact") + ", so this is not all of what follows")
	end if
	follows = []
	if wanted == null then
		for entry in net.derived
			follows.push(entry.fact)
		end for
	else
		follows = net.derivedOf(wanted)
	end if
	if follows.len == 0 then
		if wanted == null then
			repl.say(session, "note", "  nothing follows from what the session holds")
		else
			repl.say(session, "note", "  nothing follows for " + wanted)
		end if
		forwardLeftOut(session, net, wanted)
		return false
	end if
	if wanted == null then
		verb = " follow from the "
		if follows.len == 1 then verb = " follows from the "
		repl.say(session, "note", "  " + repl.countText(follows.len, "fact") + verb +
			str(session.facts.len) + " the session holds")
	else
		repl.say(session, "note", "  " + repl.countText(follows.len, "fact") + " for " + wanted)
	end if
	for known in follows
		session.io.say("    " + session.triples.paint(session.style, "fact", known.text))
	end for
	forwardLeftOut(session, net, wanted)
	return false
end function

forwardLeftOut = function(session, net, wanted)
	"Names the rules the chain could not run, and why, so a predicate with no facts here is not taken for one with no answer."
	named = []
	why = []
	for entry in net.skipped
		predicate = entry.rule.head.predicate
		if wanted != null and predicate != wanted then continue
		if named.indexOf(predicate) == null then named.push(predicate)
		// A body can be left out for more than one reason - an absence, or a fold - so the reason
		// the chain recorded is what is said, rather than one of them hard-coded here.
		if why.indexOf(entry.reason) == null then why.push(entry.reason)
	end for
	if named.len == 0 then return
	said = "  backward chaining still answers " + named.join(", ")
	if why.len > 0 then said = said + ": " + why.join("; ")
	repl.say(session, "note", said)
end function

forwardNetwork = function(session)
	"The session's forward chain: the one it has while its rules are still the ones that network was built from, held to the facts the session holds now; a new one when they are not."
	if session.hasIndex("network") == 0 then session.network = null
	if session.network == null or not forwardRulesFit(session) then
		session.network = session.rete.Rete.make(session.triples, session.rules)
		session.network.add(session.facts)
		session.forwardRules = []
		for rule in session.rules
			session.forwardRules.push(rule.text)
		end for
		return session.network
	end if
	// The facts are the change a chain can take: what left is retracted with what stood on it
	// and what arrived is added, so the closure follows the session without being built again.
	session.network.hold(session.facts)
	return session.network
end function

forwardRulesFit = function(session)
	"Says whether the network was built from the rules the session holds now, which is the one change a network cannot take."
	if session.hasIndex("forwardRules") == 0 then return false
	if session.forwardRules.len != session.rules.len then return false
	// range(0, -1) counts down rather than being empty, so an empty rule set is passed over.
	if session.forwardRules.len == 0 then return true
	for index in range(0, session.forwardRules.len - 1)
		if session.forwardRules[index] != session.rules[index].text then return false
	end for
	return true
end function

// ── Why an answer is as sure as it is ───────────────────────────────────────
// An answer a rule concludes carries the weakest confidence among the readings its body stood
// on, so that one reading is where the number came from: /why names it rather than leaving a
// reader to compare the readings the proof already lists. A fact the session holds is its own
// story - its confidence is the reading's - so there is nothing extra to say about it.
//
// The argument is the rest of the line rather than a declared parameter, since a fact is one
// word's worth of punctuation and three words' worth of text: is-grandparent-of(bill, ?g).

whyCommand = function(session, command, argument)
	"Names the readings an answer stands on and the weakest of them, which is the one that set its confidence."
	line = session.triples.trimSpace(argument)
	if line == "" then
		repl.say(session, "warning", "  /why needs a question, as /why is-uncle-of(bill, ?who)")
		return false
	end if
	triple = session.triples.SpoTriple.parse(line)
	if triple isa error then
		repl.say(session, "warning", "  " + triple.message)
		return false
	end if
	if refuseConstraint(session, triple) then return false
	// The line asks rather than stores, so it carries what a question may and no more: a '#'
	// would be a claim the line does not make, and answering as though it had would explain the
	// wrong thing. The moment and the certainty it names are part of what it asks.
	if session.triples.indexOfAnnotation(line) != null and not questionAnnotations(triple) then
		repl.say(session, "warning", "  refused: " + line +
			": /why takes a question, and a question carries no '#'")
		return false
	end if
	question = {"goal": triple}
	proofs = answersFor(session, question, session.facts)
	if proofs.len == 0 then
		repl.say(session, "missing", "  nothing answers " + line)
		return false
	end if
	for proof in proofs
		weakest = weakestReadings(session, proof)
		for answer in groundedFacts(session, question, proof)
			repl.say(session, "answer", "  " + session.triples.speak(answer, session.nlp))
			// A certain answer inherited nothing less, and a fact the session holds is the reading
			// itself, which its own line already names.
			if weakest.len == 0 or answer.confidence >= 100 then continue
			if weakest.len == 1 and weakest[0].text == answer.text then continue
			named = []
			for reading in weakest
				named.push(session.triples.speak(reading, session.nlp))
			end for
			repl.say(session, "note", "  weakest: " + named.join(", "))
		end for
	end for
	return false
end function

weakestReadings = function(session, proof)
	"The readings behind a proof that carry its own confidence, one line each: the ones the answer inherited it from."
	readings = readsFrom(session, proof)
	if readings.len == 0 then return []
	floor = 100
	for reading in readings
		if reading.confidence < floor then floor = reading.confidence
	end for
	found = []
	seen = {}
	for reading in readings
		if reading.confidence != floor then continue
		if seen.hasIndex(reading.text) then continue
		seen[reading.text] = 1
		found.push(reading)
	end for
	return found
end function

// ── A reading the session holds twice ──────────────────────────────────────
// A fact is identified by what it says and how sure it is, so one claim can sit in the session
// twice at two certainties. /conflicts reports that on request; an answer that stands on one of
// those readings says it where the number is read, since the percentage on the answer line is not
// the only one the session has for the claim behind it. The test is sameClaimAt - the one the
// report and claimFor use - so the prompt and /conflicts cannot differ over what one claim is.

doubledReadings = function(session, question, proof)
	"Every claim a proof's readings stand on that the session also holds at another certainty, with those other certainties as text."
	claims = []
	for reading in readsFromQuestion(session, question, proof)
		if heldIn(claims, reading, @session.triples.sameClaimAt) then continue
		claims.push(reading)
	end for
	found = []
	for claim in claims
		others = []
		for held in session.facts
			if held.confidence == claim.confidence then continue
			if not session.triples.sameClaimAt(held, claim) then continue
			certainty = str(held.confidence) + "%"
			if others.indexOf(certainty) == null then others.push(certainty)
		end for
		if others.len == 0 then continue
		// The claim without its annotations: the certainties are said beside it in numbers of
		// their own, and a service is not what was held twice.
		found.push({"claim": session.triples.SpoTriple.make(claim.subject, claim.predicate,
			claim.object, claim.at), "certainties": others})
	end for
	return found
end function

disputedReadings = function(session, question, proof)
	"Every reading behind a proof that the session answers another way at one moment, with those other answers."
	found = []
	// A proof can rest on several readings of one question - a rule's two conditions, or two
	// alternatives that agree - and the question is the same one, so it is named once.
	for moment in session.triples.groupBy(readsFromQuestion(session, question, proof),
			["subject", "predicate", "at"], @session.triples.sameMomentOf)
		reading = moment[0]
		others = []
		for held in session.facts
			if session.triples.contradicts(held, reading, heldTypes(session)) then others.push(held)
		end for
		if others.len > 0 then found.push({"reading": reading, "others": others})
	end for
	return found
end function

heldIn = function(facts, one, same)
	"Says whether these facts already hold one that `same` says is this one's: the same claim, or the same question at one moment."
	for known in facts
		if same(known, one) then return true
	end for
	return false
end function

// ── The components ───────────────────────────────────────────────────────────
// The three data files the session is made of, described the way the repl library builds its save and
// load commands from: what each is called, one of them for the messages, and the two calls that
// put it in a file and take it back out. Where each file is stays in session.paths, which the
// library moves after a save, so /save-facts with no name writes where it last went.

components = function()
	"The session's three data files, as the prompt library describes a component."
	return [
		{"name": "facts", "singular": "fact",
			"write": @factsLines, "read": @factsRead},
		{"name": "rules", "singular": "rule",
			"write": @rulesLines, "read": @rulesRead},
		// A schema is one, not many: the help reads "the schema to its file".
		{"name": "schema", "singular": "predicate", "possessive": "its",
			"write": @schemaLines, "read": @schemaRead},
	]
end function

componentPath = function(session, name)
	"A name typed at the prompt, as this session reads it: .kb added to a bare name, then found from the domain's folder."
	return session.knowledge.resolvePath(session.knowledge.withExtension(name))
end function

resolveComponent = function(session, path)
	"A path the session already holds, found the same way - but not a name, so nothing is added to it."
	return session.knowledge.resolvePath(path)
end function

// A component's write answers the lines a save writes, which may be none (an empty file is a
// thing a session can want), or a line of text saying why there is nothing to save at all; its
// read puts the file in place and answers what is held now, or an error. Between them they are
// the component's whole knowledge of its own format.

factsLines = function(session)
	"One facts-file line per fact the session holds."
	return session.knowledge.factsLines(session.facts)
end function

factsRead = function(session, path)
	"Replaces the session's facts with the file at path, answering them, or an error."
	// The types the session holds are handed to the reader, so a file that gives one pair
	// two values of a unique(...) field is refused here as it would be at the prompt.
	loaded = session.knowledge.loadFactsAt(session.triples, path, heldTypes(session))
	if loaded isa error then return loaded
	session.facts = loaded
	// What was loaded is the knowledge base now, so /undo no longer reaches back past it.
	session.changes = []
	return loaded
end function

rulesLines = function(session)
	"One rules-file line per rule the session holds - the domain's own, not the ones a service document brought."
	served = serviceRuleTexts(session)
	if served.len == 0 then return session.knowledge.rulesLines(session.rules)
	own = []
	for rule in session.rules
		if not served.hasIndex(rule.text) then own.push rule
	end for
	return session.knowledge.rulesLines(own)
end function

rulesRead = function(session, path)
	"Replaces the session's rules with the file at path, answering them, or an error."
	pieces = session.knowledge.loadRulesAt(session.triples, path)
	if pieces isa error then return pieces
	loaded = []
	for piece in pieces
		loaded.push(session.Rule.make(piece.head, piece.body))
	end for
	// The other half of the guard schemaRead makes, over the side that changed this time:
	// loading a rule the schema could not enforce would be the way around the check startup
	// makes, so the file is refused before it is held and the session keeps the rules it had.
	problem = unenforceable(session, heldTypes(session), loaded)
	if problem isa error then return problem
	// A service's rules are not the file's, so they stay beside whatever the file holds - unless the
	// file states the same rule, which is then the file's.
	texts = {}
	for rule in loaded
		texts[rule.text] = 1
	end for
	kept = {}
	for kv in serviceRuleTexts(session)
		if texts.hasIndex(kv.key) then continue
		loaded.push kv.value.rule
		kept[kv.key] = kv.value
	end for
	session.serviceRules = kept
	session.rules = loaded
	return loaded
end function

heldTypes = function(session)
	"The field types the session holds, or null for a session given no schema."
	if not session.hasIndex("types") then return null
	return session.types
end function

// ── The one check types and rules make of each other ────────────────────────
// A unique(...) field is enforced where a fact is added, so a predicate a rule concludes can
// never carry one: there is no place where a second value would be refused. That is a
// property of the pair, the schema together with the rules, and both can be replaced at the
// prompt - so every path that changes either asks this one question, and startup asks it of
// the two files it read. One function is what stops the four paths drifting into four
// slightly different answers, and it is where the reasoning lives for all of them.

unenforceable = function(session, types, ruleList)
	"Says whether a rule concludes a predicate the schema marks unique(...), as an error naming it, or null when the two agree."
	return session.knowledge.derivedUniques(types, ruleList)
end function

schemaLines = function(session)
	"One schema line per predicate the session types, or the reason there is nothing to save."
	// A session given no schema at all has nothing to save, which is not the same as a schema
	// with no predicates in it: the first says so in words, the second writes an empty file.
	if session.types == null then return "no schema to save"
	// The predicates a service document declared are the service's, and come back with it the next
	// time the services are read: saving them would copy a service's vocabulary into the domain's
	// own file, where it would outlive the document that meant it.
	served = serviceTypeNames(session)
	if served.len == 0 then return session.knowledge.schemaLines(session.types)
	own = {}
	for predicate in session.types.indexes
		if served.hasIndex(predicate) then continue
		own[predicate] = session.types[predicate]
	end for
	if own.len == 0 and session.hasIndex("typesFromServices") then return "no schema to save"
	return session.knowledge.schemaLines(own)
end function

// ── A service's own predicates ─────────────────────────────────────────────
// A service document may declare the predicates it answers with - `schema: {has-open-issue(text,
// text); has-issue-status(text, unique(text))}` - in the schema file's own form. They join the
// session's field types when the services are attached, so a fact the service answers is held to
// its types, a unique(...) field is one value per subject at one moment, and a list the service
// answers with is a list rather than a disagreement. The domain's own schema is the reader's and
// wins: a predicate it already declares keeps its line, and the first document (by file name) to
// declare a predicate is the one whose line stands. A line that could not be held - a name that is
// not one, a unique(...) on a predicate a rule concludes, a pair the held facts already fill twice -
// is left out and said, and costs that line, not the service.

// A document may also bring the rules that make its predicates answer the questions a reader asks -
// `rules: {has-open-issue(session, ?issue) => and(has-person(session, ?me), has-open-issue(?me,
// ?issue))}` - in the rules file's own form. They join the session's rules beside the domain's, are
// never saved into rules.kb, and a rule the domain already states is the domain's. A rule that does
// not read, or concludes a predicate the schema marks unique(...), is left out and said.

serviceRuleTexts = function(session)
	"The rules the session holds because a service document brought them: {rule text: {service, rule}}."
	if not session.hasIndex("serviceRules") then return {}
	return session.serviceRules
end function

adoptServiceRules = function(session, maps)
	"Adds the rules the service documents bring in their rules clauses to the session's rules, never one the session already holds. Answers the rules it left out, each with its reason."
	problems = []
	if not session.hasIndex("serviceRules") then session.serviceRules = {}
	held = {}
	for rule in session.rules
		held[rule.text] = 1
	end for
	for decl in maps
		if not (decl isa map) or not decl.hasIndex("rules") then continue
		service = "a service"
		if decl.hasIndex("service") then service = decl.service
		for line in decl.rules
			pieces = session.triples.parseRule(str(line))
			if pieces isa error then
				problems.push(service + ": " + pieces.message)
				continue
			end if
			added = session.Rule.make(pieces.head, pieces.body)
			problem = unenforceable(session, heldTypes(session), [added])
			if problem isa error then
				problems.push(service + ": " + problem.message)
				continue
			end if
			if held.hasIndex(added.text) then continue
			session.rules.push(added)
			held[added.text] = 1
			session.serviceRules[added.text] = {"service": service, "rule": added}
		end for
	end for
	return problems
end function

serviceTypeNames = function(session)
	"The predicates the session's types hold because a service document declared them, as a set: {predicate: service}."
	if not session.hasIndex("serviceTypes") then return {}
	return session.serviceTypes
end function

adoptServiceSchema = function(session, maps)
	"Adds the predicates the service documents declare in their schema clauses to the session's types, never over a line the domain's own schema holds. Answers the lines it left out, each with its reason."
	problems = []
	if not session.hasIndex("serviceTypes") then session.serviceTypes = {}
	for decl in maps
		if not (decl isa map) or not decl.hasIndex("schema") then continue
		service = "a service"
		if decl.hasIndex("service") then service = decl.service
		for line in decl.schema
			parsed = session.knowledge.parseSchemaEntry(str(line))
			if parsed isa error then
				problems.push(service + ": " + parsed.message)
				continue
			end if
			predicate = parsed.predicate
			one = {}
			one[predicate] = parsed.types
			problem = session.triples.predicateProblem(predicate)
			if problem != null then problem = err(problem + ": " + predicate)
			if problem == null then problem = unenforceable(session, one, session.rules)
			if problem == null then problem = session.knowledge.uniqueRepeats(one, session.facts)
			if problem isa error then
				problems.push(service + ": " + problem.message)
				continue
			end if
			if session.types == null then
				// A session given no schema gains one made only of what the services declared, and
				// still has nothing of its own to save.
				session.types = {}
				session.typesFromServices = 1
			end if
			if session.types.hasIndex(predicate) then continue
			session.types[predicate] = parsed.types
			session.serviceTypes[predicate] = service
		end for
	end for
	return problems
end function

schemaRead = function(session, path)
	"Replaces the session's field types with the file at path, answering them, or an error."
	loaded = session.knowledge.loadSchemaAt(path)
	if loaded isa error then return loaded
	// A schema names predicates, so its names are held to the shape before it is held: the
	// same check startup makes of the file it read.
	problem = session.schema.misnamed(session.triples, loaded)
	if problem isa error then return problem
	problem = unenforceable(session, loaded, session.rules)
	if problem isa error then return problem
	// A schema is about the facts already held as much as the ones to come: a pair this file
	// marks unique(...) may already be filled twice by what the session holds, which the file
	// itself cannot know, so it is refused rather than loaded into a knowledge base that
	// breaks it.
	problem = session.knowledge.uniqueRepeats(loaded, session.facts)
	if problem isa error then return problem
	// The services' predicates are not the file's, so a schema loaded from a file keeps them for
	// every predicate the file itself does not declare.
	served = serviceTypeNames(session)
	kept = {}
	for predicate in served.indexes
		if loaded.hasIndex(predicate) then continue
		loaded[predicate] = session.types[predicate]
		kept[predicate] = served[predicate]
	end for
	session.serviceTypes = kept
	session.types = loaded
	if session.hasIndex("typesFromServices") then session.remove "typesFromServices"
	return loaded
end function

// ── The session loop ─────────────────────────────────────────────────────────

prepare = function(session)
	"Fits the session out with what the prompt library asks for: how a line is read, its commands and components, and the paint it says them in."
	// Only changes the session makes can be taken back, never the knowledge base it
	// started from: /undo reads the list this starts empty.
	session.changes = []
	// /forward builds its network on first use and keeps it for the run; nothing has been
	// given to a network yet.
	session.network = null
	// A question sets the reason it asks, and the type the value takes, while it waits and puts
	// both back after; a host that draws the question away from the report above it reads them
	// there.
	session.askWhy = ""
	session.askType = null
	// The other question a session puts offers a fact it completed, and publishes itself the same
	// way: which offer it is, and the fact it would add.
	session.askKind = null
	session.askFact = null
	// What the library needs from this module: how to read a line that is not a command,
	// and the commands the session answers itself. The loop is the repl library's.
	session.fallback = @handleLine
	session.commands = commandTable()
	session.components = components()
	session.pathFor = @componentPath
	session.resolvePath = @resolveComponent
	session.paint = @paint
	// Registered rather than seeded: this is the program's own use of the call a session makes
	// while it is running, and it lands after the component commands the table was built from.
	// /depth comes last in /help for that reason; /mermaid is in the seeded table above, beside
	// the other commands that only read what the session holds.
	registered = repl.addCommand(session, {"name": "/depth",
		"note": "say how deep the search goes", "run": @depthCommand})
	return session
end function

run = function(session)
	"Reads lines until the user leaves, adding facts and rules and answering questions."
	// A host that reads its own lines - a notebook's cells - prepares the session and then
	// hands each line to its fallback, which is what this loop does once it has a line.
	prepare(session)
	repl.say(session, "note",
		"Type a fact, a question or a rule as 'head => conditions', or a value to see how it reads. /help lists the commands; /exit leaves.")
	repl.run(session)
end function

handleLine = function(session, line)
	"Does what one line asks: adds a fact, asks a question or a body, adds a rule, or says how a value or a constraint reads."
	if line.indexOf("=>") != null then
		addRule(session, line)
		return
	end if
	// A line that is only a grouping - and(...), or(...), not(...) - is a body rather than a fact:
	// it is read the way a rule's body is and asked as a one-off rule with no head, so
	// and(has-location(session, ?loc), has-latitude(?loc, ?lat)) joins the two facts the way a rule
	// would, without being stored as one. It names one hour for the whole body where a goal would
	// carry it (and(...) @ 2026-11-22 18:30), so the day's other readings are not answers.
	body = session.triples.parseBodyLine(line, line)
	if body isa error then
		repl.say(session, "warning", "  " + body.message)
		return
	end if
	if body != null then
		askBody(session, body.conditions, body.moment, line)
		return
	end if
	// A line in square brackets is a span and not a value: the two dates it lies between, read
	// into a TimeSpan, and said back with the type it came back as. A span keeps no text of its
	// own, so the answer names the kind and shows the ends it kept, which is how a value the
	// prompt read is told apart from the text that arrived on the line.
	span = spanOfLine(session, line)
	if span != null then
		repl.say(session, "answer", "  TimeSpan " + span.str + " [" + span.start.str + ", " + span.finish.str + "]")
		return
	end if
	// A line that reads as a date, a time or a datetime is read before it is taken as text, so
	// the short shapes the reader takes come back in the one full shape, and the type is shown
	// the way a span's is. Only a line the reader refuses is said back as the text it was.
	when = momentOfLine(session, line)
	if when != null then
		repl.say(session, "answer", "  DateTime " + when.str)
		return
	end if
	// A line with no call and no pipe in it is one term, and it is said back the way a fact
	// would write it. The prompt is also where a value is checked before it goes into a fact,
	// so a quoted "Dallas, TX" comes back with the quotes it needs and 1e3 comes back as 1000.
	term = loneTerm(session, line)
	if term != null then
		repl.say(session, "answer", "  " + session.triples.termText(term))
		return
	end if
	// A line that is only a call working out a number is a value, not a fact to store. add(3, 5)
	// reads nothing but the numbers it is given, so it is answered where it is typed rather than
	// refused for reading the clock it never reads; the same goes for the other three and for
	// round. A call still holding a variable, or dividing by zero, has no value to give and says so
	// rather than being stored, and one that reads a moment still needs a question to carry it.
	call = session.triples.clocklessCallOf(line)
	if call != null then
		worked = session.triples.evaluate(call, {})
		if worked == null then
			repl.say(session, "warning", "  " + session.triples.trimSpace(line) +
				": a call is answered rather than stored, and this one has no value to give")
			return
		end if
		repl.say(session, "answer", "  " + session.triples.termText(worked.value))
		return
	end if
	// A fold is a value a body names, and only an 'equal' gives it somewhere to go: a line that is
	// one alone is neither a fact to keep nor a question to ask.
	typed = session.triples.trimSpace(line)
	if session.triples.startsFold(typed) then
		repl.say(session, "warning", "  refused: " + typed +
			": a fold stands in an 'equal', as in equal(?n, count(<body>))")
		return
	end if
	triple = session.triples.SpoTriple.parse(line)
	if triple isa error then
		repl.say(session, "warning", "  " + triple.message)
		return
	end if
	// A question and a constraint are both lines that read rather than store. A question may
	// name what it wants - '@', a moment or a variable to hold one; '~', a certainty, a variable
	// for one, or a window it asks to have named - since that is part of what it asks; '#' is a
	// stored fact's own, and a constraint takes no annotation at all, so those are still refused
	// rather than answered with the annotation dropped.
	asks = not session.triples.isConstraint(triple.predicate) and
		(session.triples.hasUnknowns(triple) or session.triples.namesWindow(triple))
	if (asks or session.triples.isConstraint(triple.predicate)) and
		session.triples.indexOfAnnotation(line) != null then
		asked = asks and (triple.at != null or triple.confidenceStated) and
			questionAnnotations(triple)
		if not asked then
			repl.say(session, "warning", "  refused: " + session.triples.trimSpace(line) +
				": a question takes an '@' and a '~', and a constraint takes none")
			return
		end if
	end if
	// A constraint's name is a shape, not a predicate: a line with a value in every field is
	// checked and said true or false, and one that still holds a variable is refused before it
	// is searched, since a constraint is worked out in a rule body. addFact refuses one before
	// it is stored.
	if session.triples.isConstraint(triple.predicate) then
		checkConstraint(session, triple)
		return
	end if
	if asks then
		// A question is held against the schema too, so a field already given as a value
		// that could never be stored is refused before the search starts, rather than
		// after the reader has filled in the question's own variable for nothing.
		if not fitsSchema(session, triple) then return
		askGoal(session, triple)
	else
		addFact(session, triple)
	end if
end function

questionAnnotations = function(triple)
	"Says whether a line asking a question carries annotations a question may: its moment in '@' and the certainty it wants in '~', and nothing a stored fact says about itself."
	// A question names the moment and the certainty it wants, since both are part of what it asks;
	// '#' is a stored fact's own, and a line that asks answers for no claim of its own, so one
	// carrying it is refused rather than answered with the annotation dropped.
	return triple.source == null
end function

spanOfLine = function(session, line)
	"The TimeSpan a bracketed line reads as, or null when the line is not one the span reader takes."
	// A session given no schema is given no date classes either, and a bracketed line is then
	// just text to it, the way it was before there was a span to read.
	if not session.hasIndex("schema") then return null
	text = session.triples.trimSpace(line)
	if text.len < 2 or text[0] != "[" then return null
	span = session.schema.TimeSpan.receive(text)
	if span isa error then return null
	return span
end function

momentOfLine = function(session, line)
	"The DateTime a line reads as, or null when the line is not one the date reader takes."
	// A session given no schema is given no date class either, and a date-shaped line is then
	// just text to it, the way it was before a DateTime could be read at the prompt.
	if not session.hasIndex("schema") then return null
	text = session.triples.trimSpace(line)
	when = session.schema.DateTime.receive(text)
	if when isa error then return null
	return when
end function

loneTerm = function(session, line)
	"The one term a line is, or null when the line is not one: a term is not a call and holds no pipe."
	text = session.triples.trimSpace(line)
	if text == "" then return null
	if text.indexOf("(") != null then return null
	if text.indexOf("|") != null then return null
	// An open quote is not a value, and the reader below is the one that says why.
	if not session.triples.balancedQuotes(text) then return null
	return session.triples.termOf(text)
end function

checkConstraint = function(session, triple)
	"Says how a constraint typed at the prompt stands: a line with a value in every field is checked and said true or false, and one that still holds a variable is refused, since a constraint is worked out in a rule body."
	if session.triples.hasUnknowns(triple) then
		refuseConstraint(session, triple)
		return
	end if
	holds = session.triples.settledHolds(session.triples.constraintFrom(triple))
	repl.say(session, "answer", "  " + holdsWord(holds))
end function

holdsWord = function(holds)
	"A check's answer in the words a fact is written with, since the schema knows true and false and not MiniScript's 1 and 0."
	if holds then return "true"
	return "false"
end function

addFact = function(session, triple)
	"Adds a fact to the session's knowledge base, and says which one; nothing is added twice, a unique(...) field's value is replaced rather than refused, and a variable keeps the one unit it already has."
	if refuseConstraint(session, triple) then return false
	if refuseClock(session, triple) then return false
	// A stored fact's certainty is a number: a variable or a range is something a question asks
	// with, so a line holding one is a question rather than a fact to keep.
	if not (triple.confidence isa number) then
		repl.say(session, "warning", "  refused: " + triple.text +
			": a stored fact's certainty is a number from 0% to 100%")
		return false
	end if
	if not fitsSchema(session, triple) then return false
	// Nothing converts one unit into another, so a second unit for a variable the session already
	// spells another way is refused rather than left for a rule to compare two scales.
	clash = session.knowledge.unitClash(session.triples, session.facts, triple)
	if clash != null then
		repl.say(session, "warning", "  " + triple.text + " is a second unit for " +
			session.triples.termText(triple.subject) + ": the session holds " + clash.text)
		return false
	end if
	if alreadyKnown(session, triple) then
		repl.say(session, "note", "  already known: " + triple.text)
		return false
	end if
	// An answer saying what a held line says is held by the day it was read: a later day makes the
	// held line the stale one, so it goes, and two readings of one day are decided by certainty.
	// A typed fact is the person's own, so an answer no surer than it leaves it alone.
	if triple.source != null then
		claimed = claimFor(session, triple)
		if claimed != null then
			if claimed.held.source == null then
				if claimed.held.confidence >= triple.confidence then
					repl.say(session, "note", "  already known: " + claimed.held.text)
					return false
				end if
			else
				if not laterReading(claimed.held, triple) and
					refuseLessCertain(session, claimed.held, triple) then return false
				return replaceFact(session, triple, claimed)
			end if
		end if
	end if
	taken = takenFact(session, triple)
	if taken != null then
		// A correction has to be at least as certain as what it corrects.
		if refuseLessCertain(session, taken.held, triple) then return false
		return replaceFact(session, triple, taken)
	end if
	session.facts.push(triple)
	noteChange(session, {"kind": "add", "added": triple})
	repl.say(session, "added", "  added " + triple.text)
	sayArrival(session, triple)
	return true
end function

// ── What a fact that just arrived disagrees with ────────────────────────────
// /conflicts answers the question when it is asked, and an answer's line names the readings it
// passed over. Neither is where a person is when the second reading lands, so the arrival says it
// too: a fact that answers a question the session already answers differently, and a reading that
// arrives below the one that answers - which would otherwise sit in the session and never be used,
// since only the most certain reading of a claim answers.
//
// The tests are the report's own - contradicts for the disagreement, sameClaimAt for the reading
// that will not answer - so the prompt cannot call one pair a disagreement and /conflicts another.
// A service's answer comes through here too, since its facts are added the way a typed one is.

sayArrival = function(session, triple)
	"Says what a fact that has just been added answers differently, or that the surer reading of its claim already answers and leaves this one unused."
	surer = null
	others = []
	text = triple.text
	for held in session.facts
		// A held fact of another predicate or subject is neither the same claim nor a disagreement.
		if session.triples.apart(held, triple) then continue
		if held.text == text then continue
		// One consequence per held fact, so the pass is one: the same claim at another certainty
		// is no disagreement but a silence - only the surer reading answers - and a different
		// object of one question, at one moment, is the disagreement itself.
		if session.triples.sameClaimAt(held, triple) then
			if held.confidence > triple.confidence then
				if surer == null then
					surer = held
				else if held.confidence > surer.confidence then
					surer = held
				end if
			end if
			continue
		end if
		if session.triples.contradicts(held, triple, heldTypes(session)) then others.push(held)
	end for
	if surer != null then
		repl.say(session, "note", "  " + triple.text + " does not answer: " + surer.text +
			" is the surer reading of it")
		return
	end if
	for other in others
		repl.say(session, "warning", "  " + triple.text +
			" answers that question another way: the session holds " + other.text)
	end for
end function

// A unique(...) field takes one value, so a second one is a correction rather than a second
// fact: has-gender(zed, male) and then has-gender(zed, female) leaves one gender, and the new
// one stands where the old one stood, since search tries facts in the order they are held. What
// the two are sure of decides it: equal or greater certainty corrects, and a guess among two
// readings does not take the place of the surer one.

replaceFact = function(session, triple, taken)
	"Puts a fact where the one a unique(...) field already had stood, so the value is corrected rather than duplicated."
	session.facts[taken.at] = triple
	noteChange(session, {"kind": "replace", "at": taken.at, "held": taken.held, "added": triple})
	repl.say(session, "added", "  replaced " + taken.held.text + " with " + triple.text)
	return true
end function

refuseConstraint = function(session, triple)
	"Says a constraint's name is not a predicate a line stores or asks about, and whether it was one."
	if not session.triples.isConstraint(triple.predicate) then return false
	repl.say(session, "warning", "  refused: " + triple.text +
		": the predicate is a constraint, checked in a rule body rather than stored or asked")
	return true
end function

refuseClock = function(session, triple)
	"Says a call's name is not a predicate a line stores, and whether it was one: the time is asked for rather than kept, since it changes."
	if not session.triples.isCallName(triple.predicate) then return false
	repl.say(session, "warning", "  refused: " + triple.text + ": " + triple.predicate +
		" reads the clock, so it is not a fact a session holds - a question names it in '@'")
	return true
end function

fitsSchema = function(session, triple)
	"Says whether a typed fact or question matches the schema, saying what it misses when it does not."
	if not session.hasIndex("types") then return true
	if session.types == null then return true
	problem = session.schema.misfit(session.types, triple)
	if problem == null then return true
	repl.say(session, "warning", "  refused: " + triple.text + ": " + problem)
	return false
end function

takenFact = function(session, triple)
	"The fact this one would take the place of, as {at, held, message}, or null when the pair is free or the schema says nothing."
	if not session.hasIndex("types") then return null
	if session.types == null then return null
	return session.schema.uniqueTaken(session.types, session.facts, triple)
end function

alreadyKnown = function(session, triple)
	"Says whether the session already holds this fact."
	// The text is built once for this fact, and for a held one only when its predicate and subject
	// could make it the same fact: see triples.apart.
	text = triple.text
	for known in session.facts
		if session.triples.apart(known, triple) then continue
		if known.text == text then return true
	end for
	return false
end function

claimFor = function(session, triple)
	"The held fact that makes the same claim as this one, whatever service, day or certainty it came from, as {at, held}, or null when the session holds no such claim."
	text = triple.text
	for index in session.facts.indexes
		held = session.facts[index]
		if session.triples.apart(held, triple) then continue
		if held.text == text then continue
		// The certainty is left out on purpose: the day the answer was read decides the
		// replacement, and the certainty decides between two readings of one day.
		if session.triples.sameClaimAt(held, triple) then return {"at": index, "held": held}
	end for
	return null
end function

laterReading = function(held, triple)
	"Says whether a reading was answered on a later day than the one it would replace, which is what makes the held line the stale one."
	if held.fetched == null or triple.fetched == null then return false
	return triple.fetched > held.fetched
end function

refuseLessCertain = function(session, held, triple)
	"Refuses an answer less certain than the line it would replace, saying which line was kept, and says whether it refused it."
	if triple.confidence >= held.confidence then return false
	repl.say(session, "warning", "  kept " + held.text + ": " + triple.text + " is less certain")
	return true
end function

addRule = function(session, line)
	"Adds the rule a line spells out, or says why the line is not one."
	pieces = session.triples.parseRule(line)
	if pieces isa error then
		repl.say(session, "warning", "  " + pieces.message)
		return
	end if
	added = session.Rule.make(pieces.head, pieces.body)
	// A typed rule is the third way to introduce one, and the same hole as /load-rules: a head
	// the schema marks unique(...) leaves the check with nowhere to run, so the line is
	// refused rather than added.
	problem = unenforceable(session, heldTypes(session), [added])
	if problem isa error then
		repl.say(session, "warning", "  refused: " + added.text + ": " + problem.message)
		return
	end if
	session.rules.push(added)
	repl.say(session, "added", "  added rule " + added.text)
end function

askGoal = function(session, goal)
	"Answers a question, asking for the variables that would complete a missing fact."
	askQuestion(session, {"goal": goal, "conditions": [goal], "text": goal.text})
end function

askBody = function(session, conditions, moment, line)
	"Answers a line that is only a grouping, as a one-off rule with no head: the conditions are proved the way a rule's body is, and the answer is the fact each of them settled. A moment named for the line is the hour the whole body is read at."
	askQuestion(session, {"goal": null, "conditions": session.triples.bodyAt(conditions, moment),
		"text": session.triples.trimSpace(line)})
end function

placeClocks = function(session)
	"The clock facts a question reads: where the machine is, and how far its clock and each known place's stand from UTC - the offsets a service answered with today, so no zone rules live here."
	place = null
	machine = null
	places = {}
	// An offset is a reading rather than a rule, and a place may have moved its clocks twice a
	// year since: an answer from an earlier day is not one to move a clock by, so it is left out
	// and the place has no clock at all until a service is asked again - the honest no, where
	// yesterday's offset would have been a wrong clock. A typed fact has no day and stands.
	for fact in session.facts
		if fact.subject == "session" and fact.predicate == "has-location" and fact.object isa string then
			place = fact.object
		else if fact.predicate == "has-utc-offset" and fact.object isa number and
				session.triples.freshToday(fact) then
			if fact.subject == "session" then
				machine = fact.object
			else if fact.subject isa string then
				places[fact.subject] = fact.object
			end if
		end if
	end for
	// The machine is at the place it says it is at, so how far that place's clock stands from UTC
	// is how far the machine's does: the zone a forecast answered with is the machine's own when
	// the session is there, and the offset another place needs to be read against.
	if machine == null and place != null and places.hasIndex(place) != 0 then
		machine = places[place]
	end if
	session.triples.sessionPlace = place
	session.triples.machineOffset = machine
	session.triples.placeOffsets = places
end function

askQuestion = function(session, question)
	"Answers a question - a goal, or a body with no head - asking for the variables that would complete a missing fact."
	// The clock is read once for the whole question: every condition of it and every fact it
	// tries then measure against one moment, so two answers cannot come from two different nows.
	session.triples.beginQuestion()
	printed = null
	shape = null
	// What has been given for this question already, by the label the report shows each
	// variable under: the question comes round again, and nothing is asked for twice.
	given = {}
	// A reading a service gave on an earlier day stands only until the world has had a day to
	// change: the question is answered from today's readings first, and what yesterday's say is
	// asked of the service again, so the answer is not yesterday's weather. A reading nothing
	// can fetch again still answers - the alternative would be asking the reader for a fact the
	// session holds - so the fresh readings are tried once and then the rest.
	reused = 0
	while true
		due = staleFacts(session)
		facts = session.facts
		// What the session knows about clocks grows as services answer, so it is read again on
		// each pass rather than once before the first.
		placeClocks(session)
		if due.len > 0 and not reused then facts = freshFacts(session)
		proofs = answersFor(session, question, facts)
		if proofs.len > 0 then
			if reused then announceStale(session, question, proofs, due)
			showAnswers(session, question, proofs)
			return
		end if
		// One walk over the question feeds both the report and the prompt, so the variables
		// asked about are the ones the report showed - with the values given so far in
		// them, and without the facts the session can already prove, which need nothing.
		options = needsOf(session, question, facts)
		if due.len > 0 and not reused then
			if provideMissing(session, options) then continue
			// Nothing could fetch a newer reading, so what the session holds answers after all -
			// and the answer is asked afterwards which readings it stands on, rather than the
			// gap, which a derivation the answer never took may have been the one to fill.
			reused = 1
			continue
		end if
		// A fact a declared service can answer is asked of the service before it is asked of
		// the reader: the report and the prompt are for what no service supplies. What the
		// service says is added as facts, so the question comes round again and is answered
		// the way any other fact answers it.
		if provideMissing(session, options) then continue
		shown = withoutHeld(session, withGiven(session, options, question, given))
		report = session.triples.reportLines(shown, session.style)
		// The report changes as facts are added and as values are given, so it is
		// repeated only when it has something new to say.
		if report.join("\n") != printed then
			// A report is not a refusal, and a host that marks a cell failed on a warning - a
			// notebook does - has to tell the two apart: what would answer the question is
			// said in its own role, which the palette colours like a warning and a host
			// with no entry for it prints plain.
			repl.say(session, "missing", "  no solution found at depth " + session.depth)
			for line in report
				session.io.say(line)
			end for
			// A different shape labels its variables differently, so what was given
			// before no longer names anything in it.
			whole = session.triples.reportLines(options, session.style).join("\n")
			if shape != null and whole != shape then given = {}
			shape = whole
			printed = report.join("\n")
		end if
		// Taking a fact back changes the knowledge base as much as adding one does, so
		// that round starts over too.
		if fillMissing(session, shown, question, given) == "stopped" then return
	end while
end function

// ── What a claim held twice counts as ──────────────────────────────────────
// The session keeps every reading of a claim - that is what /facts lists, what /conflicts reports
// and what an answer's "also held" line names - but a claim answers only once, at its most certain
// reading: the line a file put first, or the order two services replied in, must not decide how
// sure an answer is. A tie at the top keeps every reading, since two services at one certainty are
// two sources and neither is surer. The readings below the top stay held and stay reportable; they
// simply do not answer.
//
// The comparison is sameClaimAt, the one claimFor and /conflicts use, so the prompt, the report and
// the replacement rule cannot disagree about what one claim is. The preference sits at the
// session's edge rather than inside proveGoals: the solver is handed the facts a question may use,
// so it stays a plain engine over the list it was given, and the pass costs one per question
// instead of one per goal.

certainReadings = function(session, facts)
	"The facts a question may answer from: every reading no surer reading of the same claim stands above."
	kept = []
	for claim in session.triples.groupBy(facts, ["subject", "predicate", "object", "at"],
			@session.triples.sameClaimAt)
		// A tie at the top keeps every reading: two services at one certainty are two sources, and
		// neither is surer than the other.
		surest = 0
		for fact in claim
			if fact.confidence > surest then surest = fact.confidence
		end for
		for fact in claim
			if fact.confidence == surest then kept.push(fact)
		end for
	end for
	return kept
end function

answersFor = function(session, question, facts)
	"Every proof of the question: its goal's answers, or the ways its body holds when it has no head, over the readings a claim may answer with."
	facts = certainReadings(session, facts)
	if question.goal != null then
		return session.triples.proveGoals(question.goal, facts, session.rules, session.depth)
	end if
	return session.triples.proveConditions(question.conditions, facts, session.rules, session.depth, null)
end function

needsOf = function(session, question, facts)
	"Every way the question could still be answered: a goal's needs, or a body's, over the readings a claim may answer with."
	facts = certainReadings(session, facts)
	if question.goal != null then
		return session.triples.needsFor(question.goal, facts, session.rules, session.depth)
	end if
	return session.triples.needsConditions(question.conditions, facts, session.rules, session.depth)
end function

showAnswers = function(session, question, proofs)
	"Prints each answer the way its proof tree calls it: the tree first when the session is verbose, then the result it reaches. A question with a head answers with its one fact; a body with none answers with the fact each of its conditions settled."
	// A body's ways through can ground the same fact twice - or(...) alternatives that agree,
	// or a condition written twice - so a fact is said once, whichever proof got there first.
	// The trees above are each proof's own, since two ways to a fact are two arguments for it.
	seen = {}
	saidClaims = []
	saidQuestions = []
	saidTrue = 0
	window = namedWindowLine(session, question, proofs)
	for proof in proofs
		// --verbose gives the steps before the answer they arrive at, so a run reads in the
		// order the reasoning went, and the tree is said the same way the answer will be:
		// --nlp on, facts and rules alike read as sentences.
		if session.verbose then
			for line in treeLines(session, question, proof)
				session.io.say(line)
			end for
		end if
		grounded = groundedFacts(session, question, proof)
		// A body of nothing but constraints and negations settles no fact, and holding is the
		// whole of what it says: true, in the words a constraint line is answered with.
		if grounded.len == 0 then
			if not saidTrue then
				saidTrue = 1
				repl.say(session, "answer", "  true")
			end if
			continue
		end if
		// --nlp says the answer in words rather than showing it as a fact: a predicate's dashes
		// are the spaces of the sentence it reads as. The report, /facts and the fact form the
		// session prints without the flag stay as they are, since each of them is something to
		// write back or read as data.
		for answer in grounded
			if seen.hasIndex(answer.text) then continue
			seen[answer.text] = 1
			repl.say(session, "answer", "  " + session.triples.speak(answer, session.nlp))
			// --min-confidence does not hide the answer: it says in words what the percentage at
			// the end of the line says quietly, since a guess read past is a guess believed.
			if belowFloor(session, answer.confidence) then
				repl.say(session, "note", "  answered at " + answer.confidence + "%, below the " +
					session.minConfidence + "% floor")
			end if
		end for
		// The percentage an answer carries is not the only one the session holds for the claim it
		// stands on: one line per such claim, once per question however many answers stand on it.
		for doubled in doubledReadings(session, question, proof)
			if heldIn(saidClaims, doubled.claim, @session.triples.sameClaimAt) then continue
			saidClaims.push(doubled.claim)
			repl.say(session, "note", "  also held at " + doubled.certainties.join(" and ") + ": " +
				session.triples.speak(doubled.claim, session.nlp))
		end for
		// The same question at one moment answered two ways: the value the answer passes over is
		// worth a line, and one line per question however many answers stand on it.
		for disputed in disputedReadings(session, question, proof)
			if heldIn(saidQuestions, disputed.reading, @session.triples.sameMomentOf) then continue
			saidQuestions.push(disputed.reading)
			for other in disputed.others
				repl.say(session, "note", "  also held: " + session.triples.speak(other, session.nlp))
			end for
		end for
	end for
	// A window is one fact about the whole answer, not one about each line, so it is said once
	// beneath them: repeating it on every answer would hide the certainty each reading holds.
	if window != null then repl.say(session, "note", "  " + window)
end function

namedWindowLine = function(session, question, proofs)
	"The window a question named, with the ends it left free and the certainty its answers span, or null when it named none."
	if question.goal == null or proofs.len == 0 then return null
	asked = question.goal.confidence
	if not (asked isa session.triples.ConfidenceSpan) then return null
	low = null
	high = null
	for proof in proofs
		if not (proof.confidence isa number) then continue
		if low == null or proof.confidence < low then low = proof.confidence
		if high == null or proof.confidence > high then high = proof.confidence
	end for
	if low == null then return null
	said = []
	if asked.low isa session.triples.Var then
		said.push(asked.low.text + " = " + session.triples.confidenceText(low))
	end if
	if asked.high isa session.triples.Var then
		said.push(asked.high.text + " = " + session.triples.confidenceText(high))
	end if
	if said.len == 0 then return null
	return "the window it asked for: " + said.join(", ")
end function

belowFloor = function(session, confidence)
	"Says whether an answer is less certain than the floor a run was given, so it is said as a guess too."
	// A host's session need not carry the field, and a map says Key Not Found for a name it does
	// not hold rather than answering null, so it is asked for before it is read.
	if not session.hasIndex("minConfidence") then return false
	if session.minConfidence == null or session.minConfidence <= 0 then return false
	return confidence < session.minConfidence
end function

groundedFacts = function(session, question, proof)
	"The facts one proof settled: the goal's answer, or every condition a body's proof grounded."
	if question.goal != null then
		return [session.triples.answerTriple(question.goal, proof.binds, proof.at, proof.confidence,
			proof.source, proof.fetched)]
	end if
	found = []
	for answer in proof.proofs
		found.push session.triples.answerTriple(answer.goal, answer.binds, answer.at, answer.confidence,
			answer.source, answer.fetched)
	end for
	return found
end function

treeLines = function(session, question, proof)
	"The proof tree for one proof: a goal's own tree, or the tree behind each condition a body settled."
	if question.goal != null then return session.triples.proofLines(proof, "  ", session.nlp)
	lines = []
	for answer in proof.proofs
		lines = lines + session.triples.proofLines(answer, "  ", session.nlp)
	end for
	return lines
end function

withGiven = function(session, options, question, given)
	"The options as they read with the values given so far put in, so the report and the question agree."
	if given.len == 0 then return options
	// A body with no head has no answer variable to keep for the search, so every variable it
	// names is one a value given may stand in.
	goalVars = {}
	if question.goal != null then goalVars = nameSet(session, question.goal)
	labels = session.triples.reportLabels(options)
	answers = []
	for option in options
		needs = []
		for need in option.needs
			// The question's own variables stay as they are: they are what the search is
			// solving for, and naming one would be asserting the answer.
			values = {}
			for variable in session.triples.unboundVars(need.triple)
				if goalVars.hasIndex(variable.name) == 0 and given.hasIndex(labels[variable.name]) then
					values[variable.name] = given[labels[variable.name]]
				end if
			end for
			needs.push({"triple": session.triples.substitute(need.triple, values),
				"settled": need.settled})
		end for
		answers.push({"rule": option.rule, "needs": needs})
	end for
	return answers
end function

withoutHeld = function(session, options)
	"The options without the facts the session can already prove, which need nothing from the reader."
	remaining = []
	for option in options
		needs = []
		for need in option.needs
			held = not session.triples.hasUnknowns(need.triple) and proved(session, need.triple)
			if not held then needs.push(need)
		end for
		// A rule with nothing left to add is no longer a way to answer.
		if needs.len > 0 then remaining.push({"rule": option.rule, "needs": needs})
	end for
	// A report with nothing in it is not a report, so the alternatives are kept as they
	// were rather than emptied.
	if remaining.len == 0 then return options
	return remaining
end function

proved = function(session, triple)
	"Says whether the session can already prove this fact."
	return session.triples.proveGoals(triple, session.facts, session.rules, session.depth).len > 0
end function

staleFacts = function(session)
	"Every fact a service answered on an earlier day: a reading is due again once the world has had a day to change."
	today = session.triples.dayText(session.triples.dayToday())
	due = []
	for fact in session.facts
		if fact.source == null then continue
		if fact.fetched != today then due.push(fact)
	end for
	return due
end function

freshFacts = function(session)
	"The facts the session holds that are not readings from an earlier day, which a question is answered from before anything older."
	today = session.triples.dayText(session.triples.dayToday())
	fresh = []
	for fact in session.facts
		if fact.source != null and fact.fetched != today then continue
		fresh.push(fact)
	end for
	return fresh
end function

readsFrom = function(session, proof)
	"The facts a proof's derivations rest on, as the triples they were, so a reading the answer stands on can be told from one it never used."
	used = []
	collectReadings(session, proof.goal, proof.binds, proof.at, proof.confidence, proof.source,
		proof.fetched, proof.reasons, used)
	return used
end function

collectReadings = function(session, goal, binds, at, confidence, source, fetched, reasons, used)
	"Appends the facts behind each derivation: a fact match is the goal it settled, and a rule's body is walked the same way."
	for reason in reasons
		if reason.rule == null then
			used.push(session.triples.answerTriple(goal, binds, at, confidence, source, fetched))
		else
			for condition in reason.conditions
				collectReadings(session, condition.goal, condition.binds, condition.at,
					condition.confidence, condition.source, condition.fetched, condition.reasons, used)
			end for
		end if
	end for
end function

readsFromQuestion = function(session, question, proof)
	"The facts one proof's derivations rest on, whichever shape the proof has: a goal's tree, or the tree behind each condition a body settled."
	if question.goal != null then return readsFrom(session, proof)
	used = []
	for answer in proof.proofs
		collectReadings(session, answer.goal, answer.binds, answer.at, answer.confidence,
			answer.source, answer.fetched, answer.reasons, used)
	end for
	return used
end function

announceStale = function(session, question, proofs, due)
	"Says which earlier readings the answers stand on, each once, with the line a facts file would hold - and says nothing about a reading the question never needed."
	said = {}
	for proof in proofs
		for used in readsFromQuestion(session, question, proof)
			for stale in due
				if not session.triples.sameClaim(used, stale) then continue
				if said.hasIndex(stale.text) then continue
				said[stale.text] = 1
				if stale.fetched == null then
					repl.say(session, "note", "  from an earlier reading: " + stale.text)
				else
					repl.say(session, "note", "  from an earlier reading, fetched " +
						stale.fetched + ": " + stale.text)
				end if
			end for
		end for
	end for
end function

staleOf = function(session, triple)
	"The reading from an earlier day that proves this fact on its own, or null: a bound fact a service answered yesterday is asked for again rather than answered from."
	today = session.triples.dayText(session.triples.dayToday())
	for fact in session.facts
		if fact.source == null then continue
		if fact.fetched == today then continue
		if session.triples.proveGoals(triple, [fact], [], 0).len > 0 then return fact
	end for
	return null
end function

// ── What a service can answer ───────────────────────────────────────────────
// A question the facts and rules cannot answer may still be one a service can: ipwho.is's lookup
// declares that it answers has-location(session, ?place), so a question needing that fact asks
// the service rather than the reader. The registry is src/providers.ms's, built from the service
// maps at startup, and a session given none - a notebook's - asks nothing of the network.
//
// A declaration may also need to be asked with something the question settled: ipwho.is's lookup
// takes no parameters, but geocode.maps.co's search is asked by the place's own name or city and
// its reverse by the place's own coordinates, and both read their reply back onto the place the
// question named. providers.requestFor fills those fields from the facts the session already
// holds, and a place without them is one no service is asked about. Open-Meteo's forecast does
// the same for a place's weather: a question needing one of its hourly facts is asked with the
// coordinates the session already holds, and one reply carries every variable the declaration
// asked for, so the next weather fact about that place reads the first answer rather than
// asking again. A field the session cannot fill is asked of another service first: the geocoder's
// search answers a named place's coordinates, so a place known only by name or city is located
// and the weather question comes round with them. One answer is added per pass, so the two hops
// are two answers, each one change; a field no service declares leaves the question to the reader
// as before.
//
// A fact two services declare - both geocoders declare a place's coordinates - is asked of each
// in turn, in the order the maps were given: one that cannot answer is a warning, and the next is
// asked before the reader is.
//
// A fact a service answered carries "# <service>/<endpoint> <day>" in its line, so the
// session holds who gave it and how stale it is, and a facts file it saves says the same.
//
// A reading is due again once its day has passed: a question that would be answered by a fact a
// service gave on an earlier day is answered from today's readings first, and the service is asked
// for the rest, so an answer is not yesterday's weather. A reading nothing can fetch again still
// answers - the alternative is asking the reader for a fact the session holds - and the transcript
// says which day that reading is from, so the answer is not silently old.
//
// A service is asked once, and what it answered is kept whether it answered or failed: a question
// that comes round again, or a second question needing the same fact, reads the first attempt
// rather than making the same request again. What is remembered is the request - the endpoint and
// the fields it was sent - so two places are two requests, and two facts about one place are one.
// Taking that change back with /undo forgets the request, so the question asks the service again
// rather than the reader. A failure is a warning and nothing more: the next declaration of that
// fact is asked, and when none answers the fact falls through to the prompt, which is where a
// session with no registry would have started.

provideMissing = function(session, options)
	"Lets a declared service answer the first missing fact one can supply, adding what it says; says whether the session now holds more than it did."
	if not session.hasIndex("providers") then return false
	if session.providers == null then return false
	// --offline refuses every call: the question is asked the way it was before there were
	// services, and nothing reaches the network.
	if session.hasIndex("offline") and session.offline then return false
	if not session.hasIndex("providerCalls") then session.providerCalls = {}
	for option in options
		for need in option.needs
			triple = need.triple
			// A fact the session can already prove needs no service, the way withoutHeld drops
			// it from the report.
			// A fact proved by a reading from an earlier day is not one the session holds for
			// this question: the service is asked for today's, and the answer replaces that line.
			if not session.triples.hasUnknowns(triple) and proved(session, triple) and
				staleOf(session, triple) == null then continue
			// Two services may declare one fact - both geocoders declare a place's coordinates -
			// so each is asked in the order the maps were given, and one that cannot answer leaves
			// the next to try before the reader.
			for capability in providers.fittingTo(session.providers, session.triples, triple)
				// The request's own fields come from what the session holds about the subject the
				// question names - today's readings first, since a request sent now is not computed
				// from yesterday's coordinate. A field with no fact behind it, or only an earlier
				// day's, is asked of another service first, and this question comes round with what
				// that one answered.
				request = providers.requestFor(capability, session.triples, session.facts,
					triple.subject, 1)
				if request == null then
					if provideField(session, capability, triple.subject) then return true
					// Nothing can fetch a newer reading, so the request goes with the one the
					// session holds: an old coordinate still answers where no map can refresh it.
					request = providers.requestFor(capability, session.triples, session.facts,
						triple.subject)
				end if
				if request == null then continue
				if askService(session, capability, request, triple) then return true
			end for
		end for
	end for
	return false
end function


askService = function(session, capability, request, need)
	"One request to one service: what it answers is added the way a typed fact is, held against the schema and stored once, and what it changed is kept as one change. Says whether the session now holds more than it did."
	key = capability.service + " " + capability.endpoint + " " + providers.requestText(request)
	if session.providerCalls.hasIndex(key) then return false
	session.providerCalls[key] = 1
	// The session's own facts go with the request, so a declaration can confirm the reply is
	// about the place it was asked about rather than the first of what the service offered.
	answered = providers.answer(capability, session.triples, request, need.subject, session.facts)
	if not answered.ok then
		repl.say(session, "warning", "  " + capability.service + " could not answer " +
			need.text + ": " + answered.error)
		return false
	end if
	// A reply that spells a variable in another unit than the session holds is refused whole: its
	// numbers beside the held ones would be two unit sets in one knowledge base, which no rule
	// could then compare.
	mixed = session.knowledge.unitRepeats(session.triples, session.facts + answered.facts)
	if mixed isa error then
		repl.say(session, "warning", "  " + capability.service + " could not answer " +
			need.text + ": " + mixed.message)
		return false
	end if
	added = 0
	before = 0
	if session.hasIndex("changes") then before = session.changes.len
	for fact in answered.facts
		if alreadyKnown(session, fact) then continue
		if addFact(session, fact) then added = added + 1
	end for
	if added == 0 then return false
	groupAnswer(session, before, capability, key)
	return true
end function


provideField = function(session, capability, subject)
	"Lets a service answer a fact one request field needs and no held fact fills, so the question can come round with it. Says whether the session now holds more than it did."
	// A field is a fact about the place the question names, and a place is only asked about by a
	// term the session holds; a variable would be a question of its own rather than a field.
	if session.triples.isVar(subject) then return false
	// A field with only an earlier day's reading behind it is asked for as well, not just a field
	// with no fact at all: the reading is what the request would otherwise be computed from.
	for unfilled in providers.unfilledFor(capability, session.triples, session.facts, subject, 1)
		for predicate in unfilled.predicates
			need = session.triples.SpoTriple.make(subject, predicate, session.triples.var("value"))
			// The field is a fact one service declares, so the same rule as a question's: each
			// that declares it is tried, and the first that answers fills it.
			for found in providers.fittingTo(session.providers, session.triples, need)
				request = providers.requestFor(found, session.triples, session.facts, subject, 1)
				if request == null then
					request = providers.requestFor(found, session.triples, session.facts, subject)
				end if
				if request == null then continue
				if askService(session, found, request, need) then return true
			end for
		end for
	end for
	return false
end function

groupAnswer = function(session, from, capability, key)
	"One service's answer as one change /undo takes back whole, when the facts it added made more than one; a single fact is already one step. Each change remembers the request, so taking the answer back forgets it."
	steps = session.changes[from:]
	if steps.len == 0 then return
	for step in steps
		step.attempt = key
	end for
	if steps.len < 2 then return
	session.changes = session.changes[:from]
	session.changes.push({"kind": "batch", "steps": steps, "service": capability.service,
		"endpoint": capability.endpoint})
end function


nameSet = function(session, triple)
	"The names of a triple's variables, as a set."
	names = {}
	for variable in session.triples.unboundVars(triple)
		names[variable.name] = 1
	end for
	return names
end function

fillMissing = function(session, options, question, given)
	"Asks for the facts of the best missing rule one after another, carrying each answer to the next; says whether it stopped or changed the knowledge base."
	found = firstMissing(session, options)
	if found == null then return "stopped"
	labels = session.triples.reportLabels(options)
	style = session.triples.filledStyle(session.style)
	binds = {}
	changed = false
	gaveValue = false
	// The facts of one rule share their variables, so an answer given under one of them is
	// carried to the rest: what was a check becomes a fact with nothing left to fill.
	for need in found.option.needs
		triple = session.triples.substitute(need.triple, binds)
		if not session.triples.hasUnknowns(triple) then
			// Already a stored fact, or derivable from the facts and rules the session holds:
			// either way there is nothing to add, so the fill passes over it rather than
			// offering it. The report side drops the same conditions in withoutHeld.
			if alreadyKnown(session, triple) or proved(session, triple) then continue
			if confirmFact(session, triple) == "stopped" then return "stopped"
			changed = true
			continue
		end if
		// A rule's fact is shown above its question, because the report listed it among
		// other lines; the query's own shape was named right above the prompt instead.
		if found.option.rule != null then
			session.io.say("  " + session.triples.neededFactText(
				{"triple": triple, "settled": need.settled}, labels, style))
		end if
		for variable in askedVars(session, triple, question)
			value = askValue(session, triple, variable, labels, question)
			if value == null then return "stopped"
			if value == changedMark then return "changed"
			binds[variable.name] = value
			given[labels[variable.name]] = value
			gaveValue = true
		end for
		filled = session.triples.substitute(triple, binds)
		// What is left is the question's own variable, so this fact cannot be completed
		// from here - filling it in would assert the answer rather than find it. The
		// answers so far still count for the facts after it.
		if session.triples.hasUnknowns(filled) then
			session.io.say("  " + session.triples.paint(session.style, "fact", filled.text) +
				session.triples.paint(session.style, "note", "  (not added: what is left is the question's own)"))
			continue
		end if
		// A completed fact the schema refuses adds nothing, so the question stops where it
		// is: asking for the same value again would only collect the same refusal, and the
		// report is left standing the way an empty value leaves it. A value that takes a
		// unique(...) field's place is not refused - it is a correction, and addFact makes it.
		if not fitsSchema(session, filled) then return "stopped"
		if addFact(session, filled) then changed = true
	end for
	if changed then return "changed"
	// A value given for a variable the rule introduces is progress too: the next pass shows
	// the report with that value in it and asks for what is still open, rather than giving up
	// because no fact happened to be added on this one. Each such value closes a variable, so
	// the report shrinks pass by pass and the loop still terminates.
	if gaveValue then return "changed"
	return "stopped"
end function

askedVars = function(session, triple, question)
	"The variables to ask about for a missing fact: the ones it brings itself, or all of them when it brings none."
	own = session.triples.unboundVars(triple)
	// A body with no head has no answer variable, so a fact that brings none of its own asks
	// about all of them.
	goalVars = {}
	if question.goal != null then goalVars = nameSet(session, question.goal)
	introduced = []
	for variable in own
		if goalVars.hasIndex(variable.name) == 0 then introduced.push(variable)
	end for
	// The question's own variables are the answer being looked for, so they are asked
	// about only for a fact that brings nothing itself: naming them is then the only way
	// to complete it from the prompt.
	if introduced.len == 0 then return own
	return introduced
end function

firstMissing = function(session, options)
	"The missing fact to ask about: a rule's before the query's own shape, one with a variable before one without."
	best = null
	for option in options
		for need in option.needs
			// A fact shaped like the query asserts the answer instead of giving the rules
			// what they need, so a rule's fact is always the better one to ask about.
			rank = session.triples.hasUnknowns(need.triple) + 2 * (option.rule != null)
			if best == null or rank > best.rank then
				best = {"option": option, "need": need, "rank": rank}
			end if
		end for
	end for
	return best
end function

confirmFact = function(session, triple)
	"Offers to add a missing fact that has no variables to fill in; says whether that changed the knowledge base."
	session.io.say("  " + session.triples.paint(session.style, "fact", triple.text))
	// Published while the offer waits, the way a value's askWhy and askType are: a host can ask
	// with Add and Don't add rather than a [y/N] line, and knows which fact it is offering.
	session.askKind = "confirm"
	session.askFact = triple.text
	answer = repl.ask(session, "  add it? [y/N] ")
	session.askKind = null
	session.askFact = null
	if answer == null then return "stopped"
	answer = session.triples.trimSpace(answer)
	// The commands a question honours are read before the answer is lowered, since a fact's
	// name keeps its capitals, and a command the session cannot carry out leaves the question
	// where it stands, as it did before there were two of them.
	moved = questionCommand(session, answer)
	if moved == changedMark then return "changed"
	if moved == unmovedMark then return "stopped"
	answer = answer.lower
	if answer != "y" and answer != "yes" then return "stopped"
	if addFact(session, triple) then return "changed"
	return "stopped"
end function

// ── Choosing a value ────────────────────────────────────────────────────────
// Text is typed and a number is typed, but a boolean or a list of values is a small set
// the schema already names. For those fields the prompt lists the values, numbered, and
// takes either a number or the value itself. The set comes from the schema line of the
// predicate the variable stands in, so a predicate the schema does not name - and a field
// it types text - is asked for exactly as it always was.
//
// A number field keeps that plain prompt, but the digits typed at it become the number they
// spell. A value arrives as the text of a line, and "24" is not the 24 a fact stores: left
// as text it would complete has-age(zed, "24"), which the schema then refuses as an age.

fieldType = function(session, triple, variable)
	"The schema's type for the field a variable stands in, or null when the schema does not type it; unique(...) is not part of it."
	if not session.hasIndex("types") then return null
	if session.types == null then return null
	// A variable predicate names no schema line, so there is nothing to look up.
	if not (triple.predicate isa string) then return null
	fields = family.fieldTypes(session.types, triple.predicate)
	if fields == null then return null
	// unique(...) says how many values the field takes, not which, so the prompt asks for
	// the type inside it and a wrapped enum is still the list it wraps.
	if standsIn(session, triple.subject, variable) then return session.schema.plainType(fields[0])
	if standsIn(session, triple.object, variable) then return session.schema.plainType(fields[1])
	return null
end function

standsIn = function(session, term, variable)
	"Says whether a field is the variable being asked about, rather than a value already given."
	if not (term isa session.triples.Var) then return false
	return term.name == variable.name
end function

choiceValues = function(type)
	"The values a field of this type is chosen from when it is boolean or a '|' list; null when it is typed."
	if type == null then return null
	if type == "boolean" then return ["true", "false"]
	if type.indexOf("|") == null then return null
	return type.split("|")
end function

showChoices = function(session, choices)
	"Lists the values a field is chosen from, numbered, so one can be typed by its number."
	if choices == null then return
	for at in range(0, choices.len - 1)
		session.io.say("  " + str(at + 1) + ") " + choices[at])
	end for
end function

chosenValue = function(session, value, choices)
	"The choice a typed line names, by the value itself or by its number; null when it names none."
	lowered = value.lower
	for at in range(0, choices.len - 1)
		if choices[at].lower == lowered then return choices[at]
	end for
	// A local called 'number' would shadow the type name the isa check wants.
	at = session.triples.termOf(value)
	if not (at isa number) then return null
	if at != floor(at) then return null
	if at < 1 or at > choices.len then return null
	return choices[at - 1]
end function

fieldValue = function(session, value, type)
	"The value a field takes as it is typed: the number a number field's digits spell, else the text."
	if type != "number" then return value
	// The same reading a typed fact gets, so a value and a fact agree about what 24 is. Digits
	// that spell no number are left as typed: the schema, not this, is what refuses twenty,
	// and it says so when the fact the value completes is held to it.
	term = session.triples.termOf(value)
	if term isa number then return term
	return value
end function

askValue = function(session, triple, variable, labels, question)
	"Asks for one value, from a numbered list when its field is a boolean or a list; null when the user leaves it, changedMark when they change the knowledge base instead."
	// What a value here stands for, and the question the fact is needed for when it is a
	// rule's. It is set on the session rather than passed through the prompt, so the repl
	// library keeps its one-argument read, and a host that asks in a box of its own reads it
	// there while the question waits.
	meaning = session.triples.valueMeaning(triple, variable)
	if question.text != triple.text then
		meaning = meaning + ", needed to answer " + question.text
	end if
	while true
		type = fieldType(session, triple, variable)
		choices = choiceValues(type)
		showChoices(session, choices)
		session.askWhy = meaning
		session.askType = type
		value = repl.ask(session, "  ?" + labels[variable.name] + " = ")
		session.askWhy = ""
		session.askType = null
		if value == null then return null
		value = session.triples.trimSpace(value)
		if value == "" then return null
		// A command changes the knowledge base instead of answering, and the question starts
		// again from what it left. One the session cannot carry out - nothing to take back,
		// or no such fact - says so and puts the prompt again rather than ending the question
		// over it.
		moved = questionCommand(session, value)
		if moved == changedMark then return changedMark
		if moved == unmovedMark then continue
		typed = session.triples.SpoTriple.parse(value)
		// A whole fact is a fact wherever it is typed, so asserting one here is how to
		// answer by fiat: it is added, and the question starts again from it.
		if not (typed isa error) and not session.triples.hasUnknowns(typed) then
			addFact(session, typed)
			return changedMark
		end if
		// A value is a name, so a fact that still holds a variable - or a variable itself -
		// is neither a fact nor a value: it is refused and the question is put again.
		if not (typed isa error) then
			repl.say(session, "warning", "  " + value + " still holds a variable: type a value, or a fact without one")
			continue
		end if
		if value[0] == "?" then
			repl.say(session, "warning", "  ?" + labels[variable.name] + " takes a value, not a variable")
			continue
		end if
		if choices == null then return fieldValue(session, value, type)
		picked = chosenValue(session, value, choices)
		if picked != null then return picked
		// The schema named the values, so a word that is none of them is refused here
		// rather than stored and refused as a completed fact, which would end the question.
		repl.say(session, "warning", "  " + value + " is not one of: " + choices.join(", "))
	end while
end function
