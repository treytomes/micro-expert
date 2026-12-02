// rete.ms — the forward chain: every fact the knowledge base implies, worked out once.
//
// The solver in triples.ms works backwards from a question: it looks for the facts and the
// rules that would make that one goal true, and it looks again for the next question. A
// forward chain starts at the facts instead and works out everything they imply, so a
// question is answered by looking in the result rather than by searching for it. The two
// agree on what is true; they differ in what an answer costs and in what they can say.
//
//   import "rete"
//   import "facts"
//   import "rules"
//
//   known = globals["facts"].build(triples)
//   ruleSet = globals["rules"].build(triples)
//   net = globals["rete"].Rete.make(triples, ruleSet)
//   net.add(known)
//   for entry in net.derived
//       print entry.fact.text
//   end for
//   print net.explain(net.derived[0].fact).join(char(10))
//
// The session at the prompt uses it for /forward: src/session.ms keeps one network for the
// run, holds it to the session's facts as they change - a fact taken back is retracted with
// what stood on it - and builds a new one only when the rules change.
//
// What the network is
// -------------------
// This is the Rete algorithm: a dataflow graph in which the facts and the conditions they
// meet are remembered, so that a fact arriving is compared only with the conditions it could
// meet instead of with every rule in the knowledge base.
//
//   alpha memories  one per condition *shape* - a predicate, and whichever of its fields the
//                   condition settled - holding the facts that pass it. Two rules that both
//                   ask is-parent-of(?p, ?y) share one memory: the variable's name belongs to
//                   the rule that wrote it, not to the shape, so the shape is what is keyed.
//                   Each memory is also keyed by the values of its facts' subjects and objects,
//                   so a token that has already settled a field walks only the facts that field
//                   can meet, rather than every fact of the shape the chain ever added.
//   join nodes      one chain per rule - per alternative when the body holds or(...). Each node
//                   remembers the tokens that reached it, a token being a set of bindings and
//                   the facts that bound them, and joins them with its condition's memory. A
//                   token arriving meets every fact already remembered (left activation); a fact
//                   arriving meets every token already waiting (right activation). Those two
//                   directions are the point of the structure: nothing already matched is
//                   matched a second time. Both sides are keyed by what they settled - a memory
//                   by its facts' subject and object, a node's tokens by the value the token
//                   bound - so a join tries only the pairs that can agree.
//   group nodes     a fold's node: its body is a subnetwork of its own, and every reading that
//                   subnetwork ends with is kept against the token it was read for, grouped the
//                   way the search groups them, so a sum, a count, a max or a log-sum-exp fires
//                   one conclusion per group when the pass ends - and withdraws the one an old
//                   value produced when the value moves, which a chain of joins cannot say.
//   productions     the end of a chain: the rule's head with the token's bindings applied,
//                   added to working memory when it is not already there - which is itself a
//                   fact arriving at every memory that could meet it, and so on until nothing
//                   is left to add. What it adds keeps the reason it was added for - the rule,
//                   and the facts the token joined - so a fact taken back can take with it
//                   exactly what stood on it and nothing else. It also keeps what those facts
//                   said about themselves: their moment, confidence and service, carried the
//                   way a backward answer carries them, so annotated knowledge answers the
//                   same both ways round.
//
// A constraint in a body - not-equal, equal, a comparison, years-since - is a node with no
// memory of facts: it takes the token it is handed and passes it on only when the constraint
// holds (and with the bindings equal leaves behind). An or(...) is lowered first: each
// alternative is one way through the body, so a rule that can be read two ways becomes two
// chains, which is what the alternatives mean.
//
// What it does not do
// -------------------
// A body holding not(...) is left out of the network, with its reason in net.skipped: an
// absence is true only until a fact arrives to fill it, and this chain has no negation node
// that could notice one no longer is. A fold whose own body folds again is left out too, since a
// group node works out one fold at a time. A rule with a head concluding a variable its body never
// binds is left out too (there is no fact to add), and the network runs the rest. Rules are
// read once, when the network is made: a chain's nodes are a rule's conditions in the order it
// wrote them, so a rule replaced or added is a new network rather than a change to this one.
// Backward chaining still answers through them, because a search can ask about an absence at
// the moment it is asked - which is why the two belong side by side rather than as
// replacements.

Rete = {}

Rete.make = function(triples, rules)
	"The network for a rule set, built before any fact arrives: the memories exist from the start, so each fact is compared with a shape once."
	net = new Rete
	net.triples = triples
	net.rules = rules
	// The alpha layer: one memory per condition shape, found by the predicate a fact carries,
	// with the shapes whose predicate is itself a variable kept apart since they meet any.
	net.alphaByShape = {}
	net.alphasByPredicate = {}
	net.alphasAny = []
	// The beta layer, and the ends of its chains.
	net.betas = []
	net.terminals = []
	// Working memory, and what is already in it. A fact is remembered by the claim it makes -
	// what it says and how sure it is, whatever service answered it or when - so a reading and
	// a typed fact that say the same thing are one fact here, as they are one claim to the
	// session.
	net.facts = []
	net.claims = {}
	// A fact the caller added is one the chain may not take back on its own, so it is marked
	// apart from the ones a rule concluded.
	net.given = {}
	// What was concluded, each with every reason it was concluded for, and the reverse index
	// that finding them needs: which conclusions stood on a given fact.
	net.derived = []
	net.derivedByClaim = {}
	net.conclusions = {}
	// A rule's derivation of a claim the caller holds, whether the rule concluded it before or
	// after their fact arrived: set aside, and given to the chain if they take their fact back.
	net.setAside = {}
	net.skipped = []
	net.stats = {"joins": 0}
	// A chain that builds a new value on every pass would run for ever, so the ceiling turns
	// that mistake into a halt that can be seen rather than a hang.
	net.maxFacts = 20000
	net.halted = false
	// A fold is worked out when the pass ends rather than once a reading, so the tokens with readings
	// to work out are queued: `dirty` is the queue the pass is holding, and `flushing` says a pass is
	// firing them, since firing a value can withdraw one and start another walk.
	net.dirty = []
	net.flushing = false
	if rules != null then
		for rule in rules
			addRule(net, rule)
		end for
	end if
	return net
end function

Rete.add = function(items)
	"Adds a fact, or a list of them, to working memory and runs every activation their arrival sets off; answers how many were new."
	before = self.facts.len
	// Named apart from the type, since a local called list would be what `isa list` reads.
	if items isa list then
		for item in items
			insertFact(self, item, null)
		end for
	else
		insertFact(self, items, null)
	end if
	// The facts are in, so this is where the folds they read are worked out - once each, with every
	// reading the pass gave them.
	flushGroups(self)
	return self.facts.len - before
end function

Rete.derivedOf = function(predicate)
	"The facts the chain derived whose predicate is this one, in the order they were derived."
	found = []
	for entry in self.derived
		if entry.fact.predicate == predicate then found.push(entry.fact)
	end for
	return found
end function

Rete.explain = function(fact)
	"Says where a fact came from, one level of its rule's body per line, or that it was given rather than derived."
	lines = []
	explainInto(self, fact, "", lines, {})
	return lines
end function

// ── Building the network ─────────────────────────────────────────────────────
// Every rule is read into chains before a fact exists. A rule the forward chain cannot run is
// recorded with its reason rather than dropped quietly, so a caller can say what it left out.

absenceReason = "a body holding not(...) asks for an absence, and a chain that only adds has no way to take a conclusion back when a fact fills it"
foldReason = "a fold whose own body folds again is a value over values, and a group node works out one fold at a time"

addRule = function(net, rule)
	"Adds one rule's chains to the network, or records why it has none."
	ways = bodyWays(net.triples, rule.body)
	if ways isa string then
		net.skipped.push({"rule": rule, "reason": ways})
		return
	end if
	// A head may conclude only what its body binds: a variable that stands only in the head is
	// no fact to add. The rule is left out whole rather than in the alternatives that would
	// work, since half a rule is a different rule.
	for way in ways
		if not headIsSafe(net.triples, rule.head, way) then
			net.skipped.push({"rule": rule, "reason": "the head concludes a variable its body never binds, so there is no fact to add: " + rule.text})
			return
		end if
	end for
	// A fold's own body is a subnetwork the group node runs, and one fold inside another would be a
	// value over values: the rule is left out whole rather than half-run.
	for way in ways
		for condition in way
			folded = net.triples.foldOf(condition)
			if folded == null then continue
			inside = bodyWays(net.triples, folded.fold.body)
			if inside isa string then
				net.skipped.push({"rule": rule, "reason": inside})
				return
			end if
			if bodyHasFold(net.triples, folded.fold.body) then
				net.skipped.push({"rule": rule, "reason": foldReason})
				return
			end if
		end for
	end for
	for way in ways
		addChain(net, rule, way)
	end for
end function

addChain = function(net, rule, conditions)
	"One way through a rule's body as a chain of join nodes, ending in the production that concludes its head."
	// The root is only a place for the first node to hang: the chain starts at its successor,
	// with the one token a chain begins from - no bindings, and no fact used yet. With no fact
	// to meet it waits in the first node's memory, which is where an arriving fact finds it.
	root = {"successor": null}
	last = root
	for condition in conditions
		node = makeNode(net, condition, rule)
		last.successor = node
		last = node
	end for
	terminal = {"kind": "terminal", "rule": rule}
	last.successor = terminal
	net.terminals.push(terminal)
	arriveAt(net, root.successor, {"binds": {}, "facts": []})
end function

makeNode = function(net, condition, rule=null)
	"One condition's node: a memory to meet a fact against, a test to meet a token against, or the group a fold's readings are added up under."
	node = {"kind": "join", "left": [], "successor": null, "pattern": null, "alpha": null,
		"constraint": null}
	folded = net.triples.foldOf(condition)
	if condition isa net.triples.SpoTriple then
		node.pattern = condition
		node.alpha = alphaFor(net, condition)
		node.alpha.betas.push(node)
		// A token reaching this node is filed under the value it has settled, so an arriving fact
		// walks the tokens it can meet rather than every one waiting.
		node.bySubject = {}
		node.byObject = {}
		node.unsettled = []
	else if folded != null then
		// A fold is not a test on one token: its value is every reading of its body that agrees
		// with the token, so the body is a chain of its own and the node folds what reaches it.
		node.kind = "group"
		node.fold = folded.fold
		node.other = folded.other
		node.rule = rule
		node.headNames = net.triples.namesOf(rule.head)
		node.roots = []
		for way in bodyWays(net.triples, folded.fold.body)
			addFoldChain(net, node, way)
		end for
	else
		node.kind = "test"
		node.constraint = condition
	end if
	net.betas.push(node)
	return node
end function

addFoldChain = function(net, node, conditions)
	"One way through a fold's body as a chain of its own, ending where the readings that reach it are handed to the node that folds them."
	root = {"successor": null}
	last = root
	for condition in conditions
		inner = makeNode(net, condition)
		last.successor = inner
		last = inner
	end for
	last.successor = {"kind": "proof"}
	node.roots.push(root.successor)
end function

bodyHasFold = function(triples, conditions)
	"Says whether a body folds anywhere in it, an or(...) inside included: one fold at a time is what a group node works out."
	for condition in conditions
		if triples.foldOf(condition) != null then return true
		if condition isa triples.Or then
			for alternative in condition.alternatives
				if bodyHasFold(triples, alternative) then return true
			end for
		end if
	end for
	return false
end function

alphaFor = function(net, pattern)
	"The memory for a condition's shape, made once and shared by every chain that asks the same thing."
	shape = patternShape(net.triples, pattern)
	if net.alphaByShape.hasIndex(shape) then return net.alphaByShape[shape]
	alpha = {"pattern": pattern, "memory": [], "betas": [], "bySubject": {}, "byObject": {}}
	net.alphaByShape[shape] = alpha
	if pattern.predicate isa net.triples.Var then
		net.alphasAny.push(alpha)
	else if net.alphasByPredicate.hasIndex(pattern.predicate) then
		net.alphasByPredicate[pattern.predicate].push(alpha)
	else
		net.alphasByPredicate[pattern.predicate] = [alpha]
	end if
	return alpha
end function

patternShape = function(triples, pattern)
	"Identifies a condition's shape: its predicate and whichever fields are settled, so two rules asking the same thing share one memory; a field still to be bound is '*' whoever its variable is."
	shape = ""
	for part in pattern.parts
		if part isa triples.Var then
			shape = shape + "*|"
		else
			shape = shape + triples.termText(part) + "|"
		end if
	end for
	return shape
end function

// ── Bodies a chain can run ───────────────────────────────────────────────────
// A body is a list of conditions, and an or(...) among them offers a choice. Every way through
// the choice is one chain, so a rule with two readings is two chains with one head: the
// structure says what the alternatives mean instead of the engine having to.

bodyWays = function(triples, conditions)
	"Every conjunction a body allows, one per alternative of each or(...) in it; the reason it allows none when the body asks for an absence or folds a total."
	ways = [[]]
	for condition in conditions
		if condition isa triples.Not then return absenceReason
		if not (condition isa triples.Or) then
			for way in ways
				way.push(condition)
			end for
			continue
		end if
		grown = []
		for way in ways
			for alternative in condition.alternatives
				inside = bodyWays(triples, alternative)
				if inside isa string then return inside
				for one in inside
					grown.push(way + one)
				end for
			end for
		end for
		ways = grown
	end for
	return ways
end function

// ── What a head may conclude ────────────────────────────────────────────────

headIsSafe = function(triples, head, conditions)
	"Says whether every variable the head concludes is one the body binds, which is what makes the head a fact."
	concluded = triples.unboundVars(head)
	if concluded.len == 0 then return true
	bound = {}
	for condition in conditions
		collectConditionVars(triples, condition, bound)
	end for
	for term in concluded
		if bound.hasIndex(term.name) == 0 then return false
	end for
	return true
end function

collectVars = function(triples, term, names)
	"Adds every variable a term mentions to names, a fold's own body included: a head may conclude what the body of a fold bound."
	if term isa triples.Var then
		names[term.name] = 1
	else if term isa triples.Call then
		for arg in term.args
			collectVars(triples, arg, names)
		end for
	else if triples.isFold(term) then
		if term.hasIndex("each") then collectVars(triples, term.each, names)
		for condition in term.body
			collectConditionVars(triples, condition, names)
		end for
	end if
end function

collectConditionVars = function(triples, condition, names)
	"Adds every variable a condition mentions, whether it is a triple or a constraint."
	if condition isa triples.SpoTriple then
		collectVars(triples, condition.subject, names)
		collectVars(triples, condition.predicate, names)
		collectVars(triples, condition.object, names)
		return
	end if
	if condition.hasIndex("left") then
		collectVars(triples, condition.left, names)
		collectVars(triples, condition.right, names)
	end if
	if condition.hasIndex("date") then
		collectVars(triples, condition.date, names)
		collectVars(triples, condition.years, names)
	end if
end function

// ── Working memory ──────────────────────────────────────────────────────────
// A fact is put in once and then runs through the network: into every memory whose shape it
// passes, and from each of those into the tokens already waiting there. That is the whole of
// the activation, and it is why a fact costs what its own conditions cost rather than what the
// knowledge base costs.

insertFact = function(net, fact, reason)
	"Puts one fact in working memory and runs it through the memories that meet it, keeping the reason it was concluded for; answers whether it was new. A fact with no reason is one the caller added, which the chain may not take back on its own."
	if net.halted then return false
	claim = claimKey(net.triples, fact)
	if net.claims.hasIndex(claim) then
		// A fact already held can still arrive with another reason: two rules that agree on
		// what follows are two ways to take it back, not two facts.
		if reason == null then
			net.given[claim] = fact
			// What the caller holds is not a consequence, so the rule that also concluded it is
			// no longer what says it is true: leaving the entry would list it among what follows.
			dropConclusion(net, claim)
		else if net.derivedByClaim.hasIndex(claim) then
			justify(net, claim, reason.rule, reason.supports)
		else
			// The caller's fact is the claim itself here, so the rule's conclusion has no entry to
			// be a reason on: it is set aside rather than dropped, since the caller may take their
			// fact back while the support the rule stood on is still held.
			setAsideReason(net, claim, reason.rule, reason.supports)
		end if
		return false
	end if
	if net.facts.len >= net.maxFacts then
		net.halted = true
		return false
	end if
	net.claims[claim] = fact
	net.facts.push(fact)
	if reason == null then
		net.given[claim] = fact
	else
		entry = {"fact": fact, "reasons": []}
		net.derived.push(entry)
		net.derivedByClaim[claim] = entry
		// The reason is kept before the fact is run through the network, so a conclusion drawn
		// from this one finds it there and can be taken back with it.
		justify(net, claim, reason.rule, reason.supports)
	end if
	for alpha in alphasFor(net, fact)
		alphaRemember(alpha, fact)
		for beta in alpha.betas
			rightActivate(net, beta, fact)
		end for
	end for
	return true
end function

claimKey = function(triples, fact)
	"Identifies a fact by the claim it makes: what it says and how sure it is, whatever answered it or when."
	return triples.termText(fact.subject) + "|" + triples.termText(fact.predicate) + "|" +
		triples.termText(fact.object) + "|" + str(fact.at) + "|" + str(fact.confidence)
end function

alphasFor = function(net, fact)
	"Every memory a new fact belongs in: the shapes naming its predicate, and the ones asking about any predicate."
	candidates = []
	if net.alphasByPredicate.hasIndex(fact.predicate) then
		candidates = net.alphasByPredicate[fact.predicate] + net.alphasAny
	else
		candidates = net.alphasAny
	end if
	chosen = []
	for alpha in candidates
		if passesAlpha(net, alpha.pattern, fact) then chosen.push(alpha)
	end for
	return chosen
end function

passesAlpha = function(net, pattern, fact)
	"Says whether a fact passes a condition's own tests - its predicate and the fields it settled - leaving the variables to the join."
	if not (pattern.predicate isa net.triples.Var) and fact.predicate != pattern.predicate then return false
	if not (pattern.subject isa net.triples.Var) and fact.subject != pattern.subject then return false
	if not (pattern.object isa net.triples.Var) and fact.object != pattern.object then return false
	return true
end function

alphaRemember = function(alpha, fact)
	"Puts a fact in a memory, and under the values of its subject and object: what a token that has settled a field looks up."
	alpha.memory.push(fact)
	listUnder(alpha.bySubject, fact.subject, fact)
	listUnder(alpha.byObject, fact.object, fact)
end function

listUnder = function(index, value, fact)
	"Adds a fact under one value of a field."
	if index.hasIndex(value) then
		index[value].push(fact)
	else
		index[value] = [fact]
	end if
end function

reindexAlpha = function(alpha)
	"Builds a memory's field lists again from the facts it still holds, which is what taking facts back needs."
	alpha.bySubject = {}
	alpha.byObject = {}
	for fact in alpha.memory
		listUnder(alpha.bySubject, fact.subject, fact)
		listUnder(alpha.byObject, fact.object, fact)
	end for
end function

// ── The token flow ──────────────────────────────────────────────────────────
// Two functions carry the whole of the propagation: a token arriving at a node, and a fact
// arriving at one. Neither reconsiders what the other already did, because each looks at the
// memory the other fills.

arriveAt = function(net, node, token)
	"A token reaches a node, and every way it can go on is followed - the node's left activation."
	if node.kind == "terminal" then
		fire(net, node, token)
		return
	end if
	if node.kind == "proof" then
		proofAdd(net, token)
		return
	end if
	if node.kind == "group" then
		groupArrive(net, node, token)
		return
	end if
	if node.kind == "test" then
		settled = net.triples.applyConstraint(node.constraint, token.binds)
		if settled == null then return
		arriveAt(net, node.successor, onwardToken(token, settled, token.facts))
		return
	end if
	// Only a join node remembers what reached it: a fact arriving later meets those tokens, and
	// no fact ever arrives at a test or a production, so neither has anything to keep.
	tokenRemember(net, node, token)
	for fact in joinCandidates(net, node, token)
		joinOnward(net, node, token, fact)
	end for
end function

joinCandidates = function(net, node, token)
	"The facts a token arriving at a join tries: those under a value it has already settled for the condition's subject or object - the shorter of the two lists when it settled both - and the whole memory when it settled neither."
	subject = settledValue(net, token, node.pattern.subject)
	object = settledValue(net, token, node.pattern.object)
	if subject == null and object == null then return node.alpha.memory
	if object == null then return factsUnder(node.alpha.bySubject, subject)
	if subject == null then return factsUnder(node.alpha.byObject, object)
	under = factsUnder(node.alpha.bySubject, subject)
	other = factsUnder(node.alpha.byObject, object)
	if other.len < under.len then return other
	return under
end function

settledValue = function(net, token, term)
	"The value a token has settled one of a condition's fields to, or null when the field is still to be bound here."
	if not (term isa net.triples.Var) then return null
	if not token.binds.hasIndex(term.name) then return null
	value = token.binds[term.name]
	// A variable bound to another variable is not a value the memory can be looked up by.
	if value isa net.triples.Var then return null
	return value
end function

factsUnder = function(index, value)
	"The facts one value of a field holds, and none when no fact says it."
	if not index.hasIndex(value) then return []
	return index[value]
end function

tokenList = function(net, node, token)
	"The list a waiting token belongs in: the value it has settled for the condition's subject, else for its object, else the tokens that have settled neither and so meet whatever arrives."
	subject = settledValue(net, token, node.pattern.subject)
	if subject != null then return namedList(node.bySubject, subject)
	object = settledValue(net, token, node.pattern.object)
	if object != null then return namedList(node.byObject, object)
	return node.unsettled
end function

namedList = function(index, value)
	"The list one value of a field holds, made when it holds none yet."
	if not index.hasIndex(value) then index[value] = []
	return index[value]
end function

tokenRemember = function(net, node, token)
	"A token joins a node's waiting list, and the list for the value it has settled, so an arriving fact walks only the tokens it can meet."
	node.left.push(token)
	waiting = tokenList(net, node, token)
	waiting.push(token)
end function

reindexTokens = function(net, node)
	"Builds a node's waiting tokens into their lists again from the ones it holds, which is what taking facts back needs."
	node.bySubject = {}
	node.byObject = {}
	node.unsettled = []
	for token in node.left
		waiting = tokenList(net, node, token)
		waiting.push(token)
	end for
end function

rightActivate = function(net, node, fact)
	"A fact reaches a node whose memory already holds tokens: the pairs it makes are the ones left activation has not made yet, walked from the tokens waiting on its own subject or object and the ones that have settled neither."
	for token in node.unsettled
		joinOnward(net, node, token, fact)
	end for
	if node.bySubject.hasIndex(fact.subject) then
		for token in node.bySubject[fact.subject]
			joinOnward(net, node, token, fact)
		end for
	end if
	if node.byObject.hasIndex(fact.object) then
		for token in node.byObject[fact.object]
			joinOnward(net, node, token, fact)
		end for
	end if
end function

joinToken = function(net, node, token, fact)
	"The token extended by one fact the node's condition meets, or null when they cannot agree."
	net.stats.joins = net.stats.joins + 1
	matched = net.triples.unify(node.pattern, fact, token.binds)
	if matched == null then return null
	return onwardToken(token, matched, token.facts + [fact])
end function

joinOnward = function(net, node, token, fact)
	"The token one fact makes of a waiting one, followed on down the chain when the two agree."
	joined = joinToken(net, node, token, fact)
	if joined != null then arriveAt(net, node.successor, joined)
end function

onwardToken = function(token, binds, facts)
	"The token a node passes on, keeping what a fold's subnetwork and the conclusions it fires name their group with."
	made = {"binds": binds, "facts": facts}
	if token.hasIndex("fold") then made["fold"] = token.fold
	if token.hasIndex("group") then made["group"] = token.group
	return made
end function

fire = function(net, terminal, token)
	"A token reaching the end of a chain concludes its rule's head, carrying what its body's readings said about themselves."
	head = net.triples.substitute(terminal.rule.head, token.binds)
	// addRule refuses a head its body cannot bind, but a variable the body only *compares* is
	// in the body and still unbound here: there is no fact to add.
	if net.triples.unboundVars(head).len > 0 then return
	conclusion = conclusionOf(net.triples, head, token.facts)
	insertFact(net, conclusion, {"rule": terminal.rule, "supports": token.facts})
	// A conclusion a fold's value produced is one its group has to withdraw when the value moves,
	// so the group keeps the claim it concluded.
	if token.hasIndex("group") then
		group = token.group
		if group.token.groups.hasIndex(group.key) then
			group.token.groups[group.key].claims[claimKey(net.triples, conclusion)] = conclusion
		end if
	end if
end function

// ── The group a fold concludes ──────────────────────────────────────────────
// A fold's value is not read off one token: it is every reading of its body that agrees with the
// token, grouped the way the search groups them and added up by the same code. So the body is a
// chain of its own under the node, whose end hands each reading back to the token it was read for,
// and that token is fired when the pass ends - once, with every reading the pass gave it. A sum, a
// count, a max and a log-sum-exp all move when a fact arrives or leaves, so a value that moved has
// the conclusion the old value produced withdrawn before the new one is fired. Claiming the value a
// reading at a time would fire and withdraw the same conclusion once a reading, and pay a walk to
// take back for each: TODO.md item 11 measured that, and this is what it came to.

groupArrive = function(net, node, token)
	"A token reaches a fold: it is remembered with what it concluded, and the fold's own body is run from it."
	folding = {"binds": token.binds, "facts": [], "fold": token, "groups": {}, "readings": [],
		"node": node, "dirty": false}
	node.left.push(folding)
	for root in node.roots
		arriveAt(net, root, {"binds": folding.binds, "facts": [], "fold": folding})
	end for
	// A fold over no reading is still a value - a count of nothing is zero - so the token is worked
	// out whether its body found anything or not.
	markDirty(net, folding)
end function

proofAdd = function(net, token)
	"One reading of a fold's body arrives: it is kept on the token it was read for, which is fired when the pass ends rather than once a reading."
	token.fold.readings.push({"binds": token.binds, "facts": token.facts})
	markDirty(net, token.fold)
end function

markDirty = function(net, folding)
	"Notes that a fold has readings to work out, once however many arrive in the pass: the value they come to is claimed when the pass ends."
	if folding.dirty then return
	folding.dirty = true
	net.dirty.push(folding)
end function

flushGroups = function(net)
	"Fires every fold that has readings to work out, once each: a value is claimed when its readings are in, so an intermediate one is never claimed and never has to be withdrawn."
	// Firing a value can withdraw one and start another walk, which marks more folds: the queue is
	// drained until it is empty rather than read once.
	if net.flushing then return
	net.flushing = true
	while net.dirty.len > 0
		ready = net.dirty
		net.dirty = []
		for folding in ready
			folding.dirty = false
			groupFire(net, folding.node, folding)
		end for
	end while
	net.flushing = false
end function

groupFire = function(net, node, foldToken)
	"Fires what one token's readings come to, once per group: a group whose value moved has the conclusion the old value produced withdrawn first, and a group that reads the same is left alone."
	rows = []
	for reading in foldToken.readings
		value = 1
		if not (node.fold isa net.triples.Count) then
			value = net.triples.constraintValue(node.fold.each, reading.binds)
		end if
		// A reading whose value is not a number is not one to add up.
		if not (value isa number) then continue
		rows.push({"binds": reading.binds, "proofs": reading.facts, "value": value})
	end for
	folded = net.triples.foldRows(node.fold, foldToken.binds, rows, node.headNames)
	values = {}
	ways = []
	if folded != null then
		for way in folded.ways
			settled = net.triples.equalBinds(net.triples.Equal.make(node.other, way.value), way.binds)
			if settled == null then continue
			values[way.key] = way.value
			ways.push({"key": way.key, "binds": settled, "facts": way.proofs, "value": way.value})
		end for
	end if
	// A group that is gone, or whose value moved, concluded a fact nothing holds any more.
	for key in foldToken.groups.indexes
		group = foldToken.groups[key]
		if values.hasIndex(key) and values[key] == group.value and stillHeld(net, group) then continue
		withdrawGroup(net, node, foldToken, key)
	end for
	for way in ways
		if foldToken.groups.hasIndex(way.key) then continue
		foldToken.groups[way.key] = {"value": way.value, "claims": {}}
		arriveAt(net, node.successor, {"binds": way.binds, "facts": way.facts,
			"group": {"token": foldToken, "key": way.key}})
	end for
end function

stillHeld = function(net, group)
	"Says whether every conclusion a group fired is still held: one a support took with it has to be fired again, even when the value reads the same."
	for claim in group.claims.indexes
		if not net.claims.hasIndex(claim) then return false
	end for
	return true
end function

withdrawGroup = function(net, node, foldToken, key)
	"Withdraws what one group concluded, with everything that stood on it, and forgets the value: the group fires the value it comes to now."
	group = foldToken.groups[key]
	foldToken.groups.remove(key)
	for claim in group.claims.indexes
		net.withdraw(group.claims[claim], node.rule)
	end for
end function

refreshGroups = function(net)
	"Works every fold out again from the readings that are left, which taking a fact back needs: a value can move when a reading leaves it."
	for node in net.betas
		if node.kind != "group" then continue
		for token in node.left
			markDirty(net, token)
		end for
	end for
	flushGroups(net)
end function

// ── What a conclusion inherits from its body ────────────────────────────────
// A rule says nothing about when its own conclusion holds or how sure it is: that is what the
// readings its body stood on say. When is the window they share, computed by the same function
// the search uses - what all of them cover, or their span when they cover nothing together - so a
// rule joining two hours reasons over both. Certainty is the weakest among them. A knowledge base
// with annotated facts therefore answers forwards as it does backwards.
//
// No service answered a conclusion, so it names none: '#' is a service's word for a fact it said,
// and the services a conclusion rests on are its supports'. A body of bare facts carries no window
// either, and then the conclusion is the bare head it always was, so the family's knowledge base
// derives exactly the lines it used to.

conclusionOf = function(triples, head, supports)
	"A rule's head as the fact its body's readings make it: the window they share and the weakest confidence. It names no service, since the rule drew it."
	at = triples.conclusionWindow(supports)
	confidence = 100
	for support in supports
		if support.confidence < confidence then confidence = support.confidence
	end for
	if at == null and confidence == 100 then return head
	return triples.SpoTriple.make(head.subject, head.predicate, head.object, at, confidence)
end function

// ── Taking a fact back ──────────────────────────────────────────────────────
// A chain that only adds cannot answer for a fact it no longer holds, so each conclusion keeps
// the reason it was drawn for - the rule, and the facts its body joined. Taking a fact back then
// takes back exactly what stood on it, and only what stood on nothing else: a fact two rules
// conclude is still concluded by the one that did not use it.
//
// The memories go with it. A fact leaving working memory takes its entries out of the alpha
// memories, and every token that used it out of the join memories, since a token is a match
// among facts and a match among facts that are not all held is not a match. What remains is
// exactly what the remaining facts support, so putting the fact back builds the same tokens
// again - which is what lets /undo give back the closure it had.
//
// Every one of those removals asks whether a fact is one that left, and the network holds one
// fact per claim - so the fact objects themselves are the test, kept in a set as they leave. That
// is what makes taking a whole knowledge base back cost the network it visits: each fact, memory
// entry, token and reason asks once, where a list of what left would be walked again for every
// one of them - and with the whole closure leaving, a walk per entry costs more than the closure
// did to build. Keying the set by the claim a fact makes would be a string of its five fields
// built for every entry instead, which is the same walk by another name.

justify = function(net, claim, rule, supports)
	"Keeps the rule and the facts a conclusion stood on, so the conclusion can be taken back with them; a reason already kept is not recorded twice."
	if not net.derivedByClaim.hasIndex(claim) then return
	entry = net.derivedByClaim[claim]
	for reason in entry.reasons
		if sameReason(reason, rule, supports) then return
	end for
	entry.reasons.push({"rule": rule, "supports": supports})
	for support in supports
		key = claimKey(net.triples, support)
		if net.conclusions.hasIndex(key) then
			net.conclusions[key].push(claim)
		else
			net.conclusions[key] = [claim]
		end if
	end for
end function

sameReason = function(reason, rule, supports)
	"Says whether a reason is this conclusion drawn the same way, so one match is not counted twice; the same match is the same rule and the same fact objects."
	if not refEquals(reason.rule, rule) then return false
	if reason.supports.len != supports.len then return false
	for index in range(0, supports.len - 1)
		if not refEquals(reason.supports[index], supports[index]) then return false
	end for
	return true
end function

Rete.retract = function(items)
	"Takes a fact, or a list of them, out of working memory along with everything that stood on them, and answers how many facts left. Only facts the caller added can be taken back: a conclusion is removed by taking back a fact it stood on, so retracting one here does nothing."
	// A fact named twice is named once, which the map says without a second lookup.
	keys = {}
	if items isa list then
		for item in items
			keys[claimKey(self.triples, item)] = 1
		end for
	else
		keys[claimKey(self.triples, items)] = 1
	end if
	// Only what the caller holds is the caller's to take back. What the walk below reaches is
	// another matter: those leave because the reason they stood on is gone, which is the
	// retraction the chain has to do.
	pending = []
	for key in keys.indexes
		if self.given.hasIndex(key) then pending.push(key)
	end for
	return takeBack(self, pending, 1)
end function

Rete.withdraw = function(items, rule=null)
	"Takes back conclusions the chain drew, with everything that stood on them, and answers how many facts left. A claim the caller holds is left alone, and a rule named drops only that rule's reason, so a claim another rule also draws stays."
	keys = {}
	if items isa list then
		for item in items
			keys[claimKey(self.triples, item)] = 1
		end for
	else
		keys[claimKey(self.triples, items)] = 1
	end if
	pending = []
	for key in keys.indexes
		// A claim the caller holds is theirs, and one the chain never drew is not its to take.
		if self.given.hasIndex(key) then continue
		if not self.derivedByClaim.hasIndex(key) then continue
		// The rule named may be one of several that drew it, and then the claim stays.
		if rule != null and dropReason(self, key, rule) then continue
		pending.push(key)
	end for
	return takeBack(self, pending, 0)
end function

saidRule = function(rule)
	"The text a rule says, built from its head and body the way a rule writes itself, so one read from a file and one built here are the same rule."
	said = []
	for condition in rule.body
		said.push(condition.text)
	end for
	if said.len == 0 then return rule.head.text + " => (no conditions)"
	return rule.head.text + " => " + said.join(", ")
end function

dropReason = function(net, claim, rule)
	"Says whether a conclusion is still drawn some other way, by dropping this rule's reason from it: false only when no reason is left to hold it up."
	entry = net.derivedByClaim[claim]
	kept = []
	dropped = false
	for reason in entry.reasons
		// By what it says rather than by which object it is: a rule read from a file is the same
		// rule, and a caller holding the line has no reason to hold the object too.
		if not dropped and saidRule(reason.rule) == saidRule(rule) then
			dropped = true
			continue
		end if
		kept.push(reason)
	end for
	if not dropped then return true
	entry.reasons = kept
	return kept.len > 0
end function

takeBack = function(net, pending, handBack)
	"Walks from the claims queued, taking each back with everything that stood on it, and answers how many facts left. handBack says whether a claim the caller holds is the chain's to give back."
	// Two sets rather than a list: the claims given up, and the facts with them, so an entry, a
	// token or a reason asks once whether it used one instead of being compared with all of them.
	gone = {}
	takenBack = {}
	// Each conclusion losing a reason may lose its last one, which is a fact leaving too - so
	// the walk is a queue rather than a list of what stood on the fact named.
	while pending.len > 0
		claim = pending.pop
		if gone.hasIndex(claim) or not net.claims.hasIndex(claim) then continue
		// A claim the caller holds is theirs: a retraction either hands the chain's own conclusion
		// back or takes it with the caller's fact, and a withdrawal leaves it alone.
		if net.given.hasIndex(claim) then
			if not handBack then continue
			// A claim the caller holds that a rule also concluded: taking their fact back hands it
			// to the chain rather than out of working memory, since the rule still says it is true.
			if net.setAside.hasIndex(claim) then
				if restoreConclusion(net, claim) then continue
			end if
		end if
		gone[claim] = 1
		takenBack[net.claims[claim]] = 1
		loseSupport(net, claim, gone, takenBack, pending)
	end while
	if gone.len == 0 then return 0
	for claim in gone.indexes
		// Out of every index at once: taking out a key that is not there is nothing.
		net.claims.remove(claim)
		net.given.remove(claim)
		net.derivedByClaim.remove(claim)
		net.setAside.remove(claim)
		// The conclusions of a fact that left are not asked for again: each is looked up before
		// it is used, so a list left behind can only say what is no longer there.
		net.conclusions.remove(claim)
	end for
	// The two lists the network answers with are rebuilt from the maps that hold what is left
	// rather than filtered: a map keeps the order its keys arrived in, so this is the same list,
	// and it asks nothing of each entry - filtering them is a hash of every fact, and the strings
	// that would hash more cheaply cost more to build than the hash they save. That order is the
	// arrival order `net.facts` promises and test/rete.ms pins: what stays keeps its place, and a
	// fact that arrives again is listed last.
	net.facts = []
	for claim in net.claims.indexes
		net.facts.push net.claims[claim]
	end for
	// The ceiling is a stop rather than a verdict: a retraction that leaves room is room again,
	// so the chain takes facts once more. A fact refused while it was stopped was never claimed,
	// so it is not held here - a caller that offers it again gets it in, and the chain runs on
	// from the closure that is left.
	if net.facts.len < net.maxFacts then net.halted = false
	for shape in net.alphaByShape.indexes
		alpha = net.alphaByShape[shape]
		alpha.memory = factsStillHeld(alpha.memory, takenBack)
		reindexAlpha(alpha)
	end for
	for node in net.betas
		if node.kind == "join" then
			node.left = tokensStillHeld(node.left, takenBack)
			reindexTokens(net, node)
		else if node.kind == "group" then
			// A token reaching a fold is not made of facts, but the readings it folded are.
			node.left = tokensStillHeld(node.left, takenBack)
			for token in node.left
				token.readings = readingsStillHeld(token.readings, takenBack)
			end for
		end if
	end for
	net.derived = []
	for claim in net.derivedByClaim.indexes
		net.derived.push net.derivedByClaim[claim]
	end for
	// A fold's value can move when a reading leaves, so every fold is worked out again from what is
	// left - once each, when the walk is done.
	refreshGroups(net)
	return gone.len
end function

Rete.hold = function(items)
	"Holds exactly these facts: the ones that left are retracted with what stood on them, the ones that arrived are added. Answers how many of each."
	held = {}
	for item in items
		held[claimKey(self.triples, item)] = item
	end for
	left = []
	for claim in self.given.indexes
		if not held.hasIndex(claim) then left.push(self.given[claim])
	end for
	arrived = []
	for claim in held.indexes
		if not self.given.hasIndex(claim) then arrived.push(held[claim])
	end for
	retracted = 0
	if left.len > 0 then retracted = self.retract(left)
	added = 0
	if arrived.len > 0 then added = self.add(arrived)
	return {"retracted": retracted, "added": added}
end function

Rete.forgetBefore = function(names, value)
	"Drops the tokens waiting on a number below the one given, for whichever of these variables they settled: the caller is saying that no fact about anything it spoke of below that will arrive again, so a token that bound one has nothing left to meet. Answers how many went."
	forgotten = 0
	for node in self.betas
		// A fold's own token is not one a fact can meet, and it holds the conclusions its group has
		// to be able to withdraw: it stays whatever the caller says.
		if node.kind != "join" then continue
		kept = []
		for token in node.left
			if settledBelow(token, names, value) then
				forgotten = forgotten + 1
			else
				kept.push(token)
			end if
		end for
		if kept.len == node.left.len then continue
		node.left = kept
		reindexTokens(self, node)
	end for
	return forgotten
end function

settledBelow = function(token, names, value)
	"Says whether a token has settled one of these variables to a number below the one given, which is what a caller closing part of a chain says will not be spoken of again."
	for name in names
		if not token.binds.hasIndex(name) then continue
		bound = token.binds[name]
		if not (bound isa number) then continue
		if bound < value then return true
	end for
	return false
end function

dropConclusion = function(net, claim)
	"Forgets that a fact was concluded, for one now held for another reason: an entry with no reason is not a conclusion. The derivation is set aside rather than thrown away, since taking the caller's fact back makes it a conclusion again."
	// Nothing was concluded under this claim, which is the usual case for a fact arriving: the
	// list is only touched when there is an entry to take out of it.
	if not net.derivedByClaim.hasIndex(claim) then return
	entry = net.derivedByClaim[claim]
	net.derivedByClaim.remove(claim)
	kept = []
	for existing in net.derived
		if claimKey(net.triples, existing.fact) != claim then kept.push(existing)
	end for
	net.derived = kept
	// What stood on it is left in the index: every reader looks the claim up before using it, so
	// a list that still names it finds no conclusion there. Pruning those lists was written and
	// made no check fail, so it is not here.
	if entry.reasons.len > 0 then net.setAside[claim] = entry
end function

setAsideReason = function(net, claim, rule, supports)
	"Keeps a derivation of a claim the caller already holds, so taking their fact back hands it to the chain rather than out of working memory."
	// The fact a restored conclusion speaks for is the caller's, and the reasons are the chain's:
	// a rule that concludes the same claim twice is kept once, by the rule and the facts it joined.
	if not net.setAside.hasIndex(claim) then
		net.setAside[claim] = {"fact": net.claims[claim], "reasons": []}
	end if
	entry = net.setAside[claim]
	for known in entry.reasons
		if sameReason(known, rule, supports) then return
	end for
	entry.reasons.push({"rule": rule, "supports": supports})
end function

restoreConclusion = function(net, claim)
	"Hands a claim the caller had also claimed back to the chain, keeping the reasons whose facts are all still held; answers whether any was, since otherwise the fact does leave."
	entry = net.setAside[claim]
	kept = []
	for reason in entry.reasons
		if reasonStillHeld(net, reason) then kept.push(reason)
	end for
	net.setAside.remove(claim)
	if kept.len == 0 then return false
	net.given.remove(claim)
	restored = {"fact": net.claims[claim], "reasons": []}
	net.derivedByClaim[claim] = restored
	net.derived.push(restored)
	// The reasons come back the way drawing the conclusion kept them: the entry is there again,
	// so the one call that records a reason records these, index of what stands on it and all.
	for reason in kept
		justify(net, claim, reason.rule, reason.supports)
	end for
	return true
end function

reasonStillHeld = function(net, reason)
	"Says whether every fact a reason stood on is still in working memory."
	for support in reason.supports
		if not net.claims.hasIndex(claimKey(net.triples, support)) then return false
	end for
	return true
end function

loseSupport = function(net, claim, gone, takenBack, pending)
	"Takes a claim out of every reason that stood on it, and queues the conclusions left with no reason at all."
	if not net.conclusions.hasIndex(claim) then return
	for concluded in net.conclusions[claim]
		if gone.hasIndex(concluded) then continue
		if not net.derivedByClaim.hasIndex(concluded) then continue
		entry = net.derivedByClaim[concluded]
		kept = []
		for reason in entry.reasons
			if not reasonUses(reason, takenBack) then kept.push(reason)
		end for
		if kept.len == entry.reasons.len then continue
		entry.reasons = kept
		if entry.reasons.len == 0 then
			// A fact the caller added is still held whether or not a rule concludes it any more,
			// and stops being a conclusion of the chain; anything else leaves with its reason.
			if net.given.hasIndex(concluded) then
				dropConclusion(net, concluded)
			else
				pending.push(concluded)
			end if
		end if
	end for
end function

reasonUses = function(reason, takenBack)
	"Says whether a reason stood on any fact that was taken back."
	for support in reason.supports
		if takenBack.hasIndex(support) then return true
	end for
	return false
end function

factsStillHeld = function(items, takenBack)
	"The facts among these that were not taken back."
	kept = []
	for item in items
		if not takenBack.hasIndex(item) then kept.push(item)
	end for
	return kept
end function

readingsStillHeld = function(readings, takenBack)
	"The readings among these whose facts are all still held, since a reading that used a fact taken back is no reading."
	kept = []
	for proof in readings
		used = false
		for fact in proof.facts
			if takenBack.hasIndex(fact) then
				used = true
				break
			end if
		end for
		if not used then kept.push(proof)
	end for
	return kept
end function

tokensStillHeld = function(tokens, takenBack)
	"The tokens among these whose facts are all still held, since a match that used a fact taken back is no match."
	kept = []
	for token in tokens
		used = false
		for fact in token.facts
			if takenBack.hasIndex(fact) then
				used = true
				break
			end if
		end for
		if not used then kept.push(token)
	end for
	return kept
end function

// ── Saying where a derivation came from ─────────────────────────────────────
// A forward chain knows what it added and why, because the token carries the facts it joined
// and the production carries the rule. The lines below read the way a proof tree does: the
// fact, the rule that concluded it, and under it the facts its body stood on.

explainInto = function(net, fact, indent, lines, seen)
	"One fact's line, then the lines of what its rule's body stood on."
	claim = claimKey(net.triples, fact)
	entry = null
	if net.derivedByClaim.hasIndex(claim) then entry = net.derivedByClaim[claim]
	if entry == null then
		lines.push(indent + fact.text + "  => fact")
		return
	end if
	// The reason is named the way a withdrawal names it: a rule read from a file is a plain map
	// with no text of its own, and reading one here crashed.
	lines.push(indent + fact.text + "  => rule " + saidRule(entry.reasons[0].rule))
	if seen.hasIndex(claim) then return
	seen[claim] = 1
	for support in entry.reasons[0].supports
		explainInto(net, support, indent + "  ", lines, seen)
	end for
end function
