* Generate a tokenizer and parser from the BNF.
* Need a syntax highlighter for the BNF grammar.
* Create submodule packages for the syntax highlighter, `repl` library, and BNF parser.

* Complete the set of operations, in the order worth building them:
    1. `is-number`, `is-text` -- the type tests that finish the boolean set. They take one
       field, so the constraint call shape has to allow a unary call first; constraintOf
       enforces two fields today.
    2. `starts-with`, `ends-with`, `contains` -- text predicates, two fields, domain-gated by
       the schema so they stay off numeric fields.
    3. what else? min, max, count -- decide once the binding-goal shape has been used enough
       to say whether a third field is the right call form.

# Gaps against lisp-expert

The sibling at `~/projects/lisp-expert` (Cog-Lisp on Pharo) does six things this program cannot,
and one (a built-in `inherits?`) that a rule already covers here; [lisp-expert.md](lisp-expert.md)
reviews it against both trees as they stand. Listed by value, with the questions each one would
answer. **The examples are how a line would read once the work lands — none of them parses
today** — and the shape of each is the sibling's, since its semantics are the ones worth copying.

* **A conclusion holds while its supports do.** Value: highest, and the only item here that is a
  wrong answer rather than a missing question. Both directions stamp a conclusion with the *first*
  support's `@` (`src/rete.ms:457-470` `conclusionOf`, and the same loop in `src/triples.ms` around
  line 1587), so a rule that joins an hour of frost to an hour of rain answers for the frost's hour
  and cannot be found from the rain's. The sibling does it from the supports: intersect every
  support's intervals, take their hull when they never meet, union the firings, and join windows
  that touch (`expert/forward-chaining.lisp:455-536`), which is what makes one derived fact hold
  over a run of hours instead of naming one of them. Its hull is a compromise — nothing proves the
  road was icy across the whole span — but it is a span a reader can see and question, where a
  first-support stamp is a claim about the wrong hour.

  ```prolog
  // today both conditions take every hour's reading: a rule cannot name a moment
  has-icy-road(?p, yes) => and(has-temperature-2m(?p, ?t), less-than(?t, 0),
                               has-precipitation(?p, ?mm), greater-than(?mm, 0))

  ? has-icy-road(berlin, yes) @ 2026-11-22 05:00   // the hour the rain fell
  ? has-icy-road(berlin, yes) @ ?when             // the window, [01:00, 06:00] here, end exclusive
  ? has-freezing-hours(berlin, yes) @ ?when       // the whole run of cold hours, as one span
  ```

  The storage is why this is not a one-line fix: a fact is keyed by its whole line, `at` included
  (`sameClaimAt`, `src/triples.ms:334-350`), so a computed window cannot go in the field the claim
  is keyed by without one conclusion becoming several facts. [lisp-expert.md](lisp-expert.md) §4
  prices the three shapes. Effort: medium for the computation and a side table, large if the file
  format changes; `src/triples.ms`, `src/rete.ms` and `src/knowledge.ms`'s writer.

* **A moment a rule body can name.** Value: high, and it is the other half of the item above. A
  rule's head and conditions are written bare and an annotation there is refused
  (`src/knowledge.ms:583`), so a condition takes a timed fact without saying which moment it
  matched, and a negation cannot be scoped to an hour at all: `not(...)` is proved against the
  session as it stands. The sibling evaluates a whole query at a parameter (`with-time`,
  `eval-query-at`) and offers `valid?`/`at` as goals inside a body, so a rule means something at a
  time.

  ```prolog
  // the rule reads at the moment the question asks about, every condition with it
  is-dry-cold(?p) => and(has-temperature-2m(?p, ?t) @ ?now, less-than(?t, 10),
                         not(has-precipitation(?p, ?mm) @ ?now))

  ? is-dry-cold(berlin) @ 2026-11-22 01:30
  ? is-dry-cold(?p) @ ?now     // with has-time(session, ?now) settling it, as it does now
  ```

  Two ways to say it, and either is enough: `@` on a condition, as above, or a query-wide moment
  the whole body is evaluated at (`--as-of`, or a session setting), which is the sibling's shape
  and needs no grammar change at all. A question's clock is already pinned once per question
  (`beginQuestion`), so `?now` in two conditions of one body agrees. Note the grammar work: a
  condition is a call of exactly two fields today, so this is the first annotation a rule has ever
  carried. Effort: medium; `src/triples.ms`'s `unifyAt` and `proveGoals`, and `src/knowledge.ms`'s
  rule reader.

* **`count` and `sum`.** Value: high, and it is the most conventional thing on this list. There is
  arithmetic over a value now (`add`, `subtract`, `multiply`, `divide`, `round` in a constraint
  field), but nothing counts or totals what a body found, so a whole class of question the
  weather vocabulary invites has no rule behind it. The sibling has `(count ?n <goal>)` and
  `(sum ?total ?value <goal>)`, nested inside one another, in both directions, no matches giving
  zero and the minimum confidence across the matches.

  ```prolog
  // six or more hours below freezing is a day the roads get salted
  needs-salting(?p, yes) => and(count(?cold, and(has-temperature-2m(?p, ?t) @ ?w, less-than(?t, 0))),
                                greater-than-or-equal(?cold, 6))

  ? needs-salting(berlin, ?answer)
  ? has-rain-total(berlin, ?mm)          // sum over the day's readings, not the day's highs
  ```

  Both take one sub-body, as the sibling's do — `count(?n, <goal>)`, `sum(?total, ?value, <goal>)`
  — so a count over two conditions nests `and` inside it, which is the shape a condition that
  carries a body already has in `not`.
  Effort: medium; `src/triples.ms`'s condition reader and `proveGoals`, plus a group in
  `src/rete.ms` where the outer binding forms one total per token.

* **A certainty that can be inconclusive, and two derivations that combine.** Value: high for the
  first half, medium for the second. A `~ n%` reading currently propagates as the weakest link and
  `/why` and `/conflicts` report it, but no confidence decides a match: a 15% reading is an answer
  with a percentage beside it, and nothing can ask for the ones actually believed. The sibling's
  threshold is a third truth value — a fact below it answers neither the claim nor its negation —
  and `combine-cf` merges two derivations of one claim instead of listing them as a conflict.

  ```prolog
  // a rule's own certainty, if rules get one; today a head cannot carry an annotation
  has-frost-risk(?p, high) ~ 70% => and(has-temperature-2m(?p, ?t), less-than(?t, 2))
  has-frost-risk(?p, high) ~ 55% => and(has-precipitation(?p, ?mm), greater-than(?mm, 0))

  ? has-precipitation(berlin, ?mm)        // a 15% reading: held, not believed, no answer
  ? not(has-precipitation(berlin, ?mm))   // and no answer here either - the third value
  ? has-frost-risk(berlin, ?r)            // one claim at 86.5%, not two lines and a /conflicts entry
  ```

  The order that pays: a floor that decides truth first (no arithmetic, and it changes what an
  answer means), then consensus across derivations (the sibling's `combine-cf`, a few lines of
  arithmetic), then rule CFs. Negative evidence — a `~ -60%` conclusion making `not` succeed — is
  the mechanism for concluding a thing is not the case, and it comes after all three. Effort:
  small for the floor, small-medium for consensus (`mergeAnswer` and `src/rete.ms`'s claim key,
  which includes the confidence today and would have to stop).

* **Absence in the forward chain.** Value: medium, and it is a hole a reader can fall into. A rule
  whose body holds `not(...)` is left out of the network, and `/forward` warns which predicates
  backward chaining still answers rather than deriving them (`forwardLeftOut`, `src/session.ms`),
  while the search answers through them as it always does. The sibling's forward chain handles
  negation, so both directions agree on the same knowledge base.

  ```prolog
  ? is-only-child-of(?x, ?y)     // the search answers, as it does now
  /forward                       // ...and today names the predicates it could not chain
  /forward is-only-child-of      // once it runs, every only child in the session
  ```

  Effort: medium-large: a negation node that notices when a fact arrives that makes an absence
  false, which is the one place where a chain that only adds stops being enough.

* **A built-in `inherits?` and OAV frames.** Value: low-medium, and the weakest item here, because
  the walk is a rule away: `subclass-of(?x, ?z) => and(subclass-of(?x, ?y), subclass-of(?y, ?z))`
  is a recursive rule this solver already handles (`test/recursion.ms`), so a chain of stored
  classes can be queried today. What the sibling adds is `has-class`/`subclass-of` as engine
  vocabulary with a built-in `inherits?` and `superclasses`/`instance-class` beside it, plus an
  object-attribute-value store and its `oav->spo`/`spo->oav` conversions. None of it makes a fact
  knowable that a rule cannot; it shortens the vocabulary and gives frames a home.

  ```prolog
  // works today, as a rule
  subclass-of(?x, ?z) => and(subclass-of(?x, ?y), subclass-of(?y, ?z))
  subclass-of(berlin, city)
  subclass-of(city, place)
  ? subclass-of(berlin, place)      // the chain, proved by the rule above

  // what a built-in inherits? would add: the same chain asked without the rule
  ? inherits?(berlin, place)
  ```

  Effort: small for the goal, medium for the frame store; both are conveniences, so this is the
  item to drop when time is short.

* **Salience, last.** Value: low, and only for explanations. Rules here are pure and monotone, so
  two rules that conclude the same claim are both kept and nothing is lost by firing them in
  arrival order — but nothing prefers the specific rule to the general one either, so a proof
  names whichever arrived first. The sibling orders activations by salience, then specificity,
  then recency. Specificity alone (the number of a rule's body conditions) would be the cheap
  version and needs no rule metadata.

  ```prolog
  // both conclude the same claim; which reason a reader is shown is the question
  has-road-hazard(?p, yes) => and(has-temperature-2m(?p, ?t), less-than(?t, 0))
  has-road-hazard(?p, yes) => has-precipitation(?p, ?mm)
  /forward has-road-hazard       // the frost rule first, once specificity decides
  ```

  Effort: small for the comparator, medium for the rule metadata a `~`/`:salience` line needs.

Two items already below are the rest of the difference and are not repeated here: memoization and
the provider layer's retry and cache, both under `# Much Later`.

# Later

* Spike: Bringing an Ollama embedding model into MiniScript.
* Spike: Bringing an Ollama chat model into MiniScript.
* Match predicate names based on some kind of similarity search, e.g. `has-sex` should match to `has-gender`.  Use the match if its confident, otherwise create a new fact.

* **A provider declaration a third-party tool can write.** Value: high for anyone authoring a
  provider outside this repository. The interpreter's bundled `grfon` does read and write a
  declaration: ipwho.is, the one map that is a pure literal, went through `toGRFON` and `parse`
  unchanged once four things were handled. A list of one value has no spelling (`{city}` reads as
  `city`), so a part that is a list is wrapped when a lone value is written; an empty list and an
  empty map are both `{}`; `true` and `false` are not read as booleans, since a service's own
  parameter may be the word, so a declaration writes 1 and 0; and two collections side by side read
  as one, so fact lines need `;` between them and `toGRFON`'s readable spelling only round trips in
  its compact form. What stopped the other two maps is that they are not big literals but small
  maps composed by code - geocode.maps.co builds three replies from one `replyShape()` over a
  22-line fact list, and Open-Meteo builds twenty-four endpoints from one `weather()` helper over
  shared parameter records - so a document would spell every shared part out again on every
  endpoint, turning 392 lines of map into a few thousand. A data format earns its keep once a
  document can name a group and use it again, or once a generator owns the expansion - the shape
  that would do it, and geocode.maps.co worked out in it, are in docs/provider-documents.md.
  Effort:
  medium for a reader and writer beside `declared.ms` (about 120 lines, and the four rules above
  are its whole difficulty); large for the format change that would let the other two follow.

# Much Later

* **Reassess memoization (tabling), with a measure of when it pays and a cache that ages.** Value: high on a
  multiply-connected knowledge base, invisible on today's. A diamond-shaped chain under the ordinary
  `ancestor-of` rule answers 12 to 36 facts while time multiplies about fivefold a step (26 ms to 17 s for 4
  to 12 diamonds), so one `(goal, bindings)` is proved once per path: O(n²) distinct keys, 2ⁿ derivations.
  Two things come before the cache. A counter in `proveGoals` beside `goalKey` that says how often one
  goal-and-bindings is re-proved in a query - off by default, printed under `--verbose` - so a table is added
  where the count says it pays, starting with ground and variant subgoals, which repeat most and key
  cheapest. And a cache that decays by itself: entries expire after a number of queries, the table is capped
  with the least recently used dropped, and any change to the facts or rules (a service reply, `/undo`, a
  replacement) bumps a generation that empties it, so a session that grows cannot be answered from a world it
  no longer holds. What a cache must not do: keep the `[]` an ancestor-guard prune returns (that means "on this
  chain", not "unprovable"), serve a shallow result to a deeper question, or settle negation - tabling moves
  negation as failure toward well-founded semantics, so the depth-reads-as-false case pinned in `test/proofs.ms`
  has to be revisited when it lands. Effort: medium for the counter, large for the table; all of it in
  `src/triples.ms`.

* **Provenance where answers are read.** Value: high. The proof tree prints `fact` for every leaf
  (`src/triples.ms`, `reasonText`) while the whole staleness story hangs on which fact and which
  day, so `--verbose` hides the thing a reader needs. A tree line naming the service and day, and
  a plain `2 of 3 from services` under an answer, would show it. Effort: small-medium; the
  matched fact has to be carried into the reason.
* **An age ceiling for readings (`--max-age`).** Value: high, it finishes the staleness rule.
  Every earlier day is equally stale today, so yesterday's coordinate and a 2024 reading are both
  used once nothing can refresh them. Effort: small-medium; a day count on the session and a
  refusal in `staleFacts`/`askGoal` when nothing fresh can be had.
* **A lint test over the shipped declarations.** Value: medium-high, cheap insurance. Every
  `provides` entry should be askable: each `from` field has a request parameter, the reply can
  produce the declared fact, no entry collides with another, and the same predicate is not
  declared twice by one endpoint. Effort: small; one case in `test/providers.ms`.
* **Per-service switches and ordering.** Value: medium. `--offline` is all-or-nothing and registry
  order is the literal list in `src/main.ms` (and now in `src/notebook.ms`), which decides who is
  asked first now that a failure falls through. `--without geocode.maps.co`, or an order declared
  by the domain, makes priority a user decision. Effort: small.
* **Retry transient failures, and cap the calls.** Value: medium. One attempt per request is
  remembered for the whole run, so a single 429 or 5xx costs the question its answer, and
  `providerCalls` has no idea which failures are worth repeating. Effort: small-medium; a retry
  with a short backoff for retryable statuses, plus a per-run call budget.
* **Notebook parity: a `/providers` listing.** Value: medium. A notebook asks the maps only after
  a cell runs `/online` now, but nothing lists what a session could ask, what it has asked, or how
  old each reading is - `/facts` is the only way to see a `# source day`. Effort: medium; one
  command reading `session.providers` and `session.providerCalls`.
* **Persist attempts with the session.** Value: medium, a design decision worth arguing first.
  `providerCalls` lives in the session map and dies with the process, so `/save` then `/load`
  re-asks everything while `/undo` forgets a request only within the run. Effort: medium; a saved
  calls file beside the facts, with the same reload rules.
* **A fetch for the moment the question asks about (`--as-of`).** Value: medium, and narrower than
  it was when this was written: a question can now name a moment or a window, and work one out
  from the clock, so the asking side is done (`docs/wiki/kb-grammar.md`, "When a fact holds"). What
  is left is the fetching side - a forecast is asked for the next hour whatever the question
  meant, so the session answers about 15:00 by fetching 05:00 and saying nothing matches. The
  design: a declaration whose request fields can take a moment beside coordinates, and a question
  whose `@` is passed down to the request rather than only matched against its answer. Effort:
  large; `src/providers.ms`, `src/services/declared.ms` and the three shipped maps. The rule-side
  half is the second item in `# Gaps against lisp-expert`.
* **A "declaring a service" page in the wiki.** Value: medium-high for anyone else. `provides` is
  described only inside the three `docs/api` pages, and wiki step 05 is about domains, so the
  pattern - map, `provides`, request fields, reply reading - has no guide of its own. Effort:
  small; one page, with a local service as the worked example.



# Hyperspace

* New facts, or changes to facts, should cause a forward-chain that updates dashboard widgets.
* How to attach MCP servers, or harvest new facts from documents?
* Auto-complete on known terms from the Assistant.
* Chat bubbles should have little icons to copy contents to Markdown.
* Multi-line user input textbox. It should expand on its own as needed.
* Syntax highlighting in the Assistant activity.
* 2 competing language models: 1 that proposes new subjects, predicates, and objects, and another that defends the knowledge base and suggests existing S-P-O components.
* An LLM-powered assistant chat with 1 tool: the expert system itself.

* Discovery system:
```prolog
available-predicate(?predicate)
predicate-description(?predicate, ?description)
predicate-argument(?predicate, ?position, ?type)
predicate-example(?predicate, ?example)
provider-supports(open-meteo, weather-forecast)
provider-produces(open-meteo, has-temperature)
```

* Predicate descriptors:
```json
{
  "name": "has-temperature",
  "description": "Associates a location or observation with a temperature.",
  "arguments": [
    {
      "position": 0,
      "type": "LocationOrObservation"
    },
    {
      "position": 1,
      "type": "Temperature"
    }
  ],
  "effects": [],
  "examples": [
    "has-temperature(dallas, 72)"
  ]
}
```

Semantic similarity between input predicate and actual predicate?

* Proposing graph additions:
```user
I think I might setup 2 LLM agents: one that will read a document and propose facts that fit into the graph.  A graph "attacker".  A second agent as a graph "defender": it receives the proposals and comes up with reasons to use existing subjects and predicates, or proposes simpler triplets.  That paired with the syntax validation enforced by the engine might ease the problem.  Setup the whole thing like a kind of mini-agentic loop.
```

```claude
This is a sound design, and it matches the structure we've been discussing: the attacker nominates, the defender expresses preferences (reject, prefer existing, simplify), and the engine's validators make the final call. The deterministic layer stays the referee, which is the part that matters most.

A few things will decide whether it works:

**The defender needs tools, not just reasoning.** If it only sees the proposal and argues from the prompt, it will hallucinate justifications for reusing a subject it can't actually see. Give it graph lookups (nearest entities, nearest predicates, the existing edges on a candidate node) so every "use this instead" claim is grounded in something retrievable. Better still, have it choose among retrieved candidates, with "none fit" as an explicit option, instead of generating freely.

**Watch for over-collapse.** A defender rewarded for simplification will eventually merge things that shouldn't merge, like two different people with the same surname or `increased` and `caused-increase-in`. You need a third outcome besides accept and rewrite: "keep as new, with a reason," and the engine should log how often each outcome happens. If nearly everything becomes a rewrite to an existing predicate, you're losing information and the vocabulary will ossify.

**The two agents share blind spots.** If both are the same base model, they'll tend to agree on the same wrong merge. Different prompts help a little, and a different model for the defender helps more, but the deterministic checks and an occasional human audit of merges are what catch correlated errors.

**Bound the loop.** Cap the rounds (two or three is usually enough), and define convergence as "the defender's output passes validation," not "the agents agree." Otherwise you can get ping-pong where the attacker re-expands what the defender just compressed. If a proposal still fails after the cap, drop it or queue it for review rather than forcing it in.

**Prove the second agent earns its cost.** Before committing, try a single agent with retrieval-augmented prompting and validator feedback on the same documents. If that gets most of the way there, the pair adds latency for a small gain. Measuring first-pass validation rate, duplicate-node rate, and predicate vocabulary growth across both setups will tell you quickly.

One structural advantage of splitting the roles is that the attacker can stay generous and recall-oriented, since it no longer has to worry about shape. Extraction quality often improves when the model isn't also asked to normalize.
```


* Review the rest of the data provided by HyperSpace.  Is there anything else that would be useful to create a MiniScript-based fact provider for?
