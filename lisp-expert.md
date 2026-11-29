# What `~/projects/lisp-expert` still does that `micro-expert` cannot

Reviewed 2026-11-29 against the working trees: `~/projects/lisp-expert` at `9af692c`
(2026-11-16), `micro-expert` at `87ba7dc` (2026-11-29) plus its uncommitted working-tree
changes, the seam handling in `src/triples.ms` among them. This replaces the review of
2026-11-22, whose sections on time, confidence and "no arithmetic" were overtaken by the
spans, clock calls and arithmetic added here on 28–29 November.

Short answer: the time and confidence stories are no longer the gap they were. `micro-expert`
can now name a moment or a window in a question, work one out from the clock, and do arithmetic
on a value, and it carries confidence and provenance from a reading to the answer that stands on
it. What it cannot do is derive **when** a conclusion holds from the facts its body stood on, and
that is a correctness gap, not a missing convenience: a rule that reasons across two hours
answers for one of them, and no question can ask for the span a derived fact covers.

| lisp-expert can… | micro-expert today |
| --- | --- |
| Give a conclusion the window its supports share (`firing-intervals`, `derived-intervals`) | stamp it with the **first** support's `@` (`src/rete.ms:457-470`, `src/triples.ms:1587-1597`) |
| Evaluate a rule *as of* a time, and ask `valid?`/`at` inside a body | `@` is a fact and question annotation; a rule's head and conditions are written bare and an annotation there is refused (`src/knowledge.ms:583`) |
| Aggregate: `(count ?n <goal>)`, `(sum ?total ?value <goal>)`, nested, in both directions | no aggregate; `count(`/`sum(` appear nowhere in `src/` |
| A certainty-factor algebra: rule CFs, conjunction, consensus, a threshold, negative evidence | a 0–100 annotation that propagates as the weakest link and never decides a match |
| Forward chaining over rules that ask for an absence (`not(...)`) | the network skips them, named in `net.skipped`, and `/forward` warns; only the search answers |
| A built-in `inherits?` over `has-class`/`subclass-of`, and OAV frames beside the triples | `is-a` is an ordinary rule over coordinates; a subclass chain is a recursive rule you write yourself |
| An agenda: salience, then specificity, then recency | a monotone fixpoint; no agenda, no salience |

Everything else that looked like a gap in the last review is now parity or close to it, and
§8 lists the places where this project is ahead.

## 1. The shape of the sibling

| Piece | Where | Lines |
| --- | --- | --- |
| Facts, CFs, intervals, recency, derived windows, inheritance | `expert/knowledge-base.lisp` | 553 |
| Rules, unification, `defrule` validation, agenda comparator | `expert/inference-core.lisp` | 507 |
| Backward querying, `*current-time*`, `valid?`/`at`, memoization | `expert/backward-chaining.lisp` | 626 |
| Rete, truth maintenance, derived windows | `expert/forward-chaining.lisp` | 716 |
| Proofs, traces, missing facts, `ask-query` | `expert/explanation.lisp`, `expert/views.lisp` | 507 + 357 |
| Save/load of facts + CFs + intervals + recency | `expert/persistence.lisp` | 192 |
| Open-Meteo → records → facts, reload by provenance | `weather/model.lisp`, `weather/load.lisp` | 191 + 145 |
| The weather REPL's commands | `weather/commands.lisp` | 874 |

Both inference directions share one fact store, and a query sees derived facts as well as base
ones. 5,573 lines of Lisp across `expert/` and `weather/`; the reference interpreter lives outside
the repository.

## 2. One triple, four side tables

```lisp
(define *spo-kb* '())                    ; the base facts, newest first
(define *cf-kb* (make-hash-table))       ; triple -> current CF in [-1, 1]
(define *base-cf-kb* (make-hash-table))  ; triple -> CF it was asserted with
(define *temporal-kb* (make-hash-table)) ; triple -> list of (start . end) intervals
(define *recency-kb* (make-hash-table))  ; triple -> when it was asserted
(define *derived-intervals* (make-hash-table)) ; triple -> when a derived fact holds
```

Three properties are worth naming, because each one is a decision this project has not made:

1. **The triple is untouched.** `has-temperature` still takes two fields; the hour lives in
   `*temporal-kb*`, not in the subject. No composite term, no pointer fact.
2. **A triple may hold in many intervals.** `assert-temporal` on the same triple appends an
   interval rather than replacing it, so a reading that comes back at 04:00 after being 2 °C at
   02:00 is one fact with two windows. `micro-expert` writes one line per hour, which is two
   facts — workable, but it means a repeated reading is repeated storage, and identity is the
   whole line.
3. **Validity and recency are separate.** `*temporal-kb*` says when a fact is true;
   `*recency-kb*` says when it was asserted or its CF changed. They answer different questions.

The reason this matters for the rest of the document is the identity a triple has: a Lisp list
keyed in a hash table, independent of its text. `micro-expert` identifies a fact by its line —
`sameClaimAt` compares subject, predicate, object and `at`, `sameClaim` adds confidence
(`src/triples.ms:334-350`) — which is why "when does this hold" has nowhere to be answered
except in `at`, and why a computed window would change which claim a fact is.

## 3. Time: a parameter over half-open windows

```lisp
;; expert/backward-chaining.lisp:21
;; The time queries are evaluated at (#f: always): a parameter, so with-time
;; gives it back however its thunk is left.
(define *current-time* (make-parameter #f))
```

There is no wall-clock read that produces a fact's time. `system/clock.lisp` exports `now-seconds`,
and nothing in `expert/` or `weather/` requires it: the only clock a run reads is
`weather/transport.lisp`'s monotonic one (`millisecondClockValue`), for the retry wait and the
cache's TTL, and it never reaches a fact. The engine is handed an instant:

| Call | Meaning |
| --- | --- |
| `(eval-query '(berlin temperature_2m ?t) '())` | every hour loaded |
| `(eval-query-at '(berlin temperature_2m ?t) '() 1762653600)` | only the hour containing that second |
| `(with-time 1762653600 (lambda () (eval-query ...)))` | the same, for a whole query |
| `(valid? berlin temperature_2m 2.5 1762653600)` | is that fact true then |
| `(at 1762653600 (berlin temperature_2m ?t))` | prove the goal as of then |

`#f` means always and `%valid-when?` short-circuits on it. An interval is `[start, end)`:
`%interval-contains?` takes the start and not the end, so at 7200 only the `[7200,10800)` fact
holds and at 7199 only `[3600,7200)`. `expert/TODO.md` records the inclusive-end bug that made
both hold at the boundary.

### What `micro-expert` now does instead

Facts carry `@` — a moment or a span — and the span is a value like any other, not only an
annotation:

```prolog
has-temperature-2m(berlin, -1.5) @ [2026-11-22 00:00:00, 2026-11-22 01:00:00]
has-temperature-2m(berlin, -2.0) @ [2026-11-22 01:00:00, 2026-11-22 02:00:00]
```

A question may name a moment or a window whose ends are terms, and the engine matches a reading
whose span covers it (`unifyAt`, `unifySpan`, `src/triples.ms:828-975`). `has-time(place, ?now)`
reads a clock — the machine's, or a place's moved by the UTC offset a service answered — and
`add-hours`, `add`, `subtract`, `multiply`, `divide` and `round` work a moment or a value out, so
the question that used to be impossible reads like this:

```prolog
? has-temperature-2m(berlin, ?t) @ add-hours(has-time(session, ?now), 3)
```

A question pins its clock once (`beginQuestion`), so two `has-time` calls in one body agree. That
is the same guarantee `parameterize` gives the sibling, reached from the other end: the instant is
read inside the engine but fixed per question, rather than threaded in from the caller.

Three differences remain, and two of them are small:

| | `lisp-expert` | `micro-expert` |
| --- | --- | --- |
| **Scope** | a parameter over a whole query, `#f` for always | an annotation per fact, and per goal in a question; never in a rule |
| **Ends** | half-open, `[start, end)` | closed, both ends inside (`TimeSpan.contains`), with a seam rule that drops the reading finishing at an asked moment when another starts there (`mergeAnswer`, `src/triples.ms:1804-1818`) — right for hourly series, wrong for a hand-written `[09:00, 17:00]`, which includes 17:00 |
| **Unit** | a window on a fact, queried at an instant | a window that can also be *asked for*, as a term with computed ends |

The third row is the direction this project got right and the sibling did not: a caller has to
compute `(* hour 3600)` by hand for `lisp-expert`, while here the window is part of the query.

The first row is the one that becomes §4. Because a rule's head and conditions are written bare,
a rule has no moment of its own: a condition takes a timed fact without saying which moment it
matched, and time enters by filtering the *conclusion's* `@` against the question's. That is why the whole day-of-readings
vocabulary in `data/rules.kb` stops at unit conversion, and why the next section's bug exists.

## 4. The gap that matters: a conclusion's window

`lisp-expert` computes a derived fact's validity from its supports, and the code is small
(`expert/forward-chaining.lisp:455-536`):

```lisp
(define (firing-intervals supports)
  "When a firing's conclusion holds, from the facts it used: #f for always, else
the intervals they all hold in, or their span when they never do together."
  ...)
```

- every support's intervals are intersected, pairwise across sets (`%intersect-sets`);
- when the intersection is empty — a rule counting over a day, or comparing two hours — the
  firing takes the **hull** of the intervals instead of nothing;
- `derived-intervals` unions the windows of every firing, and `merge-intervals` joins
  back-to-back ones, so `[0,1)` and `[1,2)` become `[0,2)` and a day does not grow a seam per
  hour;
- `%holds-now?` makes the alpha memories ask "believed now", so the forward chain's belief, the
  displayed window and the query's answer agree.

It closed a real bug on 2026-11-13: before it, `(oslo has-freezing-hours yes)` derived from one
hour held forever, and a query at 02:30 answered yes though it was 2 °C then.

### What this project does instead

Both directions — the search in `proveGoals` and the network in `fire` — carry a conclusion's
annotations from the body exactly one way:

```miniscript
// src/rete.ms:457 — conclusionOf
// "A rule's head as the fact its body's readings make it: their first moment, service and day,
// and the weakest confidence."
for support in supports
    if at == null and support.at != null then at = support.at
    ...
```

So the conclusion is stamped with the *first* support's moment, not a window computed from all of
them. With the forecast facts above:

```prolog
// a rule cannot name a moment today, so both conditions take every hour's reading
has-icy-road(?p, yes) => and(has-temperature-2m(?p, ?t), less-than(?t, 0),
                             has-precipitation(?p, ?mm), greater-than(?mm, 0))
```

If the temperature below zero was at 01:00 and the rain at 05:00, the derivation that pairs those
two readings carries 01:00 — the temperature's hour, because it came first — so a question about
05:00 does not see it, while a question about 01:00 does, though the road was not icy then. With
the sibling's semantics the supports never meet, so the conclusion holds over their hull,
`[01:00, 06:00)`: a span that says the rule reasoned across those hours rather than pretending
the claim was true at one of them.

Three consequences follow, in order of how much they cost:

1. **A joined reading answers for the wrong hour** — silently, since the line prints an `@` and
   the proof lists the supports, so a careful reader can see the mismatch but nothing refuses it.
2. **A negation cannot be time-scoped.** `not(...)` is proved against the session as it stands,
   and a rule cannot write `has-precipitation(...) @ ?w` inside it, so "no rain in the hour the
   temperature dropped" is not sayable.
3. **"When does this hold?" has no answer.** A derived fact's `@` is one instant copied from a
   support, so a rule that holds over a run of hours is one fact per hour: `? has-freezing-hours(
   berlin, yes) @ ?when` answers seven times and nothing can ask whether it holds *through*
   01:00 to 08:00, or see the run as one claim. The forward chain inherits the limit: a derived
   fact it holds can carry one instant, never the span behind it.

Closing it is not only a matching change, because of the identity issue in §2: a derived window
is not the support's `@`, so it cannot go in the field the claim is keyed by without turning one
conclusion into several facts, and it must not overwrite a base fact's `@` when the same claim is
also stored. The shapes that fit the current storage, in the order worth trying:

- **a side table beside the facts**, `derivedAt[claimText] = window`, the way
  `*derived-intervals*` sits beside `*spo-kb*` — the claim key is subject, predicate, object,
  with `at` and confidence left out, so one claim has one derived window and a stored reading
  keeps its own;
- **a second `@`** on a derived answer only (`@ <instant> during <window>`), which is honest on
  screen but a grammar change for one kind of line;
- **windows as a fourth annotation** in the file format, which is the shape the sibling settles on
  (a record with the interval beside the triple) and the largest change here, since
  `knowledge.ms`'s writer has to round-trip it.

Whichever is chosen, the rules are the sibling's and should be copied exactly: intersect what all
supports have in common, take the hull when they have nothing in common, union the firings, join
windows that touch. And the ends should be half-open for computed windows even though a written
span currently includes both: a computed `[start, end)` is what makes two adjacent hours one
window rather than two readings that both answer at 10:00.

## 5. Certainty: an algebra, not an annotation

The sibling runs the EMYCIN-ish algebra on facts and rules alike:

| Operation | Rule |
| --- | --- |
| Conjunction | `min` of the premises' CFs |
| Disjunction | each alternative's own CF, so both survive (their TODO says `max`) |
| Rule firing | `cf(rule) * cf(premise)` |
| Two derivations of one fact | `combine-cf` consensus (`0.5` and `0.5` make `0.75`) |
| Believed? | `cf >= *cf-threshold*` (default `0.2`) |
| Negation | absent, or explicitly negative with `cf <= -threshold` |

Two behaviours are worth naming because this project has neither:

- **The threshold is a third truth value.** A fact at CF 0.1 answers neither the claim nor its
  negation: `%fact-solution` requires `(>= cf *cf-threshold*)`, so it is no positive answer, and
  `%eval-negation` refuses `not` while `%inconclusive-goal?` holds. That is not negation as
  failure — an intermediate value is inconclusive rather than absent.
- **A negative CF is explicit negation.** A rule with `:cf -0.8` makes its conclusion's
  `(not ...)` succeed at 0.8 — the one thing `not` in `micro-expert` can never say, since there
  it means only "no proof".

`micro-expert` now has the annotation half of this and none of the algebra. A fact carries
`~ 40%`; an answer carries the weakest confidence among the readings it stood on; `/why` names
that reading and `/conflicts` reports one claim held at two certainties; `--min-confidence`
annotates a weak answer in words rather than hiding it ("a guess read past is a guess believed",
`src/session.ms:1441-1446`). What is missing:

- a rule's own CF, and the `min`/product arithmetic;
- consensus when two derivations conclude the same claim — today the rete keys a conclusion on
  its confidence (`claimKey`, `src/rete.ms:366-370`), so two rules that conclude one claim at
  60% and 80% are two facts and `/conflicts` lists them, where the sibling would keep one claim
  at 92%;
- a floor that decides truth rather than decorating an answer;
- negative evidence, which is what would let a rule conclude that a thing is *not* the case
  rather than merely fail to prove it.

Of the four, the third truth value is the piece worth taking first, because it needs no
arithmetic and it changes what an answer *means*: today a 15% reading is an answer with a percentage beside it,
and no query can ask for the ones that are actually believed. Rule CFs are a second engine and
come last; §10 has the order.

## 6. Aggregates: `count` and `sum`

`lisp-expert` has `(count ?n <goal>)` and `(sum ?total ?value <goal>)` as goal forms, nested
inside one another, in both inference directions, with no matches giving zero and the aggregate's
confidence the minimum across its matches. Its own tests cover a count over parents, a sum over
scores, `sum` of a nested `count`, and the error when a summed value is not a number.

`micro-expert` has arithmetic now — `add`, `subtract`, `multiply`, `divide`, `round` in a
constraint field, which is enough for the Celsius/Fahrenheit pair — but arithmetic over a value
is not aggregation over a set. Nothing in `src/` counts or totals what a body found, so these
questions have no rule behind them:

```prolog
? has-hours-below-freezing(berlin, ?n)      // count the readings under zero
? has-rain-total(berlin, ?mm)               // sum the day's precipitation
```

This is the gap that most looks like a missing feature rather than a semantic one, and the
sibling's shape — a condition whose body is proved with its variables kept local, the outer
binding forming the group — is the one to copy rather than invent. The alternative in
`docs/api/gaps.md` (ask the service for a daily aggregate) answers a different question: it
counts what the provider chose to summarise, not what the session holds.

## 7. Classes and an agenda

**Inheritance, the weakest of these.** `lisp-expert` keeps `has-class` and `subclass-of` facts,
a built-in `inherits?` goal that walks them (`expert/knowledge-base.lisp:407-445`), and
`superclasses`/`instance-class` conveniences beside it; it also keeps an object-attribute-value
store with `oav->spo`/`spo->oav` conversions. What it does *not* do is answer an instance's
attribute from its class: `inheritance-supports` proves the relation, not a query. So the walk
itself is a rule away here — `subclass-of(?x, ?z) => and(subclass-of(?x, ?y), subclass-of(?y, ?z))`
is a recursive rule this solver already handles (`test/recursion.ms`) — and the real difference is
the built-in goal, the `has-class` convenience and the frame representation. Worth having, not
worth building first.

**The agenda.** The sibling's forward chain orders activations by salience, then specificity
(the number of top-level body goals), then recency, with stable tie-breakers. `micro-expert`'s
rete fires to a fixpoint in arrival order and has no salience at all. Because its rules are pure
and monotone, ordering matters less here than there: two rules that conclude the same claim are
both kept (the claim is the same, the reasons differ), so nothing is lost — but nothing chooses
either, and an explanation cannot prefer the specific rule to the general one. Salience is the
last of these to want, and specificity alone would be the cheap version.

The one thing not to copy is the Rete implementation itself: it is the expensive part of the
sibling's own TODO, and the network here already retracts, explains and charges for it in
`bench/rete.ms`.

## 8. Where `micro-expert` is ahead

Worth saying plainly, since the last review read as one-way:

- **Windows as terms.** A question names `@ ?when` or `@ [from, to]` with computed ends; the
  sibling's query time is a single second the caller works out.
- **Clocks with places.** `has-time(berlin, ?now)` uses a UTC offset a service answered, and
  refuses to answer when the offset is stale or unknown, rather than standing the machine's clock
  in for a place's.
- **The provider layer.** Declarations, fallback order, a key refused without sending a 401, facts
  with `# service/endpoint day`, refresh when a reading is another day's, and a name-confirmation
  check on a geocoder's reply. The sibling has a hard-coded endpoint catalog and no provenance in
  the fact.
- **Retraction as a first-class operation.** `net.retract`/`hold`/`undo` take back exactly what
  stood on what, where the sibling reconciles a change only when `run-inference` is called again.
- **A notebook, a diagram, and a sentence.** `/mermaid` writes Mermaid and an SVG, a `.kbnb`
  notebook serves the same session, and `--nlp` says answers in words.
- **A schema that refuses before the search.** Field types, `unique(...)`, and a prompt that asks
  for a value the schema can take; the sibling checks the CF range and rule shape, and leaves
  fact shape to the Lisp.

## 9. What the sibling's design costs

From its own TODO and specs, so the price is honest:

- **Time invalidates every cache.** The memo key is `(pattern env time)`, and alpha memories
  remember the time they were built for and rebuild when it changes — a session alternating now
  and tomorrow pays a rebuild per switch.
- **No cross-hour comparison in rules.** `specs/02-comparisons.md` §3 puts "colder tonight than
  now" out of scope. That limit is not one this project escapes by having windows: two readings
  at two hours still cannot be compared by a rule, and fixing it needs a rule to bind two
  moments, which is §4's work plus more.
- **Backward joins over a day's hours are pathological.** `(?l t ?a) (?l t ?b) (?l t ?c)` takes
  0.8 s over 8 facts, 36 s over 16 and 508 s over 24, still open. Making each hour a distinct
  binding pays the same price here, and this project's solver is simpler.
- **`#f` means "all of time".** A query with no time answers "some hour of the loaded forecast",
  not "now" — right for a REPL that says `at 02:30`, wrong as a default. `micro-expert`'s version
  of the same footgun is the mirror image: a question with no `@` matches every hour, and a
  question with one matches no untimed fact.
- **Persistence saves the first interval only.** `persistence-interval-for` takes `(car ivs)`, so
  a fact with several windows round-trips as one. Not in their TODO; do not copy it when windows
  are written.

## 10. What to take, in order

1. **A conclusion's window from its supports** — intersection, hull when they do not meet, union
   across firings, adjacent windows joined. This is the only item here that is a wrong answer
   rather than a missing question.
2. **A moment a rule body can name** — `@ ?when` on a condition, so a rule is evaluated at the
   question's moment and a negation can be scoped to it.
3. **`count` and `sum`**, shaped as the sibling shapes them, in both directions.
4. **A third truth value**, then consensus across derivations if the CF algebra is wanted.
5. **Absence in the forward chain**, so `/forward` is a closure rather than a closure minus the
   rules it warns it could not run.
6. **A built-in `inherits?` and frames**, last but one: a recursive rule already walks a chain, so
   this buys the convenience, not the knowledge.
7. **Salience**, last, and only if competing conclusions start to need a winner.

`TODO.md` carries these as work items with the queries each one would answer.

## 11. Where to read it

| File | Lines | What |
| --- | --- | --- |
| `expert/knowledge-base.lisp` | 338-400 | `set-derived-intervals!`, `holds-intervals`, `valid-at?`, `assert-temporal` |
| | 174-182 | `combine-cf` |
| `expert/backward-chaining.lisp` | 21-45 | `*current-time*`, `eval-query-at`, `query-as-of`, `with-time` |
| | 530-546 | the `valid?` and `at` goals, and `%fact-solution`'s CF gate |
| `expert/forward-chaining.lisp` | 455-536 | interval intersection, hull, `merge-intervals`, `derived-intervals` |
| | 128-139 | `%holds-now?` and the alpha belief test |
| | 181 | alpha memories rebuild when the time differs |
| `expert/inference-core.lisp` | 441-461 | the salience/specificity/recency comparator |
| `expert/persistence.lisp` | 21-34 | the record shape, and the first-interval limitation |
| `weather/model.lisp` | 13-90 | `(subject predicate object start end)` and `assert-record!` |
| `weather/load.lisp` | whole file | reload by provenance, conflict report |
| `specs/02-comparisons.md` | §1, §3 | the silent `<` bug, and what stays out of scope |
| `micro-expert`: `src/rete.ms` | 437-470 | `fire`, `conclusionOf`, the first-support stamp |
| | 366-370 | `claimKey`, which includes the confidence |
| `micro-expert`: `src/triples.ms` | 828-975 | `unifyAt`, `spanWindow`, `unifySpan` |
| | 1535-1597 | `askedMoment`, and a conclusion's annotations in the search |
| | 1804-1818 | the seam rule in `mergeAnswer` |
| `micro-expert`: `src/temporal.ms` | 361-437 | `TimeSpan`, `contains` (both ends inside) |
| `micro-expert`: `src/knowledge.ms` | 583 | a rule's head and conditions are written bare |
| `micro-expert`: `docs/wiki/kb-grammar.md` | "When a fact holds" | the `@` grammar as it stands |
| `micro-expert`: `docs/api/gaps.md` | §2-3 | what a two-field fact and the engine cannot hold |
