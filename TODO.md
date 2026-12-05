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
answer. **The examples are how a line would read, and each says what stops it: a head carrying `~`
will not parse, `inherits?` fails the name rule, and the forward-chain line runs but leaves a
`not(...)` rule out** — and the shape of each is the sibling's, since its semantics are the ones
worth copying.

Three of the six are finished - a conclusion's window, a condition's own moment, and `count` and
`sum` - and their text is in [DONE.md](DONE.md). The four that are left follow.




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
(see *What landed* in [DONE.md](DONE.md)).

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

1. **A constraint whose last field is a body. Settled 2026-12-02.** Done; in [DONE.md](DONE.md).
2. **Settle it where the facts are. Settled 2026-12-02.** Done; in [DONE.md](DONE.md).
3. **Renaming and the head check. Settled 2026-12-02.** Done; in [DONE.md](DONE.md).
4. **The missing-fact report. Settled 2026-12-02.** Done; in [DONE.md](DONE.md).
5. **Log-space. Settled 2026-12-02.** Done; in [DONE.md](DONE.md).
6. **Slice indices. Settled 2026-12-02.** Done; in [DONE.md](DONE.md).

7. **The forward chain. Settled 2026-12-02.** Done; in [DONE.md](DONE.md). A fold is a node of
   its own now: its body is a subnetwork, it fires one conclusion per group, and the conclusion an
   old value produced is withdrawn when the value moves.

8. **Argmax, for decoding. Settled 2026-12-02, with `max`.** Done; in [DONE.md](DONE.md).

9. **Certainty is not a distribution. Settled 2026-12-02.** Done; in [DONE.md](DONE.md). A
   reading is a reading: `~` says how sure one line is and never implies a share of a whole, and
   a group that has to add up is written as facts and divided, which
   [docs/wiki/kb-grammar.md](docs/wiki/kb-grammar.md) now says in as many words.

10. **What a chain slice costs. Settled 2026-12-02.** Done; in [DONE.md](DONE.md). Four rows -
    the search, the same step with its CPT cells named by destination, the arithmetic alone and
    the step through the network - stand the same chain up from the same alphas and end on the
    filter's own number, and the figure does not rise with the chain. The named cells save 3 to 11
    ms a slice; `bench/logchain.ms` carries the rows and its arithmetic row says whether a stand is
    worth quoting.

11. **The fold node's refiring. Settled 2026-12-02.** Done; in [DONE.md](DONE.md). The node
    fires once a pass instead of once a reading, and `bench/logchain.ms` carries the row that says
    what that was worth.

12. **A chain's memories grow with its slices. Settled 2026-12-02.** Done; in [DONE.md](DONE.md).
    Both sides of a join are keyed and a caller closes a slice behind it, and `bench/logchain.ms`
    carries the row that says what a slice costs once they are: 4,317 to 102 joins a slice at every
    length, and a fifth of the search's own time.

13. **The claim, on doc-dbn's own model. Settled 2026-12-03.** Done; in [DONE.md](DONE.md).
    doc-dbn's six-state `ContentModel`, trained on the bayesian-networking sample, written out as
    facts under `data/dbn/` and filtered here over eight sentences: every slice within 2.3e-13 of
    its own log alphas. The naming trap is a schema with a hole at that size, so the cells are
    declared by one family line, `has-log-transition-to-*(number, unique(number))`.

14. **What the knowledge base adds to a doc-dbn result. Set 2026-12-03, done.**
    Parity says this engine *reproduces* doc-dbn; it does not yet say the reproduction is worth
    having, and the case for the work is provenance and interrogation rather than throughput
    (below, *What this buys*). The target is one demonstration, on `data/dbn/` and on the
    four-state model beside it, of a question doc-dbn's API cannot answer and this knowledge base
    answers by derivation:

    * **Attribution. Done 2026-12-03.** The proof tree under `has-posterior(row-7-state-3, ?p)` of
      the shipped chain is 246 lines: the row and its slice, the words all six rows of that slice
      read, the transition name and the six cells it names with the alphas they moved from. The
      walk stops at those alphas because a slice is what the filter derives at a time and slice 6
      is a fact by then. Stepped back a slice at a time and stitched, the trees name the 36
      sentences of slices 2 to 7 and all 36 CPT cells, which is the thing
      `ForwardFilterEngine` returns no handle on. The four-state model answers the same
      question on its own chain: 126 lines, the 12 sentences of its slices 2 to 4 and its 16
      cells. `data/dbn/paper/` is the check on a real summary: arXiv 2110.04480v1's twelve
      bullets fall on slices 3, 4, 20, 21, 45, 70, 156, 173, 222, 268, 269 and 275, and the tree
      under the BAS bullet names the row, its words and its cells. The words are facts
      (`--words`), so the check reads slice 4's sentence back and says it is that bullet. In
      [DONE.md](DONE.md).
    * **A counterfactual. Done 2026-12-03.** `tools/dbnref --zero <t>` writes doc-dbn's answer for
      a sentence carrying no evidence (an emission row of 0 everywhere), and `test/dbn.ms` derives
      the same answer here - the slices before it stand, the rest is derived again - for sentences
      2 to 8 of the shipped chain and 2 to 5 of the four-state one. Every slice of every one of
      those 28 + 10 derivations is within 3.4e-13 and 1.1e-13 of doc-dbn's. Sentence 1 is out of
      reach on purpose: slice 0's alphas are facts with that evidence already inside them. In
      [DONE.md](DONE.md).
    * **A ranking. Done 2026-12-03.** The same derivations say how far each silent sentence moves
      the last slice's belief, measured on the log alphas because a saturated posterior would read
      as no movement at all: the shipped document's last slice leans on sentences 8, 7 and 6 by
      119.54, 4.55 and 0.02, the four-state model's on 5 and 4 by 63.81 and 5.61. The figures are
      the check's own name, so a rerun reports them.
    * **The network, drawn. Done 2026-12-03.** `--mermaid` prints the paper's chain as a
      `flowchart LR`, and `--svg` writes `data/dbn/paper/belief.svg` with one box a bullet,
      because the folder records a summary in `bullets.kb`: a box says the bullet's number and
      the sentence's opening words with its settled state and posterior, from sentence 3 to
      275. The words each state believes (`TopWords`) are a line a state below the chain
      rather than repeated in every box that settled there, and a folder without the summary
      still draws its slices. `--svg --check` draws it again and exits 1 unless `belief.svg`
      is byte for byte what it draws, and `check-dbn.sh` runs that with the dbn cases. The
      twelve bullets are facts in `data/dbn/paper/bullets.kb`, read by `--bullets`, and
      `--report` prints three lines a bullet with `--tree` adding the derivation. The legend's
      states are the ones the drawn boxes settle on rather than the chain's, and
      `data/dbn/legend` is the case that says so: six boxes over a three-line legend, with
      state 3 settling only outside them. `--svg` writes the boxes it drew as `drawn.kb`, and
      `test/dbn.ms` holds the legend case's six to the posteriors the rules derive for their
      sentences. The 2-TBN is drawn beside the chain now - a node a state, an arrow a cell
      labelled with its probability - so the cells every slice multiplies through are in the
      picture. In [DONE.md](DONE.md).
    * **The paper's twelve boxes, on the chain that reaches them. Done 2026-12-05.** `--all`
      writes the walk over every sentence the reader finds, and `data/dbn/whole` is the paper's -
      282 slices with doc-dbn's answers beside them - so the twelve boxes the drawing draws from
      sentence 3 to 275 are asked of a derivation rather than only of the `drawn.kb` written
      beside them, and the paper's `chain.mmd` with them. The walk is the same `parity` and
      `drawing` every other case goes through. In [DONE.md](DONE.md).

    All five are checks with their figures in their names, so a rerun reports what they came to
    rather than asking anyone to trust the prose.

The folds' design, and what landed, are in [DONE.md](DONE.md).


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
join, a fold and a proof tree, and it will be slower by whatever the numbers in the entry on what a slice costs say. The
case for it is provenance and interrogation, not throughput. Leaves the doc-dbn side untouched
whichever way this goes.

# A confidence a question can name

Done 2026-12-01, and a body naming a moment on 2026-12-02; the work and what it changed are in
[DONE.md](DONE.md).

## What remains
* **`--min-confidence` is a global floor that hides nothing.** Now that a question can name its own
  certainty, decide whether the flag becomes the default window rather than the only control.
* **Probing caution.** `? ` typed at the start of a line is the prompt echo, not syntax: it makes the
  predicate a variable and answers every fact. That cost a wrong reading of `@` once; probe with
  clean lines.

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
