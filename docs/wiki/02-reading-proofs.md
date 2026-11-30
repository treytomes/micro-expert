# 2. Reading a proof

By the end of this chapter you can turn on proof trees, read one line by line, explain why one answer
can carry two derivations, name the reading that set an answer's confidence, see when the session
holds one claim twice, and use `--depth` to bound the search.

## Turn the trees on

`--verbose` prints the proof tree before each answer. Ask with a variable, as always:

```text
> micro-expert --verbose
? is-uncle-of(bill, ?p)
  is-uncle-of(bill, anna)  => rule is-uncle-of(?x, ?y) => is-parent-of(?p, ?y), is-sibling-of(?x, ?p), has-gender(?x, male)
    is-parent-of(george, anna)  => fact
    is-sibling-of(bill, george)  => rule is-sibling-of(?x, ?y) => is-parent-of(?p, ?x), is-parent-of(?p, ?y), not-equal(?x, ?y)
      is-parent-of(walter, bill)  => fact
      is-parent-of(walter, george)  => fact
    is-sibling-of(bill, george)  => rule is-sibling-of(?x, ?y) => is-parent-of(?p, ?x), is-parent-of(?p, ?y), not-equal(?x, ?y)
      is-parent-of(doris, bill)  => fact
      is-parent-of(doris, george)  => fact
    has-gender(bill, male)  => fact
  is-uncle-of(bill, anna)
  is-uncle-of(bill, mark)  => rule ...
  ...
```

Here is how to read it.

- **The top line** is the answer being derived. The part before `=>` is the goal with its variables
  filled in; the part after is the reason it holds. `=> rule` names the rule and repeats its body.
- **The lines under it** are the conditions of that rule, in the order the body wrote them: a parent
  of Anna, a sibling of that parent, and that sibling's gender. The tree is indented one level per
  body.
- **A leaf** ends in `=> fact`. It is a stored triple and there is nothing below it. Every branch
  ends in facts; nothing in the tree has to be taken on trust.
- **The last line** of each block repeats the answer alone. That is the result the tree justifies.

The same fact form is used in the tree, in `/facts`, and in the default answer. The `=>` arrow is the
one `Rule.text` prints and the one you type at the prompt; the `.kb` files write `=>` instead.

Remember from chapter 1 that a ground line adds a fact rather than asking a question — a line whose
predicate is an ordinary name, that is; a lone value and a ground constraint are only reported.
Running `--verbose` does not change that: `is-uncle-of(bill, anna)` is still a ground line, so it is
added and there is no search to show. Leave a variable to get a proof.

## One answer can have more than one derivation

Look at the two `is-sibling-of(bill, george)` blocks under Anna's answer. They are not duplicates:

- the first reaches the sibling conclusion through `is-parent-of(walter, bill)` and
  `is-parent-of(walter, george)`;
- the second reaches it through `is-parent-of(doris, bill)` and `is-parent-of(doris, george)`.

The sibling rule only asks that the two people share **at least one** parent, so both derivations
are valid. The solver keeps both rather than silently dropping one, because a reasoner that hides a
reason is hiding information. That is also why a half-sibling counts: one shared parent is enough.

Each of the six answers gets its own tree, and each tree is built the same way. Bill is an uncle of
Anna and Mark through George, and of Clara, Jack, Nina, and Oliver through Henry. Those two sibling
blocks appear under every child of that brother.

## Depth

The uncle rule needs the sibling rule, which needs the parent facts. That is two rule levels. The
solver's depth budget counts how many rule levels it may descend; `--depth` sets it, and the default
is `8`.

`--depth 2` is enough for `is-uncle-of`:

```text
> micro-expert --depth 2
? is-uncle-of(bill, ?p)
  is-uncle-of(bill, anna)
  is-uncle-of(bill, mark)
  ...
```

`--depth 1` is not, and the run says so instead of failing silently:

```text
> micro-expert --depth 1
? is-uncle-of(bill, ?p)
  no solution found at depth 1
  A solution would need one of these:
    a fact like is-uncle-of(bill, ?p)
    through rule is-uncle-of(?x, ?y) => is-parent-of(?p, ?y), is-sibling-of(?x, ?p), has-gender(?x, male)
      is-sibling-of(bill, ?p')
    (a name ending in ' is the rule's own variable, not one you asked about)
```

The session then asks for a value, as it does whenever a question has no answer; chapter 3 is
entirely about that loop. The report already tells you what a deeper run would do: it needs a
sibling of Bill, and that is one rule level below the goal.

`--depth 0` means facts only. A question whose answer is a stored fact still works; a question that
needs any rule answers nothing, because no rule may be used. It is a quick way to separate "stored"
from "derived".

The bound is a budget, not a fixed chain length: a rule that nests two derived conditions can spend
more than one level on its body. The default of 8 leaves plenty of room for the shipped family,
whose longest chain is three rules (`shares-age-group-with` through `belongs-to-age-group` to
`has-age`).

## Cycles

A rule may be symmetric, and the shipped knowledge base has one:

```prolog
married-to(?y, ?x) => married-to(?x, ?y)
```

Ask `married-to(walter, doris)` and the fact proves it. Ask `married-to(doris, ?who)` and the rule
turns the stored fact around. If the search were naive, it could then apply the rule again to its own
result forever. It does not, because the search keeps the chain of goals on the current branch and
refuses to re-enter a goal it is already inside. Goals are compared with variables renamed away, so
`?x` and `?x_7` are recognized as the same goal rather than two fresh ones.

You do not need to write cycle guards in rules. `--depth` is still there as a backstop, and a query
that seems to need an unreasonable depth is usually a sign that a rule is written too generally.

## Proofs in words

`--nlp` says the answers as sentences, and with `--verbose` it says the trees too:

```text
> micro-expert --verbose --nlp
? is-uncle-of(bill, ?p)
  bill is uncle of anna  => rule ?x is uncle of ?y => ?p is parent of ?y, ?x is sibling of ?p, ?x has gender male
    george is parent of anna  => fact
    bill is sibling of george  => rule ?x is sibling of ?y => ?p is parent of ?x, ?p is parent of ?y, not-equal(?x, ?y)
      walter is parent of bill  => fact
      walter is parent of george  => fact
    ...
  bill is uncle of anna
```

Facts and rule heads become sentences by the same dashes-to-spaces rule. A condition that is a
constraint rather than a goal, such as `not-equal(?x, ?y)`, stays as written, because it has no
sentence to be said in. The structure is unchanged: one line per step, indented by body level, and
each line names either a fact or a rule as its reason.

## Naming the weakest reading

An answer a rule concludes carries the weakest confidence among the readings its body stood on, and
the tree shows where each reading came from but not which one set the number. `/why` names it:

```text
> /why is-grandparent-of(bill, ?g)
  is-grandparent-of(bill, anna) ~ 40%
  weakest: is-parent-of(bill, tim) ~ 40%
```

The answer is printed as the prompt would print it, and the line under it is the reading the number
was inherited from - here a parent fact a service was 40% sure of, beside one it was 90% sure of.
Readings that tie are named together, since they decided it together. A certain answer inherited
nothing less, and a fact the session holds is its own reading, so neither gets a second line.

`/why` takes a question, so it carries what a question may: the moment named in `@`, and none of the
`~` or `#` a stored fact speaks for itself with. `/why is-uncle-of(bill, ?who) ~ 60%` is refused
rather than answered with the annotation dropped, which is what the prompt does with the same line.
With `--nlp` the answer and the line under it are both said in words.

The tree remains the answer to "how was this proved"; `/why` answers the narrower question of where a
confidence came from, and the two are read side by side.

## A claim the session holds twice

A fact is identified by what it says and how sure it is, so the same claim at two certainties is two
facts. State a reading at 40% beside the one the session already holds and `/facts` lists both
without remarking that they are one claim:

```text
> is-parent-of(bill, tim) ~ 40%
  added is-parent-of(bill, tim) ~ 40%
> /conflicts
  1 claim the session holds more than once
    is-parent-of(bill, tim)
      is-parent-of(bill, tim)
      is-parent-of(bill, tim) ~ 40%
```

Each claim is printed once, with no certainty and no service, and under it every reading the session
holds, in the order the search tries them. One claim at two certainties, one claim from two services,
one claim a file and a service both state - each reads this way.

The report has a second section for the other way a session can disagree with itself: one question at
one moment answered two ways. Its objects differ, so it is not a claim held twice and certainty is not
what is at stake - a rule uses whichever fact it meets first. At least one side has to be a service's
reading, since two lines written by hand may both be true (henry is a parent of oliver and of clara),
and the question is printed with its object left open, each answer under it in the order the search
tries them. An answer that stands on one of those readings names the other under it, as
`also held: has-temperature(lab, 21.5) @ 2026-11-25`.

The comparison is the one `claimFor` makes when a service answers again: same subject, predicate,
object and moment, whatever the certainty. The day a reading was answered on is what decides the
replacement, since it is what makes the held line stale: an answer from a later day takes the line
the earlier one stood on however sure it is, and two readings of one day are decided by certainty
the way a `unique(...)` correction is, so a reading a service was 40% sure of does not take the
place of the 90% one of the same day. The moment in `@` is part of the claim, so two hours of one
variable are two claims and no disagreement. A claim still reaches the session twice when a file
holds both lines, when both are typed at the prompt, or when an answer surer than a typed line
joins it, which is what `/conflicts` reports.

`/conflicts` reports and does not reconcile by itself: nothing is merged or replaced, and both
lines stay things a rule may use until you say otherwise. To settle one, `/retract` the reading you
would rather not answer from; the other keeps answering, and `/undo` puts it back. Where `/why`
says where one answer's number came from, this says when two lines are one claim at two numbers - a
thing to see before trusting either.

The report is something you ask for, and the arrival says it too: a reading that answers a question
the session already answers differently says so as it is added, and a reading that lands below the
one already answering says it will not answer. Without that second line the reading looks accepted
and is simply never used, since only the most certain reading of a claim answers.

With nothing held twice it says so and stops:

```text
> /conflicts
  every claim the session holds, it holds once
```

The report is not the only place it shows. An answer that stands on one of those readings carries
the other certainties under it, where the number is read:

```text
> is-parent-of(bill, ?p)
  is-parent-of(bill, tim)
  also held at 40%: is-parent-of(bill, tim)
  is-parent-of(bill, tim) ~ 40%
```

The line names the certainties the answer's reading does not carry - as a number, since a 100%
reading prints with none - and the claim as it reads with no annotations, because the second
certainty is what the session holds twice and not the service. It is said once per question,
however many answers that claim stands behind. Two services answering one claim at one certainty is
`/conflicts`' business and not this line's, which is about a second certainty; with `--nlp` the
claim is said in words as every other fact is.

Only one reading of a claim answers: the most certain. Neither the order a file puts two lines in
nor the order two services replied in decides how sure an answer is, and where two readings tie at
the top both answer, since two services at one certainty are two sources and neither is surer. The
readings below the top are not taken out of the session - `/facts` lists them, `/conflicts` reports
them, and the line under the answer names them - they simply do not answer.

## Why keep the tree at all

The tree is the difference between "the system says so" and an answer you can check. If a result is
wrong, one of three things is true, and the tree shows which:

- a fact is wrong — a leaf says something you did not mean to assert;
- a rule is wrong — a branch names a rule whose body does not mean what you thought;
- a fact is missing — there is no branch that could have produced the answer.

The first two are visible in the tree. The third is the subject of the next chapter, where the
engine reports what it would have needed.

## Try it

Run each with `--verbose` and read the top and bottom of the tree before the middle.

1. `is-grandpa-of(?x, ?y)` — how does Walter's answer differ from Doris's in chapter 1? (The gender
   condition is the only difference, which is why one predicate covers grandpas and the other
   grandmas.)
2. `is-in-law-of(?x, ?y)` — find an answer whose derivation uses the `or(...)` rule, and note that
   only one alternative appears in the tree.
3. `is-only-child-of(tim, ?who)` — read the rule's `not(...)`, then look at the tree: the negation
   has no line of its own. It proves nothing and adds no step; it only removes branches, so the
   tree shows the parent fact and stops.

Next: [3. When there is no answer](03-when-there-is-no-answer.md).
