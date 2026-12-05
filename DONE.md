# Done

Work that is finished, kept here for the reasoning as much as the result. [TODO.md](TODO.md) holds
what is still open.

# Finished items

* **A conclusion holds while its supports do.** Done in both directions on 2026-11-29
  (`conclusionWindow` in `src/triples.ms`, called by the search's `proveGoals` and the network's
  `conclusionOf`): intersect every support's window, take their hull when they never meet, and
  keep a lone reading's text as written. What is left of the sibling's rule
  (`expert/forward-chaining.lisp:455-536`) is `derived-intervals` and `merge-intervals` — union a
  rule's firings and join windows that touch, so a run of hours is one claim instead of one per
  hour. Its hull is a compromise — nothing proves the road was icy across the whole span — but it
  is a span a reader can see and question, where a first-support stamp was a claim about the
  wrong hour.

  ```prolog
  // a condition can pin its hour now (@ ?when); the conclusion still takes the hull below
  has-icy-road(?p, yes) => and(has-temperature-2m(?p, ?t), less-than(?t, 0),
                               has-precipitation(?p, ?mm), greater-than(?mm, 0))

  ? has-icy-road(berlin, yes) @ 2026-11-22 05:00   // the body read at 05:00, where nothing stands
  ? has-icy-road(berlin, yes) @ ?when             // the window, [01:00, 06:00] here, end exclusive
  ? has-freezing-hours(berlin, yes) @ ?when       // the whole run of cold hours, as one span
  ```

  A written hour is the hour the body reads, not a filter on the hull the unfiltered answer carries:
  asking about one hour of a hull is a different question from asking what the hull was, and the
  body has to have read that hour for it to answer.

  The storage is why this is not a one-line fix: a fact is keyed by its whole line, `at` included
  (`sameClaimAt`, `src/triples.ms:334-350`), so a computed window cannot go in the field the claim
  is keyed by without one conclusion becoming several facts. [lisp-expert.md](lisp-expert.md) §4
  prices the three shapes. Effort: medium for the computation and a side table, large if the file
  format changes; `src/triples.ms`, `src/rete.ms` and `src/knowledge.ms`'s writer.

* **A moment a rule body can name.** Done 2026-12-02: `@` on a condition, so
  `is-dry-cold` above reads as written — `@ ?now` settles one hour for the conditions that name it,
  and `not(... @ ?now)` scopes a negation to that hour. Both body readers take it, and `atAllowed`
  is gone with the flag it threaded; `unifyAt` needed the alias fix the section below describes.
  A question names one hour for the whole body
  (`? damp(berlin, ?a) @ 2026-11-22 19:30`), and `matchingRules` reads each condition that names no
  moment of its own at that hour (`askedHour`, `bodyAt`), so a body reasons over the hour asked
  for rather than concluding a window its two hours span and being filtered afterwards. A condition
  that names its own keeps it, a negation's body and a choice's alternatives are the same body, and
  a question with no `@` still takes whichever hour answers. A fold's own body is read at that hour
  too (`foldAt`, `pinnedFold`), since a count, a total or a max is over the body the rule stands
  on, and its answer stands on the readings that body proved, so a body that is only a count
  holds for the hours it counted and answers when the question names one.
  A `?` line that is only a body names one after the body, where a goal would carry it
  (`? and(...) @ 2026-11-22 18:30`, read by `parseBodyLine`), so every condition reads at that
  hour and the day's other readings are not answers. A variable there names each reading's own,
  as it does on a goal, and so names none.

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

# The parity plan's settled steps

1. **A constraint whose last field is a body.** `isConstraint` gains `sum`, `count`, `max`; but
   `constraintOf` must stop requiring two fields and read the tail with `parseBodyPart`, the reader
   `not(...)` and `or(...)` already go through. `splitTopLevel`'s bracket counting already keeps a
   nested body's commas apart, so the split is the smaller half.
   Effort: medium; `src/triples.ms`'s `constraintOf` and `isConstraint`.

2. **Settle it where the facts are.** `applyConstraint(constraint, binds)` is pure over bindings —
   no facts, no rules, no depth — so an aggregate cannot live there. It belongs in `proveConditions`
   beside the `Not` branch, which is the only condition that already reaches a sub-body, and it must
   decrement depth the way that branch does or a rule joined to itself will not terminate.
   Effort: medium; `src/triples.ms`'s `proveConditions`.

3. **Renaming and the head check.** `standardizeApart` copies a rule per use through
   `renameConstraint`; an aggregate holds a body and a variable of its own, so both have to be
   renamed or two uses in one proof share `?total`. This has already bitten once: `renameTriple`
   rebuilt a condition from its three fields, so a condition's `~` vanished on every use until it
   was made to carry its annotations. `settles` must say the first field is one the
   constraint settles, or `addRule`/`unboundVars` refuse a head the body has in fact bound — the
   hole `years-since` and `equal` already fill.
   Effort: small-medium; `renameConstraint`, `settles`, `varsIn`.

4. **The missing-fact report. Settled 2026-12-02.** `bodyRequirements` mirrors `proveConditions`
   for the "a solution would need one of these" panel; a fold with no value now reports its own
   body's requirements, so the panel names the facts one level down. It also dropped the
   "no proofs" stop, which was hiding what a sum that folded nothing left for the conditions
   after it.
   Effort: small-medium; `bodyRequirements` in `src/triples.ms`.

5. **Log-space. Settled 2026-12-02, with `log-sum-exp`.** `add`/`multiply` on probabilities
   underflow long before a document's worth of slices; doc-dbn keeps every forward, backward,
   Viterbi and EM step in log-space with `LogSumExp` for exactly this. Either `log`/`exp` join the
   call names, or the honest one — a `log-sum-exp` aggregate, since summing logs and
   exponentiating is not the same total.
   What landed is the honest one: `equal(?log, log-sum-exp(?each, <body>))` adds the logs, scaling
   each to the largest, so a mass far below the smallest double still adds up. Both directions are
   calls shaped like the arithmetic, their second field a base, the word `e` or a number: a file of
   plain probabilities takes the log itself with `log(?p, e)`, and `exp(?lp, e)` brings a log back
   to the probability it stands for, so a posterior is reported as one. Normalizing in log space is
   a `subtract`. A two-slice
   chain built that way answers the filter's own numbers: alphas of 0.333, 0.312 and 0.168 with a
   mass of 0.813, and posteriors of 0.4096, 0.3838 and 0.2066, which add to 1.
   A 400-slice chain is where the fold earns its name: the plain filter's product underflows to
   zero at slice 324, while the chain stepped through the KB answers log alphas of -920.17,
   -919.58 and -919.83 at slice 400, a log mass of -918.73 that matches an independent log filter
   to 1e-13, and posteriors of 0.2381, 0.4286 and 0.3333 that a normalized probability filter
   agrees with to the last digit. The mass itself is below a double by then, so only its log
   carries it, which is the point. Cost: 16.9s for the 400 slices asked one row at a
   time, about 42ms a slice; the entry below on what a chain slice costs measures one a query.

8. **Argmax, for decoding. Settled 2026-12-02, with `max`.** `max` keeps only the proofs that tie
   at the top, so the winning proof's own bindings are settled beside the score and a traceback is
   ordinary questions, one slice at a time. No fourth field, and nothing written down and matched
   again: reading the winner back by score fails where `?each` is worked out per proof, since the
   product is no fact's to match, and float equality would be deciding it.

# The folds as values

## What adding sum, count and max would take

**The shape.** An aggregate is a *value*, not a constraint: two fields, the second a body, and
`equal` is what binds the total - the division `add(a, b)` already follows. Settled 2026-12-02.

```prolog
equal(?total, sum(?each, <body>))   // ?total is the sum of ?each over every proof of body
equal(?n, count(<body>))            // ?n is how many proofs body has
equal(?best, max(?each, <body>))    // ?best is the largest ?each any proof of body gives
```

All three are built, and `max`'s argmax is the fold's: it keeps the proofs that tie at the top, so
the winner's bindings come with the score (item 8). The body is read by `parseBodyPart`, so an
aggregate nests the way `not(...)` does and can hold `and(...)`, `or(...)` and another aggregate.

**Where it settles.** Not in `applyConstraint`, which never sees a fact, and not in `evaluate`
either, which is handed a term and bindings and no facts to range over. `proveConditions` calls the
sub-body's `proveConditions` at the depth it was given — the `Not` branch is the template, since
`proveGoals` has already taken one off for a rule's body — then folds the bindings it gets back: the
sum of the substituted `?each` over every proof, and the count of proofs.
The fold is arithmetic on `constraintValue`, so a call in `?each` is worked out per proof, which is
how `equal(?term, multiply(?before, ?transition))` in the sum's body puts a number in reach of the
sum.

**What the proof tree shows.** `not(...)` adds no step, because an absence has no derivation.
A sum has one — the aggregate — but its sub-body's proofs are the reasons it holds, and a tree that
printed all of them would print every path through the chain. The choice is a single step naming
the total and how many proofs it folded, with the sub-body reachable behind it, or the whole fold
drawn out. Prefer the first: the tree is read by a person, and the aggregate is the derivation.

**No matches.** `sum` over nothing is 0 and `count` over nothing is 0 — both are answers, since a
body with no proof is a body that contributed nothing. `max` over nothing is not an answer at all,
and the branch should end rather than bind 0, which is the same rule a comparison follows when a
side is not a number.

**Two smaller places.** `Rule.text` prints `condition.text`, so a new class with one is all that
needs there; and a constraint line with a value in every field is answered true or false today,
where a fully-ground `sum(3, ...)` is not a truth and should be refused with a reason.

**What it does not buy.** Parameters still have to come from outside. Baum–Welch re-estimates a CPT
until it stops moving, which is a loop over the whole sequence writing facts back; the search is
monotone and has no loop, so learning stays a host-language job around `/load-facts` — as it is in
doc-dbn, which trains once and saves a binary. Parity here means *running* a given DBN, not fitting
one.

## What landed: sum, max, count and log-sum-exp, as values

Done 2026-12-02. `equal(?total, sum(?each, <body>))`, `equal(?best, max(?each, <body>))` and
`equal(?n, count(<body>))` — values beside `add(a, b)`, never constraints, so every call still
reads `name(a, b)`.

* `src/triples.ms`: `Sum` and `Max` (`each`, `body`) and `Count` (`body`), `isFold`, `readFold`
  (one reader for the shape a sum and a max share) and `equalSide` (the body read by
  `parseBodyPart`, so a fold nests), `foldOf`/`foldWays`/`foldTotal`, and one branch each in `proveConditions`
  and `bodyRequirements`. What `foldOf` finds is a fold either way, so `proveConditions`, the rete's
  skip and the reader never list the classes again. One proof's contribution is a line in
  `foldTotal` rather than a helper of its own.
* Both sides of an `equal` may fold, and then the totals are compared with each other:
  `equal(count(and(has-temperature-2m(?p, ?t), less-than(?t, 10))), count(and(has-temperature-2m(?p, ?w))))`
  holds where the two agree. `foldWays` returns the ways either shape holds (a total met by a
  value, or two totals meeting), and `mergeBinds` keeps only the bindings both ways agree on. `foldAt` pins every fold the `equal` holds rather than the first
  one it finds, so both bodies read at the hour a question names.
* Argmax is the fold's, not a fourth field: `foldTotal` keeps the proofs that tie at the top and
  returns their bindings, so `proveConditions` goes on under each winner's bindings and the term
  that gave the best value is settled beside it. Read back afterwards it would not work where
  `?each` is a product, which is the case decoding cares about; a free variable in the body makes
  the max the best of every subject, and names the one it came from.
* A fold may not nest inside `add`/`multiply`/`divide`: `evaluate` has no facts to fold, so
  `equalSide` refuses it where it is written, and `README.md` says so.
* `src/rete.ms`: a body folding was left out of the chain with its own reason (`foldReason`) in
  that change; the group node below is what runs it now. `bodyWays` returned the reason string
  rather than null, and `forwardLeftOut` says the reason the chain recorded instead of
  hard-coding `not(...)`.
* `src/session.ms`: a line that is a fold alone is refused, since only an `equal` gives a value
  somewhere to go.
* The missing-fact report reads a fold: `bodyRequirements` reports its body's own requirements
  when the fold has no value (a max over nothing), and a sum that folded nothing carries on into
  the conditions after it. `foldTotal` no longer returns a proof count, since nothing read one.
* Checks: `test/proofs.ms` (the fold, the count, the grouping, a written total checked, a value
  worked out per proof, a body of non-numbers, one non-number among them, a fold's body holding
  `or(...)` and a fold standing as one alternative of it; a max with the term that won it, a tie
  naming both, a value worked out per proof, no proof and a non-number; the report naming a max's
  body facts and carrying on past a sum of nothing; a log-sum-exp adding terms whose probabilities
  have already underflowed, the sum of logs beside it, no proof at all, the group by slice and the
  hour keeping it in log space; a log and its base, exp and the way back, a power that will not fit
  a double), `test/knowledge.ms` (the file lines, every
  `and(...)` round trip, the refusals, a max alone in a body, a log-sum-exp read back and refused
  inside a call and a log's base read back), `test/rete.ms` (a fold inside a fold's skip, once the group node ran folds),
  `test/session.ms` (a rules file end to end for sum, count and max, one folding both sides of an
  `equal` at the hour a question names, the closure skip, the refused
  typed lines, the fold report at the prompt, a grouped sum asked with its subject free, a
  log-sum-exp mass read from a rule file, a file of plain probabilities answering one, a posterior
  reported as a probability again, and a log or an exp answered where it is typed). 1868
  passing.
* The group node, for a sum and a count. The names the answer already holds ride down to the body
  (`namesOf`, a `shared` argument on `proveConditions`), and a fold groups its proofs by those the
  sub-body settles itself, leaving out the names `?each` reads since those are the value being
  added: `slice-weight(?s, ?total)` over a free `?s` is 12 and 100, not one total of 112. A group
  settles only the names it is grouped by, through the variables the question asked with, so a
  reading's own `?temp` is not the answer's to carry and an answer names its subject: `?s` free at
  the prompt answers `slice-weight(slice-1, 0.75)` and `slice-weight(slice-2, 0.125)`. A max is left
  out on purpose: it picks one winner over every proof and names the subject that won, which is the
  argmax item 8 settled, and `test/proofs.ms` still holds it to that. A grouped sum and a
  grouped count are both held to one answer per subject there, so the count cannot drift out of
  the group the sum keeps.
* Log space is the fourth fold. `equal(?log, log-sum-exp(?each, <body>))` adds values that are
  already logs, one term at a time and each scaled to the larger (`logSumAdd`), so a slice's mass
  is exact where the probabilities would have underflowed to nothing. A group starts with no term
  rather than zero, and over nothing the branch ends, since zero has no log to report. A sum of the
  same logs is a different number, which is why the fold is not one. The class survives a fresh copy
  of a rule and an hour (`renameTerm`, `pinnedFold`), where a fold rebuilt field by field would
  have quietly become a sum again — the hole the annotation fix closed once already.

* **The group node, in the forward chain.** Done 2026-12-02: a fold is a node of its own
  (`makeNode`, kind `group`), and its body is a subnetwork of its own - `addFoldChain` hangs the
  body's chain under the node, one chain per `or(...)` alternative, ending in a `proof` terminal
  that hands the reading back with the token it was read for. The node keeps the readings against
  that token and folds them with the search's own arithmetic: `foldRows` is the half of
  `foldTotal` from the max branch down, given the readings instead of proving them, so a group is
  grouped and added up the same way in both directions. It fires the value - `equalBinds` against
  the side the fold stands beside, then the chain's next node - one conclusion per group, grouped
  by the names the rule's head asks for (`namesOf(head)` passed where the search passes its
  `shared`). A sum, a count, a max and a log-sum-exp all move when a fact arrives or leaves, so
  the node remembers what each group concluded and, when the value moves or the group is gone,
  withdraws that conclusion (`withdrawGroup` → `Rete.withdraw`) before firing the new one. A group
  that reads the same is left alone, so its conclusion keeps its place in `net.derived`; a claim a
  support took with it is fired again even when the value reads the same (`stillHeld`). Taking a
  fact back drops the readings that used it (`proofsStillHeld`) and works every fold out again
  (`refreshGroups`, guarded by `net.refreshing` so a withdrawal it causes does not start the pass
  again), which is how a value that moves back concludes the old fact again.
* `withdraw` matches a rule by its text (`saidRule`), not by the object: `parseRule` builds a rule
  as a plain map with no `text` of its own, so a fold's node, holding the rule a file gave it,
  could not withdraw what that same rule drew. `headIsSafe` reads a fold's body now
  (`collectVars`), so a head may conclude what the body of a fold bound.
* Checks: `test/rete.ms` - a sum over one subject's readings, a log-sum-exp adding in log space, a
  count concluding one fact per group, the conclusion a moved value produced withdrawn while the
  group that reads the same is untouched, the old conclusion back when the fact is taken back, a
  max concluding the reading that won, the chain's own doc-dbn step (conditions before the fold,
  the fold meeting `add`, a condition after it) deriving both alphas, a fold inside a fold and a
  fold whose body asks for an absence still named, and a rule rebuilt from its text still naming
  its reason; `test/session.ms` - the fold rules a `/forward` used to name as ones it could not run
  are now the facts it derives (a total and a count per subject, and the one best that a max over
  every reading comes to when the rule names no subject to group by). 1896 passing, one failure
  older than this work (`an empty shellArgs still finds a file beside its module`).
* Parity is measured rather than claimed: on a two-slice, two-state chain the network's two
  `has-log-alpha(row-2, ?)` facts are the search's two `proveGoals` answers, to the six decimals
  they print (0.693147 and -0.306853), and the arithmetic behind them is the same `foldRows` on
  both sides. `explain` names a rule by the same text a withdrawal does (`saidRule`), which is
  what a conclusion drawn by a parsed rule needed: `rule.text` is a method a plain map does not
  have, and reading one there crashed.
* The cost, measured 2026-12-02 with the row the bench now carries (`bench/logchain.ms`'s fourth:
  the same TCP chain stepped through the network, a slice at a time, beside the search's own
  loop). Before the fix, a median of five runs at 40 slices: **257,973 microseconds a slice**
  through the network against 29,905 through the search, 8.6 times as much, and a slice walked
  `takeBack` six times, each rebuilding 219 facts and refiltering every memory, with 921
  `groupFire` calls a slice at 100 slices. The step also got dearer as the chain grew: a throwaway probe had 137 ms a slice at 20
  slices, 285 to 365 at 40 and 1,269 at 100, against the search's 34, 29 to 36 and 50, because
  each reading fired a value the next reading withdrew - about 54.5 x slices^2 readings walked a
  slice, since every call looked through all the readings the node held.
* What landed: the readings are kept on the token they were read for, and the node fires a token
  when the pass ends (`markDirty` queues it, `flushGroups` fires it once after `Rete.add` or a
  retraction's walk, draining what a withdrawal marks again). So a value is claimed once, with
  every reading the pass gave it, and no intermediate value is claimed and taken back. After: a
  median of five runs at 40 slices, **57,795 microseconds a slice against the search's 36,005**
  (1.6 times), 3.15 `groupFire` calls a slice and **no `takeBack` at all** - the churn is gone.
  The row is the before and after in one place: 20, 40, 80 and 100 slices came to 36,273, 57,795,
  118,768 and 159,586 microseconds a slice, where the search's stayed 31,752, 36,005, 31,766 and
  29,505 - and the old chain at 100 slices took 1,269 ms a slice, so the churn was most of it. What is left
  of the growth is the chain's own memories: every fact arriving is offered to every token
  waiting, and a chain's tokens grow with its slices, so a slice costs more as the chain lengthens.
  That is the network's shape rather than the fold node's firing, and cutting it would mean not
  keeping tokens whose slice is past. Measured 2026-12-02 by a throwaway probe that drops every
  token whose `previous-slice` is before the slice just added, which the chain's own knowledge says
  can never meet a fact again: a slice's cost falls to **0.69 times the search's own at 20 slices,
  0.53 at 40 and 0.49 at 80**, the tokens waiting at the joins fall from 8,302 to 124 at 40 slices
  and from 26,182 to 244 at 80, and a slice makes 4,317 joins instead of 2,481 at 40. The climb
  does not go away with them, though - a slice still makes 2,481 joins at 40 and 4,272 at 80 -
  because a token arriving walks the alpha memory of every fact of its shape, and those are the
  chain's facts, one set a slice. Cutting the tokens is the engine's own business only if the
  caller says which slices are closed, which is knowledge the chain has and the network does not;
  the rest is an index on the alpha memory and on the tokens, and TODO.md item 12 carries both.

* **An alpha memory a token can look up.** Done 2026-12-02, TODO.md item 12's second option: a
  memory keeps its facts twice - in the order they arrived, and under the value of their subject
  and of their object (`alphaRemember`, `listUnder`). A token that reaches a join having already
  bound one of the condition's fields reads only that value's list (`joinCandidates`,
  `settledValue`, `factsUnder`) - the subject's when it settled both, since either is the whole of
  what can join - and the memory as before when it has bound neither. A retraction rebuilds the
  two lists from what is left
  (`reindexAlpha`), since a list that still named a fact taken back would answer with it.
* What it is worth, medians of five runs in one stand: the network row comes to **36,127
  microseconds a slice at 40 slices against the search's 38,799**, from 57,208 against 29,611
  before, and **60,702 at 80 against 36,530**, from 115,758 against 33,952. A slice's joins fall
  from 4,317 to 1,877 at 40 and from 7,908 to 3,554 at 80, and the same alphas come out to the
  last digit.
* The climb is smaller and is not gone: 1.68 times the search's own from 40 slices to 80, where it
  was 2.02. What is left is the other direction. A fact arriving is offered to every token waiting
  at the node (`rightActivate`), and those lists grow with the chain's slices: the file's own step
  has 20,169 tokens waiting at `has-log-likelihood(?likelihood, ?evidence)` at 80 slices - a node
  whose memory holds three facts - so each `is-state` fact walks all of them, and the token each
  of those makes goes on to wait at the node after it. Indexing the waiting tokens by what they
  have bound is the mirror of this change, and TODO.md item 12 carries it beside the caller
  closing a slice.
* Checks: `test/rete.ms` - bill's two siblings among nine facts of the shape are the only ones the
  arriving parent fact meets (three joins, where a memory walked whole joins all nine), and the
  token that arrives after a sibling is taken back walks what is left (three joins, not four).
  Both fail with the memory walked whole, and both fail with the rebuild left out.

* **The mirror: a node's waiting tokens, keyed by what they bound.** Done 2026-12-02, the other
  direction the same item asked for: a token reaching a join is filed under the value it has
  settled for the condition's subject, else for its object, else among the tokens that have
  settled neither (`tokenList`, `tokenRemember`), so a fact arriving walks the tokens waiting on
  its own subject and object and those loose ones (`rightActivate`) instead of every token the
  node holds. A token taken back leaves a node's lists along with its waiting list, and the two
  are built again from what is left (`reindexTokens`), since a list that still named a token whose
  facts went would walk it.
* What it is worth: the network row comes to **16,756 microseconds a slice at 40 slices against the
  search's 37,696**, from 36,127, and **24,593 at 80 against 42,592**, from 60,702 - 0.44 and 0.58
  of the search's figure where the alpha memory alone left 0.93 and 1.66. A slice's joins fall from
  1,877 to 237 at 40 and from 3,554 to 355 at 80, so the two indexes together take them from 4,317
  and 7,908 to 237 and 355, eighteen and twenty-two times. The row is below the search at both
  sizes, which it has not been since the fold node landed.
* It has not stopped climbing. Joins a slice at 20, 40, 80 and 160 slices are 180, 237, 355 and
  595, and the tokens waiting 2,962, 8,302, 26,182 and 90,742: a token is still made for every
  match a fact makes and none is ever dropped, so the lists a later fact walks keep growing with
  the chain. What is left is the caller closing a slice, so the tokens behind it go, which is
  knowledge the chain has and the network does not; TODO.md item 12 carries it.
* Checks: `test/rete.ms` - two parents waiting on different children are not both walked by a
  sibling fact for one of them (one join, not two), and a token whose parent fact was taken back
  is not walked again (no join, and no aunt concluded for the parent that left). The first fails
  with the waiting list walked whole, the second with the rebuild left out.

* **Closing a slice: the caller's knowledge, spent.** Done 2026-12-02, the last of TODO.md item 12:
  a network cannot know that no fact about an earlier slice will arrive, so the caller says it -
  `Rete.forgetBefore(names, value)` drops the tokens waiting on a number below the one given for
  any of the variables it names, and answers how many went. A fold's own token stays whatever the
  caller says, since it holds the conclusions its group has to be able to withdraw. The bench
  closes each slice once its rows are in (`forgetBefore(["t", "previous-slice"], slice)`), and the
  alphas come out identical at both sizes.
* What it is worth: the tokens waiting at the end of a run fall from 2,962, 8,302, 26,182 and 90,742
  at 20, 40, 80 and 160 slices to **64, 124, 244 and 484** - growth with the slices squared to
  growth with them, the three a slice being the folds a withdrawal needs. The network row comes to
  **13,244 microseconds a slice at 40 slices against the search's 40,911**, from 16,756, and
  **18,668 at 80 against 54,939**, from 24,593, and a slice's joins from 237 and 355 to 174 and
  232.
* What was left was the rule's shape, and answering it ended the climb. The three joins a slice
  were `is-state` facts meeting every row of their own state that the chain had added, since a row
  is an `is-state` fact just as a likelihood is and nothing said one could not be the other. Given
  a predicate of their own (`is-likelihood`), that memory holds three facts at every size: a slice
  now costs **102 joins at the second slice and 102 at the last**, at 20, 40, 80 and 160 slices
  alike, and the network row is **12,213 microseconds a slice at 40 and 12,279 at 80** against the
  search's 41,785 and 40,112 - a difference the machine's own swing would hide. The alphas stay
  identical, so it was the shape that cost and not the answer.
* Checks: `test/rete.ms` - a token waits with the slice it read, closing below a slice lets it go,
  and a fact about what is closed then concludes nothing while a fact about an open slice still
  does; and a fold beside a closed slice keeps its own token and its group's conclusion, with a
  retraction after that still withdrawing what the moved value concluded.
* The bench lost what the indexes made pointless: a second argument for how many slices the network
  row steps, the fifth row that compared the search at that shorter size, and the ratio they
  printed. The row was stepped short because it used to be minutes; it now costs a quarter of the
  search over the same 200 slices, so every row steps the chain the argument names. `joinCandidates`
  gave up choosing the shorter of a token's two settled lists - the subject's, else the object's is
  what `tokenList` files a token by, and the two now read as mirrors.

# A confidence a question can name

# A confidence a question can name

Raised and done 2026-12-01. `@` could be bound by a question and `~` could not be named at all,
though the two annotations are otherwise peers; a bindable certainty is the syntax half of task 9
below. The same three forms, against the shipped family:

```prolog
won-prize(bill, sprint) @ 2019-04-05 ~ 80%

won-prize(bill, ?what) @ ?when        // binds 2019-04-05, and carries the ~ 80% along
won-prize(bill, ?what) ~ ?c           // was: a confidence is a number and the sign '%'
won-prize(bill, ?what) ~ [50%, 90%]   // was: refused, a question takes only an '@'
won-prize(bill, ?what) ~ [?lo, ?hi]   // names the window its answers span
```

## What `@` had, and what changed

`unifyAt` (`src/triples.ms`) is where a question's '@' meets a reading, from both sides: `unify` for
a stored fact, `proveGoals` for a rule's conclusion. It gives a free variable the fact's moment,
works out a call (`add-hours(has-time(session, ?now), 9)`), tests a written moment for equality, and
tests containment when the question names an instant and the fact holds over a span. A written hour
is also the hour the body reads (`askedHour`, `bodyAt`, through `matchingRules`), so that match is
the last check on an answer rather than the only one. `AtSpan` is the term
that makes the last of those possible: `readSpanTerms` builds one whenever either end of `[...]` is a
variable or a call, and `spanWindow`/`unifySpan` evaluate and compare it.

The bracket form was the asymmetry, and it was pinned rather than accidental: a span whose ends are
*written* moments stays text (`readSpanTerms`: "kept as the text they were read as"), and `unifyAt`
only contain-tested when the *question* named an instant — so `@ [a, b]` matched only a fact whose
span was textually identical, which `test/proofs.ms` pins as "a moment asked for exactly picks that
reading". Its variable-ended twin, `@ [?lo, ?hi]`, contain-tested. One syntax, two meanings.

Now a written span builds the same window where it is compared (`spanBounds` →
`TimeSpan.between` → `readingHolds`), so both forms answer a reading that stands inside them, and
`@ 2019-04-10` against a fact holding `[2019-04-01, 2019-04-30]` still answers. A span contains
itself, so the exact-match check still passes; "and a written window picks the readings inside it"
pins the other direction.

A window's free end is the reading's own — `unifySpan` binds it before it works the window out, the
way `unifyConfidence` binds a certainty window's free end to the reading's certainty — so
`@ [?from, ?to]` names the window a reading covers, and an end written or settled beside a free one
is still a bound the reading has to stand inside. That is the same division `~` follows.

## What `~` had, and what it does now

It had nothing: `readConfidence` took `<number>%` alone, so `~ ?c` was a parse error, and
`questionAnnotations` refused any non-100 confidence on a line holding a variable. `unify` compared
no confidence at all, so removing either wall alone would have ignored the value silently.

Now, beside `AtSpan`'s shape:

* `readConfidence` reads a percentage, a variable, or `[low, high]` as a `ConfidenceSpan` whose ends
  are each a percentage or a variable. A variable is written without `%`, so one confidence has one
  spelling.
* `unifyConfidence`, called from `unify` after `unifyAt`: `~ ?c` binds the reading's certainty (one
  answer per distinct reading), a written percentage asks for that reading, and a range filters by
  whichever of its ends are written — its ends read either way round.
* `nameConfidenceWindow` is gone, and the ends are named where they are read: a free end is the
  certainty of the reading it stands on, bound by `unifyConfidence` itself, so one rule serves the
  search, the rete joins and the rules. A question's window is then a fact about the whole answer,
  said once beneath the answers (`the window it asked for: ?lo = 40%, ?hi = 100%`), and each answer
  keeps the certainty its own reading holds — a window on every line would hide them, and two
  readings of one claim at different certainties would then be one line.
* **A condition may name a certainty.** Both body readers take it — `parseCondition` in
  `src/triples.ms` for a rule typed at the prompt, the one in `src/knowledge.ms` for a file — so
  `has-score(?x, ?s) ~ [?lo, ?hi]` followed by `less-than-or-equal(?lo, 60)` is a rule about how sure
  it was. A moment is named there too, which the section below describes. `test/session.ms` runs the
  rule both ways end to end - typed at the prompt, and loaded from a rules file with `/load-rules`,
  which is the only way the file's `parseCondition` is reached - and answers from the closure and
  the search. Three things had to follow it:
  `splitOutside` counts `[...]` so a window's comma is not a condition separator, and `renameTriple`
  carries the certainty it renames — it rebuilt each condition from its three fields, which
  dropped the `~` every time a rule was standardized apart and left the constraint beside it
  comparing a variable nothing had bound.
* An answer's window is the question's, not the answer's. `substitute` works the window out under
  the bindings, and `answerTriple` used to hand it back on a reading that had nothing else to say
  about itself — `has-age(ann, 30) ~ [100%, 100%]` for a sure reading. It now states the reading's
  certainty instead, so a sure answer stays the bare fact it is, while the window the question
  asked for is still named once beneath the answers.
* `confidenceStated` is the trap that had to be solved first: a fact's confidence defaults to 100, so
  `~ 100%` could not be told from silence, and a question that says nothing about certainty must go
  on matching an 80% reading. The parsed line now records whether `~` appeared; without it every
  unannotated question would have meant "exactly 100%" and the family's answers would vanish.
* `#` stays a stored fact's own — a question carrying one is still refused, and `/why` takes `~` but
  not `#`. A stored fact's certainty is a number, and that is now held where facts are read as well
  as where they are typed: `addFact` refuses a line whose `~` holds a variable, and
  `knowledge.parseFacts` refuses a facts file holding one (or a window), naming the line. A window
  is never a fact even with no variable in it, so `namesWindow` sends a written range to the
  question branch rather than to the refusal a stored certainty gets.
* The helpers a first pass grew are gone, each having had one caller: a window's ends are worked
  out where they are compared (`unifyConfidence`), a written moment window is read there too
  (`unifyAt`), and `renameTerm` renames a certainty rather than a second walker doing it. A range
  renders through `confidenceText`, so it needs no `ConfidenceSpan.text`, and whether `~` appeared
  is the flag that already counts it rather than one beside it.

A fact's `~` stays a point. An interval credence is a different semantic from the weakest-link
credence `~` already is, and parity's certainty question (task 9 below) is about one reading against
its siblings, not about a stored range.

## A body names a moment too

Done 2026-12-02. `parseCondition` refused `@` in both readers, so a rule could say how sure a
reading was and not when it was — the half of `@` the certainty work left behind. Both readers
take it now, and `atAllowed` is gone along with the distinction it drew: a condition names its
moment exactly as a question does, `@ ?when` binding the hour the reading holds for, a written
moment or span keeping only the readings that cover it, and a call working one out. The head stays
bare, since it says what follows rather than when or how surely.

Two things had to follow it. `renameTriple` renames the moment a condition names, as it already
renamed the certainty, since one use of a rule must share neither with another; and `renameTerm`
gained the `AtSpan` its ends are renamed through. `unifyAt` had been binding the pattern's own name
rather than the variable a renaming leaves it standing for: `unify(fresh.head, goal)` binds the
head's `?when_1` to the question's `?when`, so a body bound `when_1` and the answer still printed
`?when`. It binds the name the alias settles on now, as `unifyTerms` does — and `unifyConfidence`
with it, since the same slip would have shown in any rule comparing a certainty.

Checks: `test/proofs.ms` (a rule binds the hour of the reading it stood on, a written moment keeps
one reading, a head still refuses an annotation), `test/knowledge.ms` (the file's body reader takes
`@`, and still refuses `#`), `test/display.ms` (a condition's moment reads back), `test/session.ms`
(a rule naming an hour, typed at the prompt and loaded from a rules file, in the closure and the
search).

Done in `src/triples.ms`, `src/session.ms` and `src/knowledge.ms`, with checks in `test/display.ms`,
`test/proofs.ms` and `test/session.ms` — 1868 passing, and one failure about `shellArgs` and path
resolution that fails at `HEAD` too, so it is this machine rather than this work.

# Slice indices (2026-12-02)

A rule's head has two fields, so it cannot spell a row id: `row-7-state-0` is not a term a body can
build from a slice and a state, and a chain's rows therefore come from the loader, one per (slice,
state). What the recursion does buy is one rule for every slice, which is what `bench/logchain.ms`
steps: the body reads `equal(?previous-slice, subtract(?t, 1))` and the previous slice's alphas are
facts, so `--depth` bounds rule nesting rather than time.

Both shapes were measured with a throwaway probe over the same three-state chain:

| Shape | Depth needed | Cost |
|---|---|---|
| one query a slice, rows from the loader | 4, for 5, 20 or 60 slices | 60 slices in 1.8 s |
| one query for the whole chain | one level a slice: 4 for 5 slices, 7 for 8 | 8 slices in 11 s at depth 7 |

The second is the shape that makes `--depth` a horizon, and it is the wrong trade: depth 4 answers 60
slices when the step is one slice a query, where deriving the chain whole costs a level a slice and
grows far faster than the length does. So the loader keeps writing the rows, one rule answers every
slice, and the default depth of 8 is not a limit on a document's length.

The 1.8 s is the whole run `bench/logchain.ms 60` prints for its search row, timed the same way as
the rest of that bench; the depth a level a slice and the 11 s are the probe's own timings. The
alphas the stepped shape answers match the filter's own arithmetic to 1e-13 at 5, 20 and 60 slices;
the whole-chain shape answers the same number at depth 4 for five slices, which is what prices it.

# A reading is a reading (2026-12-02)

Parity's ninth question, and the answer is that `~` needed no new code. A fact's certainty is a
credence in that line, taken as the weakest link across a body, and sibling readings are under no
obligation to add to 100, so `belongs-to-topic(sentence-7, 3) ~ 62%` says how sure that one
reading is and nothing about where the other 38% went.

The temptation was a `has-mass`-style check tying a group of readings together. It is refused
because an annotation is the wrong place for a whole: a group that has to add up is a group of
facts, and the engine can now total one (`sum`) and divide, so a knowledge base that wants a
distribution says so in rules a reader can check rather than in a constraint on how a line is
annotated - which is also what keeps the derivation explainable, the thing this parity work is
for.

`docs/wiki/kb-grammar.md`, under "How confident a fact is", now says it plainly. No check:
nothing in the engine changed.

# What a chain slice costs (2026-12-02)

Parity's tenth question, priced by `bench/logchain.ms`. doc-dbn's forward filter and its Viterbi
step take a few hundred microseconds a slice in C#; here a slice is one query - the slice's rows
joined to the alphas before them, the log-sum-exp between - and it costs tens of milliseconds.
Each size below is one stand of five timed runs after a warm-up: milliseconds a slice for the
search and the network, microseconds for the arithmetic, medians with fastest and slowest inline:

| Slices | The search | Named cells | Arithmetic | Network |
|---|---|---|---|---|
| 80 | 32.8 (30.7-34.2) | 23.9 (22.0-27.4) | 16 (14-17) | 7.4 (7.0-7.7) |
| 200 | 35.9 (35.0-38.9) | 24.9 (23.7-25.9) | 12 (11-16) | 7.4 (7.3-8.1) |
| 400 | 26.8 (26.2-31.8) | 23.9 (21.5-31.2) | 18 (15-88) | 9.2 (7.1-10.1) |

All four rows at every size stand the same chain up from the same alphas, and all four end on the
same number: -185.054105 for 80 slices, -461.364316 for 200, -921.881335 for 400, with the search
and the arithmetic alone never more than 1.4e-13 apart. That is the filter's own answer, and a
fast chain that answered a different number would not be a measurement.

**The figure does not rise with the chain**, because a slice's body reads exactly one slice back.
The three stands above were taken in one window and read 32.8 ms a slice at 80, 35.9 at 200 and
26.8 at 400 - a nine-millisecond spread with no trend in it, the same 400 slices having read 29.2
on the earlier stand of the session. The network row is flat for the same reason, 7.4 and 7.4 and
9.2, and the arithmetic row never leaves the microseconds.

**Where a row goes**, measured on the stand that first carried the named-cell row, with a
throwaway probe: the search proves the slice over 48 facts and builds 75 proof records for it - an
answer each, with its goal, its bindings and its key - at about 98 microseconds a record, so the
records are 2.4 ms of a 14 ms row. The fold is about half of it: the step with the fold runs
21.7 ms a slice more than the same step written with one predecessor's add, 7.2 ms a row, of which
its twelve extra records a row are 1.2 ms; the rest is the three predecessor branches, which the
fold's own body takes 5.7 ms a row to prove. So the arithmetic is not the bill - 15 microseconds a
slice, one part in three thousand - but proving the fold's body is, at about half the row.

What that 6 ms is made of, counted by wrapping the module's globals: 22 goal evaluations a row, and
the CPT cell the fold adds is three of the six predicates - `is-to` once, `is-from` nine times, six
of them failing, and `has-log-transition` three - 15 of the 22 and 2.3 ms of the 3.5 ms they come
to, 0.7 of it in the eight visits that answer nothing. A visit costs 70 to 300 microseconds by
shape - 296 for the three edges `is-to` returns, 205 for one `has-log-transition`, 127 for one
`has-log-alpha`, 72 for an `is-from` that fails - where the answer record is 57, the loop guard's
`enterGoal` 20, and the three adds the fold evaluates are under a tenth of a millisecond between
them.

One cell fact a predecessor was tried, and the fold's own body does get cheaper - 5.7 ms a row to
1.9, with three of the six predicates gone - but it does not pay: a two-field fact cannot name a
cell by two keys, so that shape needs a rule per destination state, and three rules with one head
make every `has-log-alpha` goal, the fold's lookup of the previous slice's alpha included, copy
three rules apart. `standardizeApart` goes from 12 a slice to 36 at 250 microseconds, goal
evaluations from 154 to 166, and the chain from 33.9 ms a slice to 44.5, both answering the same
alphas.

**The cell can be named, and naming it collects the saving.** A state's cells take a predicate of
their own - `has-log-transition-to-1` - and one fact a state says which:
`has-transition-name(1, has-log-transition-to-1)`. The fold body then reads `?name(?from,
?transition)` with `?name` bound, so one rule answers the whole slice. A variable predicate costs
nothing, because `candidateFacts` and `predicatesMeet` deref it before looking, so the index still
answers the goal. The saving is 8.9 ms a slice at 80 - 32.8 through the search against 23.9 with
named cells - 11.0 at 200 (35.9 against 24.9) and 2.9 at 400 (26.8 against 23.9), so a tenth to a
third of the row rather than a fixed fraction of it. On the stand that first carried the row it
was 7.5 ms either way, 33.2 to 25.6 at 200 slices and 36.7 to 29.2 at 400, with the alphas equal
to the last digit, the fold's body down from 4.6 ms a row to 2.2 and a query's facts from 48 to
33.

What it costs is the naming: the CPT's predicates become one per destination state, which a schema
that declares its predicates has to declare, or the cells read as a predicate it does not know and
so take any number of values at one moment.

**What the clock does to a stand.** A stand is worth quoting only if the machine stayed quiet
through it, and the bench cannot tell you when it did not - the arithmetic row can, since it is
the machine's own floor: 12 to 18 microseconds a slice on the three stands above, and as much as
63 on a run thrown away this morning. The first 200-slice stand of the session put the two
searches level - 30.4 against 31.0 - which is what prompted the re-run: the same size, run clean,
reads 35.9 against 24.9 with no overlap between their five runs, so the level stand was load. The
shape load takes is worth knowing: a stand taken while the machine was busy read the search at
87.9 ms a slice, its five runs spanning 36 to 146. A 400-slice run interrupted halfway read the
network at 23 ms where it costs 7, and one of the three kept above still had a single hitched run
- its arithmetic row's slowest 88 microseconds, its named row's slowest 31.2 ms - while the
medians held. So the saving is a direction every quiet stand agrees on, and a size that moves
with the clock and the length: **3 to 11 ms a slice**.

Parity therefore holds for what is answered and not for what it costs: about 150 times doc-dbn's
step, compiled C# against an interpreter, and the log space adds none of it.

# The family's forward closure, timed (2026-12-02)

`bench/rete.ms` closes the shipped family, which is not a chain: 54 facts, sixteen rules, and
bodies that join on shared values rather than reading a slice back. The chain work's indexes were
measured over `bench/logchain.ms` alone, so this is the other shape, timed by the bench that was
already there. Two stands, medians of four timed runs after a warm-up:

| Row | New facts | Cost |
|---|---|---|
| the network closes the family | 144 | 44 and 62 ms |
| one fact arrives on a closed session | 5 | 2.8 and 3.0 ms |
| the naive chain closes it again | 134 | 959 and 1,157 ms |
| all 54 taken back | -136 | 6.3 and 9.9 ms |

**What a fact arriving costs:** about three milliseconds, and a closed session gets five
conclusions out of it. A chain without the network pays for the whole closure again to learn the
same thing, which is about a second here - so the step is worth roughly three hundred of them.
At five and ten copies, from the same stand, the closure takes 328 and 889 ms and emptying it 60
and 142 ms, while the arriving fact stays at 2.4 and 1.9 ms: the closure grows, the step does not.

The network's own closure of the family is about 50 ms, which is what `README.md` quotes; the
naive side of that paragraph read 400 ms when it was written and reads about a second today. That
is the machine rather than a slower search. The commit that wrote the paragraph, `dad9f0f`, run
from a worktree on this machine, reads 1,056, 1,085 and 1,227 ms for that closure and 1,127 and
1,084 ms for closing it again, and its single queries read what today's read - `is-uncle-of(bill,
?p)` at 21.4 and 24.2 ms against 20.1 and 22.7 ms, taken alternately so the machine's state is
shared. The naive row is the noisiest thing here for the same reason: one stand's four runs
spanned 736 to 2,108 ms. What did move is the network's own rows, which is the indexes' work -
79.5 ms to close the family at that commit against 45.5 ms today, and 6.0 ms for the arriving
fact against 2.8 - and that, not the search, is why the ten-copy closure is 889 ms where the
README had 4.3 s.
# The filter, on doc-dbn's own model (2026-12-03)

Parity's last question was whether the claim survives a real network rather than a two-slice toy:
doc-dbn's `ContentModel`, trained on `samples/bayesian_networking/bayesian_network.md` with the
settings `appsettings.yaml` ships - six latent states, seed 1, 40 EM iterations, four restarts,
smoothing 0.1, topicWeight 1 - written out as facts and filtered here over the first eight
sentences.

`data/dbn/facts.kb` holds the trained transition CPT as cells and one sentence's evidence a row;
`data/dbn/reference.kb` holds what doc-dbn's own `HmmMath.Forward` and `ForwardFilterEngine`
answered from the same numbers, dumped by the harness in `tools/dbnref/` - a small .NET program
built against `DocDbn.Core`, with a README that says how to run it and what it prints, so those
figures regenerate rather than rest on a file this repository cannot rebuild. Every one of the
eight slices is derived here by `data/dbn/rules.kb` - one rule for
any number of states, the CPT cell reached by the name its destination state declares - and held
against those answers:

| Against doc-dbn | Worst difference, 8 slices of 6 states |
|---|---|
| log alphas | 2.3e-13 |
| posteriors | 1.4e-13 |

Both are below the 1e-9 the suite asks for, and the alphas are the range that matters: EM on this
model gives near-deterministic emissions, so the posteriors saturate - slice 2 answers
0.999999999992 and 3e-12 in one breath - and only the log alphas carry the spread, from -149 to
-994. `test/dbn.ms` is the check, a slice a query, stepped the way `bench/logchain.ms` steps one.

**The naming trap at that size.** The entry on what a chain slice costs named each cell by its
destination state and priced the shape. What three states cannot show is that the cost is a
schema with a hole: a line per destination state is a line an author can forget, and a predicate
no line declares takes any number of values at one moment. A corrected cell would then stand
beside the one it corrects, and a fold would add both - no refusal, and a number that looks like
an answer. Six states make that a real risk, and a model whose state count comes out of training
makes it a certainty.

So the schema declares the family instead: `has-log-transition-to-*(number, unique(number))` types
every predicate under that prefix, and a predicate with a line of its own keeps that line, since
the narrower declaration is the one written for it. `src/family.ms` is the one rule for reading a
line that way, and everything that reads the schema map goes through it - `schemaMisfit` and
`uniqueTaken` in `src/knowledge.ms`, `singleValued` in `src/triples.ms`, `misnamed` in
`src/schema.ms`, and the two that read the map for the prompt and for the drawing - so there is
one answer about what a predicate's fields are. The star ends the line's name rather than naming
anything, so the prefix with a section on its end is what `predicateProblem` is asked, and
`has-*-to-1` and `has-*-to-1*` are both refused.

What fails without it, which is what makes the checks worth having: two cells for one pair
contradict under the family line and do not without a schema at all, the loader refuses the second
one by name, a word where a cell's log belongs is refused as `the object should be a number`, and
the model's facts load under the line it declares - while the eight slices still reach doc-dbn's
alphas, because the fold reads the cell by the name a state gives it and does not consult the
schema to do it. The family line is what makes a second cell impossible rather than merely
unlikely.

The reference could be regenerated, but only through two programs in two languages: a C# printer
that knew this model's shape, and a Python script that parsed what it printed. A different
network - another state count, a model that names its states, another length - meant editing both.
Both are gone. `tools/dbnref/Program.cs` writes `data/dbn/facts.kb` and `data/dbn/reference.kb`
itself, from a walk over the network doc-dbn hands inference.

The walk is over doc-dbn's own boundary: a `DynamicBayesianNetwork` - a variable template, a prior
CPT, a transition CPT - and the per-slice emission matrix `IInferenceEngine` is handed. The state
count and each state's name come from the `RandomVariable` rather than from a loop bound of six,
the cells come from the CPT's rows, and a state's cells are named after the state, so the shipped
model still writes `has-log-transition-to-3` while a model that called its states `sports` would
write `has-log-transition-to-sports` under the same family line. Two shapes are refused out loud
rather than written as facts no rule reads: more than one variable a slice, and a transition
parented on anything but its own previous slice. doc-dbn builds one shape and says so itself
(`HiddenChainNetwork`).

What did not move is the vocabulary. `schema.kb` and `rules.kb` stay checked in, one copy serving
every chain, because a row, its evidence, a cell per destination state, an alpha and a posterior
are the same facts whatever the model's size. That is what the second model tests:
`data/dbn/alt/`, four states over five sentences, written by the same command with `--states 4`
and read by the same schema, the same two rules and the same checks. It reaches doc-dbn's own
alphas and posteriors within the same 1e-9, and `test/dbn.ms` went from 56 checks to 80 by calling
the parity pass a second time rather than by adding a body.

Regenerating the shipped model leaves every number byte for byte as it was - the whole diff is two
headers - which is the check that this writer is the arithmetic the old printer did, read out of
the network instead of assumed.

The figures still come from doc-dbn and nowhere else. What this entry changes is who can ask for
them: a network of another size is a command, not a port. What it does not do is make the
knowledge base *useful* to doc-dbn - that target is TODO item 14, and it starts with a
counterfactual the harness confirms.

A reproduction answers nothing a reader asks. TODO item 14 wanted the knowledge base to answer a
question doc-dbn's API does not take, and the first two are one question from two sides: what did
a single sentence contribute?

The harness gained `--zero <t>`: the same model, with sentence t's emission row set to 0 for every
state, and the forward pass over that matrix - doc-dbn's answer to "what would the filter have read
without that sentence". A log likelihood of 0 everywhere is a sentence that says nothing, so the
zeroed row is not a different model but that model with one sentence silenced. `data/dbn/zero/`
and `data/dbn/alt/zero/` hold those runs, a file a sentence, and only the slices from the zeroed
one on: a sentence cannot change what was already read.

The knowledge base answers the same question without being handed the files. Everything before the
silent slice stands as it was already derived, that slice's `has-log-likelihood` rows become 0, and
the rest of the chain is derived again by the same two rules. Twenty-eight such derivations over
the shipped chain - sentences 2 to 8, every later slice of each - and ten over the four-state model
reach doc-dbn's alphas at a worst difference of **3.4e-13** and **1.1e-13**, and each ends on the
posteriors doc-dbn reports for the same walk.

Sentence 1 is left out, and that is the design rather than a gap in the check: slice 0's alphas are
facts with their own evidence already inside them, so the facts hold no starting point without it.
Silencing it leaves nothing to derive from; the fact would have to be a prior for the first slice
to be reversible, which is what a model that wanted its opening reading revisable would emit.

**What the last slice leans on.** The same derivations give the ranking: how far the last slice's
belief moves when each sentence goes quiet. It is measured on the log alphas and not the
posteriors, because EM leaves this model's posteriors at 1 and 0 where the alphas carry a range of
hundreds - a moved belief would otherwise read as no movement at all. With each vector taken from
its own best state, sentence 8 moves the shipped document's last slice by 119.54, sentence 7 by
4.55 and sentence 6 by 0.02, the rest by nothing measurable; the four-state model moves 63.81 for
its sentence 5 and 5.61 for 4. That is what a reader wants when asking which sentence put the last
one where it is, and no doc-dbn entry point takes the question. `test/dbn.ms` carries the ranking in
its own check name, so a rerun reports it rather than trusting this paragraph.

**The two refusals, run.** The writer refuses a network with more than one variable a slice, and one
whose transition is parented on anything but its own previous slice. Nothing in this tree can reach
either, so `tools/dbnref --selftest` builds both and asserts the refusal: exit 0 when each is
refused by the guard's own message, and non-zero when one is accepted or when the single-variable
chain every model here builds is refused. With both guards removed it reads 2 and names what got
through, which is what makes it a check rather than a claim.

**What the number stood on.** Attribution is the proof tree, which is the thing `ForwardFilterEngine`
returns no handle on: it hands back a posterior and nothing that says which sentence or which cell
moved it. Proved as a goal rather than as a condition, `has-posterior(row-7-state-3, ?p)` comes back
with **246 lines** of reasons over the facts the filter stepped: the row and its slice, the words
that row read (`has-log-likelihood(row-7-state-3, -104.869046)`) and the other five rows' words
beside it, because a posterior needs its whole slice's mass; the name `has-transition-name(3,
has-log-transition-to-3)` and the six cells that name reads, one per predecessor, each with the
alpha it moved from.

The walk stops at those alphas on purpose. A slice is what this filter derives at a time, so slice 6
is a fact by the time slice 7 is asked, and the tree says `=> fact` there instead of pretending to a
walk it did not take. Asking for all eight slices in one query was tried and did not finish in five
minutes: each slice's alpha is proved once per predecessor and the branches multiply.

The walk past that boundary is the same question asked at each slice, and parity keeps those trees
as it steps the chain. Stitched, **1512 lines** name the 36 sentence-evidence facts of slices 2 to 7
-
six sentences each - and all 36 cells of the CPT; with slice 8's six in the tree above, every
sentence but the first is named, and the first is out of reach for the reason the counterfactuals
leave it out. Both live in `test/dbn.ms`, and the line counts are checks too, so a proof that
quietly lost a branch fails rather than passing as a shorter tree.

**The four-state model too.** The same question over `data/dbn/alt` comes back with **126
lines** - four cells and four sentences to a slice - and its stitched trace with **416 lines**,
the 12 sentences of its slices 2 to 4 and its 16 cells. The tree is a walk of the network
asked, not of the shipped chain: nothing in the derivations is steadier than the rules every
model here shares.

**A published bullet, named.** doc-dbn's REPL writes a summary as bullet points and nothing behind
them, so a bullet is the question to take to these facts. `data/dbn/paper/` is one of those papers:
arXiv 2110.04480v1, 282 sentences to doc-dbn's reader, written out by the same tool from its HTML -
the writer reads through doc-dbn's own document readers now, so a `.html` is extracted by its
`HtmlTextExtractor` rather than by a regex here. Across the twelve bullets the REPL prints, the
slices are 3, 4, 20, 21, 45, 70, 156, 173, 222, 268, 269 and 275, and the fifth sentence - "We
introduce Bayesian Active Summarization (BAS), as a method of combining active learning methods with
state-of-the-art summarization models" - carries a **126-line** tree over four states and five
slices that names the row, the words it read, the four cells that state names and the alphas it
moved from. `--report` prints that ledger three lines a bullet - its settled state and posterior,
its words and its `has-posterior` - and `--tree` adds the derivation under them, which is how the
mapping above was read. The paper's twelve bullets are facts in `data/dbn/paper/bullets.kb`, so
`--bullets` reads a recorded summary rather than a constant, and a bullet's block keeps its tree
either way. The paper's own file is not checked in, since the facts are the network.

**The belief network, drawn.** `--mermaid` prints the paper's chain as a `flowchart LR`, and
`--svg` writes it to `data/dbn/paper/belief.svg`, one box a bullet: the folder records a summary
in `bullets.kb`, so the drawing covers the paper's twelve BAS bullets rather than its first five
sentences. A box says the bullet's number and the sentence's opening words - the first six - and
the state the filter settles on with its posterior, and the arrows run bullet to bullet, from
sentence 3's to sentence 275's: 640 by 1032 pixels. The words each state is most probable
(`TopWords`, doc-dbn's own name for a state's characteristic vocabulary) are listed once below
the chain, a line a state, rather than under every box that settled there, and read off the
twelve boxes rather than off the whole chain, so a state none of the bullets settles on has no
line: all four states settled one of the twelve and the legend names each once. Without them a
box was only
`sentence 3` and `state 1, p=0.4743`, which says nothing about the source text. `data/dbn/alt`
records no summary, so its drawing is still four states over five sentences. `--svg --check`
draws the file again and exits 1 unless `belief.svg` is what it draws, line for line whatever
line endings the checkout gave it, so the committed diagram is checked against the data rather
than trusted as a picture; a label that
moves fails instead of sitting stale, and `check-dbn.sh` runs that check with the suite's dbn
cases rather than by hand.

**The legend, on a case of its own.** The states below a drawing are the ones its boxes settle
on, not the ones the chain settles on somewhere: `data/dbn/legend` is a summary that draws six
of `dynamic_bayesian_network.md`'s nine sentences and leaves out the three state 3 settles on,
so its drawing - 640 by 546 pixels - is six boxes over a three-line legend, and a legend
collected from the nine-slice chain puts a fourth line under them. `check-dbn.sh` runs
`--svg --check` there too, so the fourth line is what a regression fails on rather than what a
reader has to notice.

**The boxes, as facts.** A picture is not something a check can read, and `--svg --check` only says
a file is what the same code would draw again: a drawing that is stably wrong passes it. So
`--svg` writes `drawn.kb` beside `belief.svg` - a block a box, with the box's number in the
drawing, the chain's own index for its sentence, the state it settles on and the posterior it
prints at the four places it prints it - and `data/dbn/legend` gained the `facts.kb` its drawing
needed, nine sentences over four states. `test/dbn.ms` steps that chain with `data/dbn/rules.kb`,
proves `has-posterior` for each of the six drawn sentences (stepping slice 8 itself, since the
parity walk stops at the last slice's evidence) and holds every box to it: the state carrying
the most mass, the posterior rounded as the box rounds it, the number its place in the drawing,
the sentence the summary's bullet at that place. All six hold, the worst difference 0. The
paper's `drawn.kb` is written the same way, but its boxes fall on sentences 3 to 275 while its
`facts.kb` stops at the fifth, so the legend is the drawing a check can hold; `--svg --check`
compares both files and names the stale one, and a drawing whose `drawn.kb` is gone fails it.

**The 2-TBN, beside the chain.** A chain of boxes is the filter's output; the cells it multiplies
through are the transition CPT, and no drawing showed them. `--svg` now puts a plate beside the
chain: the states in a row, one node a state, a curve for every ordered pair labelled with `exp`
of that cell to three places, and a state's own cell the petal at its side. A cell into a later
state arches over the row and one into an earlier state arches under it, so the two directions of
a pair are an arc each side and the arcs nest instead of crossing; each number sits between its
arc and the row, where the wider arcs from the same state do not reach. That layout is not the
one it was first drawn in: a ring with every arc bowed out to a label ring put sixteen numbers
inside the node ring on top of each other and of the arcs, which a render showed and the byte
check could not, and the row is what the picture needed. A node is as wide as the name it
carries, so a model whose states are called "sports" draws inside its circles - the row's step
and the plate's side grow with it, which a run of nine-letter names tested - and each arc lands
further round its node the farther it reaches, so two cells arriving from one side are two
arrowheads. `--mermaid` draws the same graph under `subgraph cells`, an edge a cell. Both
drawings' numbers are the CPT's own cells rather than a second answer, and `--svg --check` holds
the plate byte for byte with the chain beside it.

**The plate, measured rather than looked at.** A plate is arithmetic, so a number it crowds is a
bug and not a picture to squint at: `--svg` now measures the plate before it writes it - every
number's box against every arc and every state's circle, and every state's name against the
circle it was sized for - and refuses to write one that puts a number within two pixels of a line
or a circle, or a name outside its circle. Both arms were fired by hand before either was
trusted: a number moved onto its arc fails with "0.0 pixels from an arc or a state's circle", and
a circle shaken back to a digit's 15 fails with the state's name wider than it. That check is
what `--names` is for: `data/dbn/words` is the legend's chain again with four words for its
states - "history" to "application", eleven letters and a circle 44.4 wide - and `check-dbn.sh`
draws it with `--svg --check` beside the other two, since a circle sized by its name cannot be
seen on a plate of indexes. The names reach every place the drawing names a state - the plate's
circles, the state a box settled on, the legend under the chain, and the nodes of the Mermaid
cells - so a word-named drawing does not call one state two things; before that it was a plate
of names beside a chain of "state 2", and every chain's Mermaid is pinned whole beside its plate:
`data/dbn/paper`, `data/dbn/legend` and `data/dbn/words` each hold a `chain.mmd` that `--mermaid
--out` writes and `--check` compares as it compares the drawing, so a cell's probability or a
box's words moving is a diff rather than a reading of a transcript. A pin is drift rather than
agreement, so `test/dbn.ms` reads the three files as well: a cell against the CPT the facts
carry, a box's state and posterior against `drawn.kb`, and, on the six bullets the legend's
chain derives, against the posterior `rules.kb` answers - the paper's facts stop at its fifth
sentence, so its twelve bullets are held to its own ledger and no further. Both comparisons are
line for line rather than byte for byte, so the CRLF this tool writes and the LF a checkout
elsewhere hands it are the same drawing. The four names are a `NAMES` variable at the top of
`check-dbn.sh`, so a rename reaches the `--names` argument and the checks together, and the
word-name Mermaid takes its words from the circles the plate draws rather than from a list in the
case, so one state is spelled one way in both drawings. A case file that stops on a runtime
error leaves MiniScript exiting 0 with nothing printed, so `check-dbn.sh` judges the cases by
their summary line and a case that dies half way fails the run instead of passing quietly.
`test/dbn.ms` reads that SVG and holds the names inside
their circles and every number both outside every circle and clear of every curve, which fails
on the file rather than on the code that would rewrite it: shrink the widest circle back to 15
and the suite reports 316 passed, 1 failed; move a number 16 pixels onto its own arc and it
reports the closest at 0 pixels, the same 1 failed. The green run measures 5.7 pixels, which is
what the drawing's own audit computes, so two readings agree on the plate. The paper's and the
legend's drawings came out byte for byte what they were, because their names are the indexes and
the plate is measured on the way out rather than after.

The slice's sentence is a fact and not a comment: `--words` writes one `has-sentence(t, "...")` a
slice, and the check reads slice 4's words back out and asserts they are that bullet, so a
document whose sentences move fails the check instead of passing under a stale comment. Neither
fact is read by a rule - they are there to be asked about.

**Each number on the plate, the cell its own arc joins.** A plate is arithmetic, and arithmetic can
be well spaced and still wrong: two cells that changed places are two numbers clear of every arc
and circle, and `--svg --check` holds the file to what the same code would draw again rather than
to the chain. So `test/dbn.ms` now reads the plate's geometry. An arc's two ends land on the
circles of the states the cell joins - the farthest an end misses its circle by is 0.13 pixels, on
the word-name plate - so the picture names its own pair of states, and the number the walk writes
straight after that arc is held to the CPT the facts carry for that pair, at the three places it
prints. The word-name plate is the legend's chain with four words on it, so its numbers are held
to the legend's facts, and the paper's plate to its own; both report 0 of 16 differing. A number is
also held to its arc's apex - a quadratic's peak, a quarter of its two ends plus half its control
point - within thirty pixels of it, so a number that kept its text and moved to another slot is off
its own arc rather than a number nobody asked about. Both arms were fired by hand: swapping 0.071
and 0.072 between two arcs of `data/dbn/words/belief.svg` fails with "the word-name plate's numbers
are those cells, to the three places they print (2 of 16 differ, worst 0.001)", and sliding a
loop's number 24 pixels left, to 34 from its apex, fails with "(1 of 16 do not)" - while the
spacing check reports the same 5.7 pixels and passes on both, which is what the picture that
passed before was. The run reports 344 passed, 0 failed.

**Each drawing's recipe, and the digest that says it is still that drawing.** A redraw holds a
picture to the code that would rewrite it, and says nothing about which document, how many
sentences or which names it was drawn from: `data/dbn/paper/chain.mmd` and
`data/dbn/words/chain.mmd` are different graphs from different runs, and a stale one fails only
once the code runs again. So every drawing has a pin beside it, `belief.svg.pin` and
`chain.mmd.pin`, six files in all: the document it was filtered from and that document's own
digest, the sentences read and the boxes drawn, the states and the names they were drawn under,
and the digest of the file itself. The paper's chain pin reads 5 sentences and 12 boxes - a
summary re-draws the twelve bullets rather than the five its facts stop at - the legend's plate 9
and 6, since its summary names six of nine, and the word-name plate 9 and 9 with its four names.
`--check` compares the pin line for line like the drawing, then reads the digest out of the pin on
disk and compares it with the bytes beside it: redrawing holds a picture to the code, the digest
holds it to a run, so a drawing that moved while its pin did not is an edit and not a
regeneration, and a pin that moved over an unchanged recipe is the same run over another
document. Both arms were fired by hand. Changing one character of
`data/dbn/words/belief.svg.pin`'s recorded digest fails with "belief.svg.pin is not what --svg
draws" and "belief.svg.pin does not record the drawing beside it"; adding a comment to
`data/dbn/words/belief.svg` and leaving the pin alone fails with "belief.svg is not what --svg
draws" and "belief.svg.pin does not record the drawing beside it", while the pin's own line still
matches - the two cases read differently, which is what a pin is for. The six drawings came back
byte for byte, so none was redrawn to fit its record. The run reports 344 passed, 0 failed, and
`check-dbn.sh` exits 0 over its six checks.

**The paper's twelve boxes, on the chain that reaches them.** `drawn.kb` is a drawing's own
account of what it drew, so a box held to it is a picture agreeing with its ledger: the paper's
twelve boxes fall on sentences 3, 4, 20, 21, 45, 70, 156, 173, 222, 268, 269 and 275, and the
chain checked in beside them stopped at the fifth, so nothing independent said what the filter
believes at sentence 275. A filter reaches 275 only by carrying every slice before it, which is
why that walk was never written out: `--all` now reads every sentence the reader finds, and
`data/dbn/whole` is the paper over all 282 of them - 4,011 lines of facts and doc-dbn's answers
beside them - written by

    dotnet run -c Release -- $PAPER --all --states 4 --out ../../data/dbn/whole

`test/dbn.ms` walks that chain and holds every slice to doc-dbn's own alphas and posteriors, then
asks each of the twelve boxes what the walk answers for its sentence: the state with the most mass
there, and the number it prints to four places. It is nine checks on the walk, and the figures
in their names are the run's: the chain is 282 slices, 281 of 281 answer a log alpha and a
posterior for every state, the worst log alpha is 1.8e-11 from doc-dbn's where the 8-slice case
is 2.3e-13 and the worst posterior is 2.7e-12 - both under the 1e-9 the suite asks - and all
twelve boxes settle on the state the chain derives and print its mass exactly, 0 of 12
differing. The paper's Mermaid is
held to the same walk on 12 of its boxes, so the graph and the picture are read against one
derivation rather than against each other.

A slice is handed its own rows and the slice before, since that is all the rules read. A probe
that held every fact, the way the shorter cases do, took 167 seconds over the 281 slices - 6.3
seconds for the first fifty and 51 for the last fifty, the facts piling up under every query, a
second a slice by the end - against 17.7 seconds given the slice before, which reached
doc-dbn's answers at every one of them. That window is why a 282-slice chain is in the suite at
all: it takes the run from 15 seconds to 28, and a walk that held everything would add minutes.

Both arms were fired by hand. Pointing the case at the paper's five-sentence chain, which is the
state this entry found, fails with "the paper's whole chain: every box names a sentence the chain
walked (2 of 12)"; writing a box that settles on another state and prints another number fails
with "(1 of 12 differ)" and "(worst 0.0962)", and regenerating the drawing put `drawn.kb` back
byte for byte. The run reports 354 passed, 0 failed.

**The paper's walk, through the same two functions.** The whole-document case was a second
copy of `parity`'s stepping and `drawing`'s box comparison, kept in step with them by hand, and a
drawing that could only be held to the chain in its own folder. `whole` is gone. `parity` steps a
slice the way that case did - its own rows and the slice before, since that is all the rules read
- so the paper's 282 slices go through the function the shipped model goes through; it reads the
slice count off the facts when a caller gives none, which is what lets the `--all` command carry
no figure that has to match the checkout; and it returns slice 0's alphas as the fact the next
slice reads, which is what a box is now asked about. `drawing` takes the drawing's folder rather
than the chain's, so the paper's twelve boxes are read out of `data/dbn/paper` and held to
`data/dbn/whole`, and the last-slice stepping it did for itself is gone; a box that names a
sentence outside the chain is skipped by the walk and counted by the drawing's own check,
rather than stopping the run. The paper's case is two calls: `parity` over the whole
document, then `drawing` over the ledger beside it.

The figures did not move: 1,497 passed, 0 failed, the paper's whole chain within 1.8e-11 of
doc-dbn's log alphas and 2.7e-12 of its posteriors, all twelve boxes settling on the state that
walk derives and printing its mass to the four places they print (0 of 12 differ), and the
paper's Mermaid holding to it on 12 of its boxes. What did move is the check lines: parity names
its claims slice by slice, so the 282-slice walk prints 1,143 PASS lines where the old case
printed nine, and the cases take about 55 seconds where the entry before timed 28. With the
paper's block skipped the rest runs in 18, so the walk and those lines are most of the
difference. `check-dbn.sh` exits 0 over its six checks, in 1 minute 17.

Both arms were fired by hand. Pointing the paper's chain at its five-sentence folder fails with
"the paper's drawing: and each names a sentence the chain has"; changing box 3 to state 2 and
0.9000 fails with "every box settles on the state with the most mass", "and prints the chain's
own posterior (worst 0.0962)" and the Mermaid's "(1 of 12 differ, worst 0.0962)", while
`drawn.kb` came back byte for byte.

