# What `~/projects/nlp` and `~/projects/intent` say about fuzzy input and confidence

A review of the two C# projects beside this one (`~/projects/nlp`, `~/projects/intent`) for the
question this project is stuck on: **how much fuzz belongs between a person's words and a
proof, and how much of it belongs in MiniScript?** Reviewed 2026-11-28 at the working trees;
the numbers are the ones those repositories record, not re-run here.

Short answer: the durable thing to port is the **table**, not the pipeline. Two of the three
C# layers re-buy ground `micro-expert` already covers exactly, and the third - embeddings -
is the one that measured as a wash. The confidence side is different: the engine already
carries a confidence, so an algebra has an identity bill to pay before it has an algorithm -
and the two inference directions disagreed about it until 2026-11-28, when the forward chain
was taught to inherit what its body's readings carry (section 5).

---

## 1. The shape of the two projects

| Piece | Where | What it is |
| --- | --- | --- |
| Lexical layer | `nlp/` - `NLP.Abstractions`, `NLP` (Catalyst adapter) | Tokenising, POS tagging, lemmatising, sentence splitting, intent seeds, noun phrases |
| Synonym table | `nlp/` - `SynonymNormalizer`, an `IIntentPipelineStep` | JSON-backed map of tokens to canonical forms, applied before anything else |
| Classifier | `intent/` - `Intent` | Embedding centroids per intent, cosine scoring, trigger fast-path, threshold gate, or a dialog filter with an explicit "none" |
| Gray zone | `intent/` - `IChatClient` | A 3B-class chat model picks among the top candidates and extracts parameters |
| Parameters | `intent/` - `RuleParameterExtractor`, `NlpParameterExtractor`, `ChatParameterExtractor` | Typed parameter kinds found by rules, then parser, then LLM |
| Measurements | `intent/intent-extraction-layers.md`, `intent/TODO.md`, `intent/README.md` | Every kept and deleted layer, with the eval that decided it |

Nothing in either project says "fuzzy": what is there is *scored* - a cosine, a threshold, a
margin - which is the same problem in the vocabulary those projects happen to use.

## 2. The measurements worth copying

These are the ones that decide design rather than implement it.

- **Examples beat algorithm.** Going from 3 to 16 examples per intent moved held-out accuracy
  at a 10% false-accept budget from 69 to 98 of 127. No change to the scorer came close.
- **Any layer that can stop the search early must be high precision.** Their own principle,
  and the reason two v2 rewrites were deleted: `LocationQueryStep` and `LocationStatementStep`
  rewrote input into trigger phrases, so `where is my order` and `I'm in a bad mood` matched
  *with certainty*. A rewrite that can be wrong, feeding a layer nobody questions, is worse
  than passing the input on.
- **Predicate-similarity re-ranking was a wash.** "Extracting `phone Jessica` -> `phone` and
  matching it to `call` by embedding fixed real confusions, but broke about as many. The
  full-sentence embedding already contains the predicate." This is `has-sex` -> `has-gender`
  with a different vocabulary, already measured, already discarded.
- **NLP structure is good at structure.** It extracts parameters, splits sentences, spots
  follow-ups and negation. It is "not a better judge of meaning than the embedding", and the
  parser-as-classifier tier they built (67 right / 12 false accepts against 114 / 11) was
  deleted.
- **Rules win on closed values, models win on spans.** Per kind, measured with the intent
  given: rules 100% on Number and DateTime, 90% on Enum, 85.5% on Location; the 3B model
  100% on Location and FreeText but invented dates at 0.5B. Their conflict rule is per kind,
  not per system.
- **A calibrated gate is not a default.** At the shipped 0.45 / 0.80, 10 of 162 cases cleared
  high confidence and nearly everything reached the LLM; the measured sweet spot for that
  model was a floor near 0.60 with a 0.05 margin. Cosine scales do not transfer between
  models, and neither do thresholds.

## 3. What this project already does without a model

Worth stating before porting anything, because most of the safe C# layers are already here in
exact form:

| C# layer | Already here, exactly |
| --- | --- |
| `Enum` parameter, "a declared value or one of its synonyms; never a guess" | The schema's `male\|female`, offered numbered at the prompt, number or word accepted, anything else refused |
| `BooleanKeyword` | A `boolean`-typed field, same numbered choice |
| `DateTime` parameter, relative phrases | `date`, `time`, `datetime` types, and `@` moments on facts |
| Unique-value correction rather than duplication | `unique(...)`, which replaces in place |
| Provenance per reading | `# <service>/<endpoint> <day>`, and the staleness rules over it |
| Local `Number` rules | Numbers are typed as numbers by the parser, not guessed from text |

So the port is the *table* (an alias map) plus the *gate* (floor, high, margin, none). The
classifier would be re-buying a decision this project already makes with a schema.

## 4. Where fuzzy input can attach

One seam, and it is a good one: **`SpoTriple.parse` is the single door** for a typed fact,
question or rule (`src/session.ms` calls it at the prompt, at a value prompt, and the loader
reads files through the same class). A resolver rewrites the predicate *name* in the line
before parse, and everything downstream - schema check, search, proof, save - stays exact.

Four constraints the code imposes, each of which shapes the design:

1. **A question may not carry `~`.** `src/session.ms` refuses any annotation on a question
   except `@`: "a question takes only an '@', and a constraint takes none". So a matched
   question's confidence cannot ride in the goal; it has to be spoken in the transcript. A
   matched *fact* can carry `~` honestly.
2. **Never call a resolver from the search.** `proveGoals` evaluates many goals per question,
   and a body can prove thousands. One HTTP call per goal is not an option; per line is
   (their gray zone costs 0.9 s on a 3B model, 0.1 s on a 0.5B one).
3. **`--offline` must refuse it**, the way it refuses every service, or an offline run is not
   offline.
4. **The alias map is data.** As facts (`has-alias(has-sex, has-gender)`) it is editable at the
   prompt, saved by `/save-facts`, and visible in the proof. That is the same choice their
   `SynonymNormalizer` made - a JSON table, not a model - and it is the only version of this
   feature the engine can audit.

The failure mode that argues for "propose, never apply silently": a mis-renamed predicate does
not return a wrong label, it returns a **sound proof of a claim nobody made**. The prompt
already has the idiom for that - `add it? [y/N]`, and a report that shows what a value will
become before it becomes it.

## 5. What one claim at two confidences does today

Measured, not inferred. The script below is a scratch probe (`MS_IMPORT_PATH=./src` so the
modules resolve outside `src/`):

```miniscript
import "triples"
import "rule"
import "rete"
import "repl/repl"
import "session"

t80 = triples.SpoTriple.parse("won-prize(bill, sprint) ~ 80%")
t60 = triples.SpoTriple.parse("won-prize(bill, sprint) ~ 60%")
print triples.sameClaim(t80, t60)                    // 0
held = {"facts": [t80], "triples": triples}
print session.alreadyKnown(held, t60)                // 0
print (session.claimFor(held, t60) == null)          // 0

pieces = triples.parseRule("prize-holder(?x, sprint) => won-prize(?x, sprint)")
r = rule.Rule.make(pieces.head, pieces.body)
for a in triples.proveGoals(triples.SpoTriple.parse("prize-holder(?w, sprint)"), [t80, t60], [r], 2)
	print triples.answerTriple(a.goal, a.binds, a.at, a.confidence, a.source, a.fetched).text
end for

net = rete.Rete.make(triples, [r])
net.add([t80, t60])
for entry in net.derived
	print entry.fact.text + " cf=" + entry.fact.confidence + " reasons=" + entry.reasons.len
end for
```

What it answers, verbatim:

```
0                                  sameClaim: the two are not the same claim
0                                  alreadyKnown: text differs, so neither is "already known"
0                                  claimFor: sameClaimAt finds the held line, so the answer reaches addFact
prize-holder(bill, sprint) ~ 80%   backward: two answers, one reason each
prize-holder(bill, sprint) ~ 60%
prize-holder(bill, sprint) ~ 80% cf=80 reasons=1   forward: two derived facts, one reason each
prize-holder(bill, sprint) ~ 60% cf=60 reasons=1
```

Three separate facts of the implementation, worth keeping apart:

**Identity.** The fact is identified by its text, and `sameClaim` compares subject, predicate,
object, `at` *and* `confidence`. So one claim at two certainties is two facts in
`session.facts`, not one fact with two reasons: a file holding both lines holds both, and
`/conflicts` is what says so.

`claimFor` asks a different question, and since 2026-11-28 makes a different comparison:
`sameClaimAt` leaves the certainty out, so an answer reaches `addFact` as the same claim
however sure it is. The day it was read then decides the replacement, as the README describes -
an answer from a later `fetched` day takes the held line outright, whatever either line is sure
of - and two readings of one day are decided by certainty, the way a `unique(...)` correction
is: the lesser one is refused, saying which line was kept. `claimFor` is reachable only after
`triple.source != null`, so a typed fact is not written over by an answer; the exception is an
answer surer than the typed line, which is held beside it rather than lost to it.

**Backward chaining keeps both.** `mergeAnswer` keys an answer by the rendered line *including*
its annotations, so the two derivations are two answers with one reason each, and each keeps
its own confidence. Nothing combines them, and nothing filters them.

**Forward chaining keeps both, since 2026-11-28.** It did not before. The production added the
rule head as it was written (`SpoTriple.make` with the head's own 100/null fields), so a
conclusion was always bare: `/forward` could not show a reading's hour, confidence or service
at all, two derivations that disagreed about certainty merged into one claim at full
confidence, and `claimKey`'s `at` and `confidence` slots - which were already in the key -
could never be filled by anything derived.

`fire` now hands the head to `conclusionOf`, which applies the same three rules the search
does: the first reading's moment, service and day, and the weakest confidence among the
readings. The second probe, re-run:

```
given:   won-prize(bill, sprint) @ 2026-05-05 ~ 80% # open-meteo/forecast 2026-05-01
derived: prize-holder(bill, sprint) @ 2026-05-05 ~ 80% # open-meteo/forecast 2026-05-01
back:    prize-holder(bill, sprint) @ 2026-05-05 ~ 80% # open-meteo/forecast 2026-05-01
```

Which leaves the identity question as the only open one, and it is now the same question on
both sides: `/forward` and the search both hold two facts where the store holds two facts.

Nothing had pinned the old behaviour, because `data/facts.kb` carries no `~`, `@` or `#` on the
family's facts, so the "the two engines agree" guarantee in
`docs/wiki/03-when-there-is-no-answer.md` was pinned for unannotated knowledge only.
`test/rete.ms` now holds an annotated case: an annotated fact derives an annotated conclusion,
the weakest confidence and the first reading win, and a body of bare facts still concludes a
bare fact. `test/session.ms` holds the same claim one level up, through `/forward`, which prints
the annotation and counts two certainties as two consequences.

## 6. What a confidence algebra would cost

| Step | What it changes | Size | Keeps soundness? |
| --- | --- | --- | --- |
| **Filter at the boundary** - `--min-confidence`, and "2 of 5 answers below 50%" in the report | `src/session.ms` where answers are formatted; the report; one option | Small | Yes: the solver is untouched, `~` stays a carried annotation |
| **Consensus over two derivations** - EMYCIN's combine | The identity decision above: `mergeAnswer`'s key, `sameClaim`, `alreadyKnown`, `claimFor`, `addFact`, and `claimKey`; plus `/facts` and `/save-facts`, which would show one line where they showed two | Medium | Yes, if combining happens at answer time and the facts keep their own certainty |
| **Forward parity** - annotations on a conclusion | **Done 2026-11-28.** `src/rete.ms`: `fire` hands the head to `conclusionOf`, which carries `at`/`confidence`/`source`/`fetched` the way `proveGoals` does; `test/rete.ms` pins it | Done | Yes |
| **Rule confidence** - `~ 80%` on a head | `parseBare` refuses annotations on a head or condition, so this is a grammar change: `docs/wiki/kb-grammar.md`, `src/knowledge.ms`, the `Rule` class, and the propagation loop in `proveGoals` | Medium-large | Yes |
| **A belief threshold and explicit negation** - 0.1 reads "inconclusive", not "absent" | `not(...)` becomes three-valued: the negation-as-failure guarantee in `docs/wiki/03`, the "Negation is failure" row in `docs/api/gaps.md`, `test/absence.ms`, `net.skipped`'s story for negated rules | Large; a different engine | No - it is the departure |

Step 3 was the cheapest way to find out whether steps 2 and 4 are even wanted, and it is done: a
confidence is now visible from `/forward`, so `net.derived` is somewhere a consensus rule can be
tried without changing what a search answers.

## 7. Lessons for this project

**Take the table and the gate, not the classifier.** An alias map of facts, resolved exactly
and shown when it fires, plus a high threshold and an explicit "none" that means "type it as
new". The schema already refuses a name no rule could use, which is a guard their classifier
needs and this one gets for free.

**Do not put a model in the search.** MiniScript has no embeddings and the only transport is
`exec`/curl through `src/api/http_client.ms`; one call per line is affordable, one per goal is
not. If the domain ever outgrows a table, the resolver is a sibling program the session calls
the way it calls a service - cached per run like `providerCalls`, refused under `--offline`.

**Confidence belongs beside the fact, not inside its text.** This is the same conclusion
`lisp-expert.md` reached about time, and this repository is still on the other side of it: `~`
is part of the fact's text, so it is part of its identity, so "the same claim, less sure" is a
different fact everywhere - in the store, in the proof, in the forward chain, and in a saved
file. Their design keeps one triple and a side table keyed by it; that is what makes
"combine two certainties for one claim" even expressible. Here it is not expressible yet.

**The forward chain now says what the search says.** A conclusion carries the moment, certainty
and service of the readings its body stood on, so the disagreement that would have tripped up a
confidence algebra is gone before there is one: `net.derived` and the search answer the same
claims, annotated the same way.

**A confidence that only reports is worth having now.** "No solution found" already says what
is missing; "answered, but at 40%" says something the prompt cannot say today, and costs a
filter rather than an algebra.
