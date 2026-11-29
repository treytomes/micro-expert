# Built-in constraints

A constraint is a condition checked against the bindings the goals before it have made. It adds
no step to a proof tree and asks for no fact in a missing-fact report. Seven names are built in
and reserved inside rule bodies — `not-equal`, `equal`, `years-since`, `less-than`,
`less-than-or-equal`, `greater-than`, `greater-than-or-equal` — and all take exactly two non-empty
fields, read by the same term reader as a fact's fields. Only `equal` and `years-since` bind.

## `not-equal`

Any types. `not-equal(1, "1")` passes (a number and text are different terms);
`not-equal(1, 1.0)` and `not-equal(1e3, 1000)` fail (each pair reads as one number).

Read as they stand: two different unbound variables are two different terms, so
`not-equal(?x, ?y)` passes vacuously before either is bound — put it after the conditions that
give it something to compare. `not-equal(?x, ?x)` never holds. It never binds a variable.

```prolog
is-sibling-of(?x, ?y) => and(is-parent-of(?p, ?x), is-parent-of(?p, ?y), not-equal(?x, ?y))
```

## `equal`

`equal` is the constraint that binds by unification: either field may be a variable and take the
other side's value. `equal(?a, ?b)` with both free links them, and the next condition that binds
either binds both. Both ground, it just checks
(`equal(1, 1.0)` passes, `equal("24", 24)` fails because the quoted one is text).

That is how a body says "the same one" about a value it has only just reached:

```prolog
shares-age-group-with(?x, ?y) => and(belongs-to-age-group(?x, ?g), equal(?g, ?h), belongs-to-age-group(?y, ?h), not-equal(?x, ?y))
```

Because `equal(?g, ?h)` binds `?h` immediately, the second `belongs-to-age-group` goes looking
with the group already known. Anything `equal` settles is visible after it, in the answer, and in
the missing-fact report.

## `years-since`

The one constraint that works a value out rather than only checking one:
`years-since("1948-03-14", ?n)` binds `?n` to the whole years between that date and **today**. A
birthday that has not come round yet this year is not counted.

- Both ground: it checks. In 2026, `years-since("1948-03-14", 78)` passes; `79` does not.
- The first field must be a `YYYY-MM-DD` date the reader takes; `yesterday`, `1948-3-14` and
  `2019-02-30` all end the branch.
- Today is the host clock, unless `triples.today` is pinned (`{year, month, day}`) — the test
  suite pins it so a birthday cannot change an answer.

```prolog
has-age(?x, ?n) => and(has-birthdate(?x, ?b), years-since(?b, ?n))
```

## Comparisons

Arithmetic, strict where the name says:

| Call | Holds |
| --- | --- |
| `less-than(9, 18)` | yes; `less-than(18, 18)` no |
| `less-than-or-equal(18, 18)` | yes |
| `greater-than(18, 18)` | no |
| `greater-than-or-equal(18, 18)` | yes |

A side that is not a number ends the branch instead of passing for zero: text, a quoted number
(`"9"`), and an unbound variable all fail. This matters because text comparison would sort `"9"`
after `"18"`.

A comparison on a variable a later condition would bind cannot wait — it is checked where it
stands. Order the binding goal first:

```prolog
belongs-to-age-group(?x, child) => and(has-age(?x, ?n), less-than-or-equal(?n, 18))
```

## Grouping and negation

A constraint is a condition, so it nests anywhere a condition does. `not(not-equal(?x, 1))`
holds exactly when `?x` is 1; `or(equal(?x, 1), equal(?x, 2))` holds for either value.

## At the prompt

The names are shapes a body checks, not predicates a fact stores or a question asks:

```text
less-than-or-equal(5, 3)   →   false
```

A constraint that still holds a variable is refused; [`session.md`](session.md) has the wording.

A malformed constraint refuses the whole entry: one field, three fields, an empty field, no
closing parenthesis. The `.kb` readers themselves do not refuse these names — a facts file can
store `not-equal(a, b)` as a triple — because they only see the shape of a line; the prompt is
where a line becomes fact, question or check.
