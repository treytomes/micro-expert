# The `.kb` grammar

Everything a domain is made of is read by one reader (`src/knowledge.ms`) through one term reader
(`src/triples.ms`), so the same grammar covers facts, rules and schema, at the prompt and in a
file. The normative page is `docs/wiki/kb-grammar.md`; this is the working summary.

## Entries and lines

- One entry is one statement, however many physical lines it takes.
- A physical line loses everything from its first `//`; the pieces are joined with a space.
- The entry continues onto the next line only while the text has more `(` than `)` or ends with
  `=>`. Nothing else continues a line — a `[` does not, which is why a span stays on its fact's
  line.
- An entry that is blank after comments is skipped. Line endings do not matter.

```prolog
is-uncle-of(?x, ?y) => and(
	is-parent-of(?p, ?y),
	is-sibling-of(?x, ?p),
	has-gender(?x, male))

married-to(?y, ?x) =>
	married-to(?x, ?y)
```

## Terms

A field is a variable (`?name`), a number, quoted text, or bare text — `"24"` is text and `24`
is the number.

Numbers need a digit on each side of `e`, so `1e`, `e3`, `-`, `+5` and `1.2.3` are text. That is
deliberate: a mistyped age is a name no rule reaches rather than a zero.

Bare text cannot hold a top-level `,` (it separates fields), an unbalanced `(`/`)` (they decide
where a call ends), `//` (a comment), or — inside a rule — `=>`. Quote those values. Quotes have
no escape for an embedded `"`, and an unclosed quote refuses the entry.

A leading or trailing space is trimmed from every field.

## Predicate names

```
name      ::= section { "-" section }
section   ::= name-character { name-character }
name-character ::= "a".."z" | "0".."9"
```

Lower case, no empty section, first section starts with a letter (a later one may start with a
digit: `has-1-child`). `is-parent-of`, `married-to`, `has-temperature-2m` are names;
`Parent-Of`, `2nd-child`, `parent--of`, `parent_of`, `parent of` are refused wherever they are
read — data file, schema line, prompt, rule head and condition.

The name carries the words: `--nlp` says `has-uncle(oliver, zed)` as `oliver has uncle zed`.
There is no second table of meanings.

## Facts

```
fact       ::= name "(" field "," field ")" [ "@" moment ] [ "~" number "%" ] [ "#" service "/" endpoint moment ]
```

- Exactly two fields, both non-empty.
- One fact per entry in `facts.kb`; at the prompt a ground line is added.
- Annotations are optional, order-free, at most one of each. Anything else after `)` is refused.
- The pipe form `subject | predicate | object` is the same fact, and annotations follow its
  last field: `anna | wakes-up | early @ 2019-04-05 ~ 60%`.
- A fact is identified by its whole line, annotations included.
- A question never carries `~` or `#`; a rule head or condition carries nothing.

### `@` — when it holds

A date, a time, a datetime, or a span `[start, end]` between two of them. Ends of a span are
inclusive, and a span written backwards covers the same instants. A short part is accepted the
way a person writes it (`2019-04`, `09:30`, `2019-4-1`), and the text is kept as typed. A date
the calendar does not have (`2019-02-30`) or an hour it does not have (`25:00:00`) is refused.
No `@` means the fact is not time-bound.

In a **question**, `@ ?when` binds each answer's moment, `@ <moment>` filters to readings whose
span holds it, and `@ <call>` works the moment out (`add-hours(has-time(?place, ?now), 3)`).

### `~` — how sure

A number 0 to 100 followed by `%`. No `~` means 100%. Out of range is refused.

### `#` — who answered

`service/endpoint` (one word each, joined by `/`) plus the day it was asked:
`# open-meteo/forecast 2026-11-21`. A re-answer on a later day replaces the line the earlier
answer stood on; a typed fact that says the same is not overwritten.

## Rules

```
rule       ::= call "=>" body
body       ::= condition { "," condition }
condition  ::= grouping | constraint | call
grouping   ::= and | or | not
and        ::= "and" "(" condition { "," condition } ")"
or         ::= "or"  "(" condition { "," condition } ")"
not        ::= "not" "(" condition ")"
```

- Exactly one `=>`. The head is one call, two fields, no annotation.
- The body is one condition or a comma list — the implied `and`. `and()` and `or()` are refused;
  `not(a, b)` is refused (write `not(and(a, b))`).
- `and(...)` flattens and nests. `or(...)` holds alternatives. `not(...)` takes exactly one
  condition.
- Conditions are proved left to right with bindings carried forward, so a condition may use what
  the ones before it bound. `not(...)` passes only when no proof exists with those bindings.
- The seven constraint names (`not-equal`, `equal`, `years-since`, the four comparisons) are
  reserved inside bodies; `and`, `or`, `not` are groupings there.

### What a conclusion carries

A rule says what follows, not when. The conclusion takes the window its body's readings share
(their union when they share nothing), the weakest confidence among them, and the first reading's
source. A body of untimed facts concludes an untimed, fully confident fact.

## Schema

```
schema-line ::= name "(" field-type "," field-type ")"
field-type  ::= type-word { "|" type-word } | "unique" "(" field-type ")"
```

A field type is `number`, `text`, `boolean` (`true` or `false`), `date` (`yyyy-MM-dd`), `time`
(`HH:mm:ss`), `datetime` (`yyyy-MM-dd HH:mm:ss`), an `a|b|c` list, or `unique(t)` around one of
those. [`SKILL.md`](../SKILL.md) has the table.

- Exactly two field types; both non-empty. The last line for a predicate wins.
- Stored values of a date/time/datetime type are kept as text in that one shape; anything else,
  or a day the calendar lacks, is refused.
- `unique(t)` wraps exactly one type (`unique()`, `unique(unique(t))`, `unique(t, t)` refused). A
  bare `unique` is an ordinary word.
- `unique(...)` is enforced by the prompt and the facts loader, not the solver.
- A predicate the schema omits is accepted as written. Both stored and derived predicates belong
  in the file, because both can be typed and asked; only stored facts and questions are checked,
  never a rule's conclusion.

## Names the reader treats specially

Inside a rule body, `and`, `or`, `not` and the seven constraint names are syntax, whatever they
hold (`Equal` is an ordinary predicate). Outside a body they are ordinary text: a facts file
stores `not-equal(a, b)` as a triple, and the **prompt** is what refuses it.

The predicate itself goes through the term reader, so `?p(a, b)` and `18(a, b)` parse; no shipped
file writes one.

## Refusals you will see

| Written | Refused with |
| --- | --- |
| `is-parent-of(walter)` | `malformed spo: expected 'predicate(subject, object)' or 'subject \| predicate \| object': ...` |
| `Parent-Of(a, b)` | `a predicate is lower-case letters and digits, joined by '-': ...` |
| a bad `.kb` entry | an `error:` line naming the file, then `line N:` and the reason |
