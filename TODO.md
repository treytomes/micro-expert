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
answer. **The examples are how a line would read once the work lands — most of them do not parse
today** — and the shape of each is the sibling's, since its semantics are the ones worth copying.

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

# doc-dbn parity

Raised 2026-12-01. What would have to exist here before `~/projects/doc-dbn`'s dynamic Bayesian
networks could be **evaluated** in a knowledge base rather than only described by one. Measured the
same day by writing `HiddenChainNetwork.Build`'s three-state chain out as a domain and asking it the
forward step. The examples below are how a line would read, and the aggregating ones now parse
(see *What landed*).

What already holds, so it is not on the list: the CPT cell stores as a reified row on a `number`
field (`has-probability(edge-0-to-1, 0.3)`); `/mermaid` draws the 2-TBN — the intra-slice edge and
both inter-slice self-loops — when a state index is typed as an entity; the join over predecessors
is generic in K (`is-from(?edge, ?from)` ranges over every state without naming it); and a product
binds into a head (`equal(?weight, multiply(multiply(?a, ?p), ?l))`), the way `has-fahrenheit-value`
does.

What does not:

| A DBN needs | Today |
|---|---|
| `Σ` over parents and states | a body's join answers one fact **per match** and cannot add them |
| `max` (Viterbi) | `max` folds the best value and names the proof it won with |
| normalization | `divide`, once a total exists — but nothing can count one |
| log-space | `log-sum-exp` adds log weights scaled to the largest, so a document's mass adds up |
| Baum–Welch | no loop, and the search is monotone |

The forward step came back as `slice-1-weight(1, 0.036)` and `slice-1-weight(1, 0.006)` where the
DBN has the single number 0.078: **every term of the sum, and no way to add them**. Two predecessors
that happen to give the same product collapse into one fact, so even the multiplicity is lost. And
`sum(...)` does not parse at all — `constraintOf` reads a constraint as exactly two fields, and the
third field an aggregate needs is a *body*, not a value. That is the answer to the open question in
the operation list at the top of this file: a third field holding a value is the wrong shape,
because for an aggregate the third field is a body.

## The order the work goes in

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
   to the probability it stands for, so a posterior is reported as one. Normalising in log space is
   a `subtract`. A two-slice
   chain built that way answers the filter's own numbers: alphas of 0.333, 0.312 and 0.168 with a
   mass of 0.813, and posteriors of 0.4096, 0.3838 and 0.2066, which add to 1.
   A 400-slice chain is where the fold earns its name: the plain filter's product underflows to
   zero at slice 324, while the chain stepped through the KB answers log alphas of -920.17,
   -919.58 and -919.83 at slice 400, a log mass of -918.73 that matches an independent log filter
   to 1e-13, and posteriors of 0.2381, 0.4286 and 0.3333 that a normalised probability filter
   agrees with to the last digit. The mass itself is below a double by then, so only its log
   carries it, which is the point. Cost: 16.9s for the 400 slices asked one row at a
   time, about 42ms a slice; item 10 measures a slice a query.

6. **Slice indices.** A rule cannot mint a row id, so the unrolled chain needs one row per
   (slice, state) from the loader — or a single recursive rule, since `equal` evaluates calls and
   `?t` can be `add(?previous-slice, 1)`. The recursion is the better shape: then `--depth` *is* the
   time horizon, and its default of 8 becomes a chain of at most eight slices rather than a bug.
   Effort: small, but it decides what a document's length costs.

7. **The forward chain.** `bodyWays` returns a reason for a body holding `Not` or a fold, and
   `net.skipped` says which rules that leaves out. The group node — one with its own subnetwork
   that folds once per token arriving — is what is left.
   Effort: medium for the skip, medium-large for the group node.

8. **Argmax, for decoding. Settled 2026-12-02, with `max`.** `max` keeps only the proofs that tie
   at the top, so the winning proof's own bindings are settled beside the score and a traceback is
   ordinary questions, one slice at a time. No fourth field, and nothing written down and matched
   again: reading the winner back by score fails where `?each` is worked out per proof, since the
   product is no fact's to match, and float equality would be deciding it.

9. **Certainty is not a distribution.** Now that a question can filter on `~` (below), what is left
   is semantic: `~ n%` is a credence, taken as the weakest link across a body, and sibling facts are
   under no obligation to add to 100. A posterior stored as
   `belongs-to-topic(sentence-7, 3) ~ 62%` holds the number without saying what the other 38% belongs
   to. Either a `has-mass`-style check ties a group of readings together, or the README says plainly
   that a reading is a reading. No code either way.

10. **Measured 2026-12-02, by `bench/logchain.ms`.** doc-dbn's forward filter and Viterbi over a
    K-state chain take a few hundred microseconds a slice in C#. Here a slice is one query - the
    slice's rows joined to the alphas before them, the log-sum-exp between - and a three-state
    chain costs **33 to 37 ms a slice**: the medians over 200 and 400 slices were 33.2 and
    36.7 ms, five runs each after a warm-up, the fastest 31.2 and the slowest 38.4, and a 400-slice
    run takes about 15 s. An earlier stand of the same bench, before it carried the third row,
    gave 41 to 57 ms with the fastest 44 and the slowest 77 for the same slice - the same 48 facts
    and the same records - so that spread is this machine's clock, which swings by tens of percent
    between stands, rather than a cheaper chain since. The figure is flat as the chain grows,
    because a slice's body reads exactly one slice back, and the last slice's log alpha matches the
    same filter written out in
    probabilities and logs to 1e-13, so what is measured is a step and not a wrong answer.
    Where a row goes, measured with the same step and a throwaway probe: the search proves the
    slice over 48 facts and builds 75 proof records for it - an answer each, with its goal, its
    bindings and its key - at about 98 microseconds a record, so the records are 2.4 ms of a
    14 ms row. The fold is about half of it: the step with the fold runs 21.7 ms a slice more
    than the same step written with one predecessor's add, 7.2 ms a row, of which its twelve
    extra records a row are 1.2 ms; the rest is the three predecessor branches, which the fold's
    own body takes 5.7 ms a row to prove. So the arithmetic is not the bill - 15 microseconds a
    slice, one part in three thousand - but proving the fold's body is, at about half the row.
    What that 6 ms is made of, counted by wrapping the module's globals: 22 goal evaluations a
    row, and the CPT cell the fold adds is three of the six predicates - `is-to` once, `is-from`
    nine times, six of them failing, and `has-log-transition` three - 15 of the 22 and 2.3 ms of
    the 3.5 ms they come to, 0.7 of it in the eight visits that answer nothing. A visit costs 70
    to 300 microseconds by shape - 296 for the three edges `is-to` returns, 205 for one
    `has-log-transition`, 127 for one `has-log-alpha`, 72 for an `is-from` that fails - where the
    answer record is 57, the loop guard's `enterGoal` 20, and the three adds the fold evaluates
    are under a tenth of a millisecond between them.
    One cell fact a predecessor was tried and the fold's own body does get cheaper - 5.7 ms a row
    to 1.9, with three of the six predicates gone - but it does not pay: a two-field fact cannot
    name a cell by two keys, so the shape needs a rule per destination state, and three rules
    with one head make every `has-log-alpha` goal, the fold's lookup of the previous slice's
    alpha included, copy three rules apart. `standardizeApart` goes from 12 a slice to 36 at 250
    microseconds, goal evaluations from 154 to 166, and the chain from 33.9 ms a slice to 44.5,
    both answering the same alphas. The saving is real and cannot be collected until the cell
    can be named from `(?from, ?to)`.
    It can be named, and that collects it. A state's cells take a predicate of their own -
    `has-log-transition-to-1` - and one fact a state says which, `has-transition-name(1,
    has-log-transition-to-1)`, so the fold body reads `?name(?from, ?transition)` with `?name`
    bound and one rule answers the whole slice. A variable predicate costs nothing here, because
    `candidateFacts` and `predicatesMeet` deref it before looking, so the index still answers the
    goal. `bench/logchain.ms` now measures it beside the chain it came from: 33.2 ms a slice to
    25.6 at 200 slices, and 36.7 to 29.2 at 400 - medians of five runs - so 7.5 ms a slice either
    way, with the alphas equal to the last digit, the fold's body down from 4.6 ms a row to 2.2
    and a query's facts from 48 to 33.
    What it costs is the naming: the CPT's predicates become one per destination state, which a
    schema that declares its predicates has to declare, or the cells read as a predicate it does
    not know and so take any number of values at one moment.
    Parity therefore holds for what is answered and not for what it costs: about 150 times
    doc-dbn's step, compiled C# against an interpreter, and the log space adds none of it.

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
* `src/rete.ms`: a body folding is left out of the chain with its own reason (`foldReason`).
  `bodyWays` returns the reason string rather than null, and `forwardLeftOut` now says the reason
  the chain recorded instead of hard-coding `not(...)`.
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
  inside a call and a log's base read back), `test/rete.ms` (all three skips),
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

## The forward step, if sum and max existed

The 2-TBN as facts — the states, one reified row per CPT cell, and the unrolled chain's rows:

```prolog
has-state(content-state, 0)
has-state(content-state, 1)
has-state(content-state, 2)

is-from(edge-0-to-1, 0)
is-to(edge-0-to-1, 1)
has-probability(edge-0-to-1, 0.3)        // ... nine cells, three facts each

at-slice(alpha-0-state-0, 0)            // the chain's own rows: which slice, which state
is-state(alpha-0-state-0, 0)
has-alpha(alpha-0-state-0, 0.6)         // ... three per slice

is-state(likelihood-1-state-0, 0)       // P(o_t | state), doc-dbn's T x K matrix
has-likelihood(likelihood-1-state-0, 0.9)
```

The filter, one slice at a time:

```prolog
// alpha_t(s) = P(o_t | s) . sum over s' of alpha_{t-1}(s') . P(s | s')
has-alpha(?row, ?weight) =>
  and(at-slice(?row, 1),
      is-state(?row, ?to),
      is-state(?likelihood-row, ?to),
      has-likelihood(?likelihood-row, ?evidence),
      sum(?total, ?term,
          and(is-to(?edge, ?to), is-from(?edge, ?from),
              at-slice(?previous, 0), is-state(?previous, ?from),
              has-alpha(?previous, ?before),
              has-probability(?edge, ?transition),
              equal(?term, multiply(?before, ?transition)))),
      equal(?weight, multiply(?evidence, ?total)))
```

and the posterior, which needs the total over the slice's own states:

```prolog
// P(state_t | o_{1..t}): the weight over the mass the whole slice carries.
has-posterior(?row, ?p) =>
  and(at-slice(?row, 1),
      has-alpha(?row, ?weight),
      sum(?mass, ?each, and(at-slice(?other, 1), has-alpha(?other, ?each))),
      equal(?p, divide(?weight, ?mass)))
```

One rule covers every slice if the chain says which slice follows which, so nothing is unrolled by
hand:

```prolog
// The same step, keyed on the index rather than written once per slice. Only the two
// lines marked (new) differ from the slice-1 rule above.
next-slice(0, 1)

has-alpha(?row, ?weight) =>
  and(at-slice(?row, ?t),
      next-slice(?previous-slice, ?t),                        // (new)
      is-state(?row, ?to),
      is-state(?likelihood-row, ?to),
      has-likelihood(?likelihood-row, ?evidence),
      sum(?total, ?term,
          and(at-slice(?previous, ?previous-slice),            // (new)
              is-state(?previous, ?from),
              has-alpha(?previous, ?before),
              is-to(?edge, ?to), is-from(?edge, ?from),
              has-probability(?edge, ?transition),
              equal(?term, multiply(?before, ?transition)))),
      equal(?weight, multiply(?evidence, ?total)))
```

Decoding, as far as the score goes:

```prolog
// delta_t(s) = P(o_t | s) . max over s' of delta_{t-1}(s') . P(s | s')
has-delta(?row, ?score) =>
  and(at-slice(?row, 1),
      is-state(?row, ?to),
      is-state(?likelihood-row, ?to),
      has-likelihood(?likelihood-row, ?evidence),
      max(?best, ?term,
          and(is-to(?edge, ?to), is-from(?edge, ?from),
              at-slice(?previous, 0), is-state(?previous, ?from),
              has-delta(?previous, ?before),
              has-probability(?edge, ?transition),
              equal(?term, multiply(?before, ?transition)))),
      equal(?score, multiply(?evidence, ?best)))
```

The path itself is the open question in task 8: `max` names the score, not the predecessor that won.

## What this buys, and what it does not

A KB that can run the forward recursion is a KB that can explain it: the proof tree under
`has-posterior(sentence-7-state-3, 0.62)` is the chain of slices, transitions and evidence that
produced the number, which is the one thing doc-dbn's `ForwardFilterEngine` cannot show. That, and
being able to ask a model questions in its own vocabulary — which variables feed `content-topic` in
the same slice, which slices a reading stands on — is the reason to do this at all.

What it is not: a replacement for the C# inference. A K-state chain is a nested loop; the KB is a
join, a fold and a proof tree, and it will be slower by whatever the numbers in task 10 say. The
case for it is provenance and interrogation, not throughput. Leaves the doc-dbn side untouched
whichever way this goes.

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
  dropped the `~` every time a rule was standardised apart and left the constraint beside it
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

## What remains
* **`--min-confidence` is a global floor that hides nothing.** Now that a question can name its own
  certainty, decide whether the flag becomes the default window rather than the only control.
* **Probing caution.** `? ` typed at the start of a line is the prompt echo, not syntax: it makes the
  predicate a variable and answers every fact. That cost a wrong reading of `@` once; probe with
  clean lines.

Done in `src/triples.ms`, `src/session.ms` and `src/knowledge.ms`, with checks in `test/display.ms`,
`test/proofs.ms` and `test/session.ms` — 1868 passing, and one failure about `shellArgs` and path
resolution that fails at `HEAD` too, so it is this machine rather than this work.

# Annotations as one algebra (semirings)

Raised 2026-12-01. The three annotations a fact carries — `@` when it holds, `~` how sure it is,
`#` where and when it came from — look like three features, and the engine treats them as three:
a window computed one way, a confidence another, a source a third. They are one mechanism. Each
is a **commutative semiring**: a set of values with `⊗` for joining supports (a rule body's `and`)
and `⊕` for alternatives (two derivations of the same claim), plus `one` (a bare fact's
annotation, which leaves a join unchanged) and `zero` (no derivation). Annotate the stored facts,
run the ordinary proof, and every conclusion's annotation is `⊕` over its derivations of `⊗` over
each derivation's supports. That is the result of Green, Karvounarakis and Tannen, *Provenance
Semirings* (PODS 2007), and it is the closest thing to a "theory of everything" for annotated
graphs this project has met: time, trust, source, cost and the number of proofs stop being special
cases and become instances of one fold.

| Annotation | `⊗` (a body's supports) | `⊕` (two derivations) | `one` | Today |
|---|---|---|---|---|
| `@` window | intersect | union, as a set of windows | always | intersect, hull when they never meet; no `⊕` |
| `~` confidence | min (weakest link) | max | 100% | min; no `⊕` |
| `#` source | union of sources (lineage) | union | none | the first support that names one |
| `#` day | the oldest (a conclusion is as stale as its stalest support) | the newest | — | the first support that names one |
| number of proofs | × | + | 1 | not computed |
| cost (service calls) | + | min | 0 | not computed |

A tuple of semirings is a semiring, so all of these travel as one annotation through one fold.
And there is a universal one, **provenance polynomials** `ℕ[X]`: annotate each stored fact with
its own variable, and a conclusion's annotation is a polynomial saying exactly which facts it used,
in which combinations, how many times. Every row above is a homomorphic image of that polynomial,
which makes it the reference the others can be tested against.

**What the code does now.** The `⊗` half exists, written twice: `conclusionOf` in `src/rete.ms`
(forward) and the loop in `proveGoals` in `src/triples.ms` (backward) both take
`conclusionWindow`, the minimum confidence, and the *first* `source`/`fetched`. The `⊕` half does
not exist. `mergeAnswer` keys an answer on its whole line, annotations included, so two derivations
of one claim at different confidences, or from different services, are two answers. The Rete
claim key does the same. Three items above are this missing `⊕` seen from one side each:
`merge-intervals` (union of windows) in the first gap, `combine-cf` in the certainty gap, and the
provenance item under `# Much Later` (the first source is not a provenance).

**The order that pays.** Each step leaves the suite green before the next.

1. **One fold, no change in behaviour.** Add `src/annotations.ms`: one record per dimension with
   `one`, `times` and (later) `plus`, plus `annotations.join(supports)`. Both `conclusionOf` and
   `proveGoals` call it in place of their loops. The current rules go in as they are, hull fallback
   and first source included, so every test passes unchanged. Effort: small. Value: it removes the
   duplication and gives later steps one place to change.
2. **Lineage instead of the first source.** `#` becomes the set of `(service, day)` pairs a
   conclusion stood on (`⊗` = `⊕` = union), and the day becomes the oldest of them. This is what
   the provenance item wants (`2 of 3 from services` under an answer, a service and day on each
   proof-tree leaf), and it is what `--max-age` has to check: a conclusion over one stale reading is
   stale. The text form needs a decision: a list after `#`, or the first plus a count, with the
   full set under `/why`. Effort: small-medium. `src/triples.ms`'s `SpoTriple` text and reader,
   and `/why`.
3. **`⊕` for confidence.** `mergeAnswer` and the Rete claim key stop keying on `~` and merge
   instead. Start with **max**: it is idempotent, so a recursive rule still reaches a fixed point,
   and it cannot make a claim surer than its best derivation. Then decide whether to offer MYCIN's
   `combine-cf` (noisy-or) as a domain setting. It is what makes two weak reasons add up, but it is
   *not* idempotent and it assumes the derivations are independent, so two derivations that share
   a support count that support twice. Lineage from step 2 is how to tell whether they share one.

   ```prolog
   // how the lines would read once this lands; a rule cannot carry ~ today
   has-frost-risk(?p, high) ~ 70% => and(has-temperature-2m(?p, ?t), less-than(?t, 2))
   has-frost-risk(?p, high) ~ 55% => and(has-precipitation(?p, ?mm), greater-than(?mm, 0))

   ? has-frost-risk(berlin, ?r)     // one answer: ~ 70% under max, ~ 86.5% under combine-cf
   ```

   Effort: small-medium. Value: high. It closes the second half of the certainty gap and ends
   `/conflicts` entries that are really agreement.
4. **`⊕` for windows: a set of windows, not one.** Two derivations of the same claim over
   `[01:00, 03:00]` and `[03:00, 06:00]` become one claim over `[01:00, 06:00]`. Windows that do not
   touch stay separate members of the set. That is `merge-intervals`, and it means "a run of cold
   hours is one claim". **Open question, left open on 2026-12-01:** does this apply to stored
   readings, or only to derived conclusions? HyperSpace's forecast card reads each hourly fact's `@`
   as a point on its time axis. Merging a run of equal readings would remove rows it draws, unless
   the card learns to split a span back into hours. Folding only conclusions keeps the readings as
   the service gave them, but then a stored fact and a derived one follow different rules. Settle
   this before step 4 starts. Also decide the `⊗` hull fallback
   separately: a hull is not a semiring operation (it claims a span nothing proved), so the
   algebraic answer to two windows that never meet is `zero`, meaning no conclusion. The hull was
   chosen so a reader sees *something*. Keep it as a deliberate exception and say so in
   `annotations.ms`, or drop it once a body can name its moment (the second gap).
   Effort: medium.
5. **Provenance polynomials as the reference, and the count of proofs.** Compute `ℕ[X]` under a
   flag (`--provenance`, or in tests only): each stored fact is a variable, and each answer prints
   its polynomial. Every other dimension then gets a property test: evaluate the polynomial in that
   semiring and compare it with what the engine computed directly. The counting semiring is the
   same fold with `ℕ`, and it is the counter the tabling item asks for (how often one goal is
   re-proved). Caveat: on a multiply-connected knowledge base the polynomial has one term per
   derivation, which is the 2ⁿ the tabling item measured, so this is a diagnostic, never the
   default. Effort: medium.

**Where the algebra stops.** It covers positive rules exactly. Three places need care rather than
a formula:

- **Recursion.** A semiring whose `⊕` is idempotent (min, max, union) reaches a fixed point on
  cycles. Counting and noisy-or do not. The ancestor guard (`enterGoal`) already cuts cycles, so
  the fold terminates, but then a count is a count of acyclic derivations. Khamis et al.,
  *Convergence of Datalog over (Pre-)Semirings* (PODS 2022), is the paper to read before tabling
  lands.
- **Negation.** A `not(...)` condition contributes `one`: it adds no support and no source. But a
  conclusion that rests on an absence can be taken back by a fact that arrives later, and the
  semiring does not see that. Truth maintenance (`src/rete.ms`'s "taking a fact back") has to
  record the dependency separately. The absence-in-the-forward-chain gap is where that is built.
- **Aggregates.** `count` and `sum` are themselves semiring evaluations over a sub-body (the
  counting semiring and `(ℝ, +, ×)`), which suggests building them on this fold rather than beside
  it. Do this layer first, then aggregates.

# Toward one graph

Raised 2026-12-01, alongside the semiring item. These are observations rather than tasks. They
come out of `local-assist`'s `dev-notes/memory-and-thinking-graph-convergence.md`, which says the
same split appears there between a fact graph (what is true) and a thinking graph (what to do).

* **A thinking graph is a proof search whose leaves have side effects. A memory graph is that
  search's results, kept.** Backward chaining that asks services, the reader, or a model for what it
  is missing is a plan. Every fact the session holds was once the answer to a question, and its `#`
  is the receipt. Tabling (`# Much Later`) is where the two meet: memory is thinking that was
  tabled. Keeping derivations as well as conclusions (lineage, step 2 above) is what lets "why", "is
  this stale", and "take this back" read one record.
* **Every predicate has answerers.** Held facts, rules, a declared service (`provides:`), the
  reader (a missing value is asked for), and in HyperSpace a model through a request card. These are
  one node type with a cost and a trust level, not five mechanisms. The cost row in the table above
  is the measure for ordering them, and it subsumes `--without` and declared ordering
  (`# Much Later`, per-service switches): who is asked first becomes "the cheapest answerer you
  trust enough".
* **The model belongs at the edges, not in the proof.** Getting in (text to predicates, which Paris,
  a new predicate aligned with the schema), getting out (proofs to prose), and growing the knowledge
  base (proposing rules from repeated work, the attacker/defender loop under `# Hyperspace`).
  Everything between stays deterministic and checkable, which is what makes the model replaceable.
* **Two engines for one theory.** `local-assist`'s C# `ExpertSystem` has temporal facts, OAV,
  `count`, and Cog-Lisp round-tripping. This one has services, the agent skill, and `@ ~ #` in the
  grammar. They are converging the way `lisp-expert` and this tree did. Decide which is the
  reference and which is a host, or share a knowledge-base format; Cog-Lisp's stored-entry form
  `((s p o) cf interval recency)` is already a tuple of annotations, which makes it a natural
  meeting point once the semiring layer names what each slot means.
* **Prior art to learn from, and its warning.** OpenCog's AtomSpace tried to be exactly this: one
  hypergraph with truth values and attention values on every atom. It became so general that
  nothing grounded it. What grounds this project is that every annotation was added because a real
  question needed it ("will it rain at the event", the forecast tile). Let the algebra follow those
  questions rather than lead them.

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
