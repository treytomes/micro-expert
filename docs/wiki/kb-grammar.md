# The `.kb` grammar

`.kb` files are the text form of the knowledge base. Three of them make a domain: the facts,
the rules, and the schema — `data/facts.kb`, `data/rules.kb` and `data/schema.kb` in the
folder this program ships. One reader accepts all three, `src/knowledge.ms`, and it reads
each field of a fact through the term reader in `src/triples.ms`, so one grammar covers the
three files and the terms in them.

## Notation

This is ISO/IEC 14977 BNF, with the two extensions everyone writes anyway:

| Form | Meaning |
| --- | --- |
| `<name>` | a production |
| `"text"` | a terminal, exactly those characters |
| `[ x ]` | `x`, or nothing |
| `{ x }` | `x`, zero or more times |
| `x - y` | everything in `x` that is not in `y` |
| `; ...` | a comment on the grammar, to the end of the line |

Spaces and tabs are insignificant between tokens — around a name, a field, a condition, an
annotation, an entry — and significant only inside a `<text>` field, where they are part of the value. A
leading or trailing space is trimmed from every field, so a value always begins and ends on
a character that is not a space or a tab.

## The grammar

```bnf
<document>         ::= { <entry> }

<entry>            ::= <statement>                  ; one or more physical lines, joined

<statement>        ::= <fact>                       ; facts.kb
                     | <rule>                       ; rules.kb
                     | <schema-line>                ; schema.kb

<fact>             ::= <call> [ <annotation> [ <annotation> [ <annotation> ] ] ]
                     ; predicate(subject, object), then when it holds, how confident, and
                     ; which service answered it and when
<call>             ::= <name> <field-list>          ; the bare triple: a head, or a condition
<rule>             ::= <call> "=>" <body>
<schema-line>      ::= <name> <type-list>           ; predicate(field type, field type)

<body>             ::= <condition> { "," <condition> }

<condition>        ::= <grouping> | <constraint> | <call>

<grouping>         ::= <and> | <or> | <not>
<and>              ::= "and" <condition-list>
<or>               ::= "or"  <condition-list>
<not>              ::= "not" "(" <condition> ")"

<constraint>       ::= <constraint-name> <field-list>

<constraint-name>  ::= "not-equal"
                     | "equal"
                     | "years-since"
                     | "less-than"
                     | "less-than-or-equal"
                     | "greater-than"
                     | "greater-than-or-equal"

<condition-list>   ::= "(" <condition> { "," <condition> } ")"
<field-list>       ::= "(" <field> "," <field> ")"
<type-list>        ::= "(" <schema-type> "," <schema-type> ")"

<annotation>       ::= <temporal-annotation> | <confidence-annotation> | <source-annotation>
                     ; each at most once, in any order

<temporal-annotation> ::= "@" ( <moment> | <timespan> )
<moment>           ::= <date> | <time> | <datetime>
                     ; any text the date reader parses as a DateTime
<timespan>         ::= "[" <moment> "," <moment> "]"
                     ; any text the date reader parses as a TimeSpan
<date>             ::= <digits> "-" <digits> [ "-" <digits> ]
                     ; yyyy-MM-dd or yyyy-MM, a month or a day of one digit too
<time>             ::= <digits> ":" <digits> [ ":" <digits> ]
                     ; HH:mm:ss or HH:mm, an hour of one digit too
<datetime>         ::= <date> " " <time>
                     ; either side as short as it likes

<confidence-annotation> ::= "~" <number> "%"
                     ; any floating point number from 0 to 100
<source-annotation> ::= "#" <service> "/" <endpoint> <moment>
                     ; who answered the fact, and the day they were asked

<field>            ::= <variable> | <number> | <text>
<variable>         ::= "?" <text>
<number>           ::= [ "-" ] <mantissa> [ <exponent> ]
<mantissa>         ::= <digits> [ "." { <digit> } ] | "." <digits>
<exponent>         ::= ( "e" | "E" ) [ "+" | "-" ] <digits>
<digits>           ::= <digit> { <digit> }

<text>             ::= <text-character> { <text-character> }
                     ; no top-level "," and no unbalanced "(" or ")";
                     ; and neither a <number> nor beginning with "?"

<name>             ::= <section> { "-" <section> }
                     ; lower case, sections joined by "-", none empty: is-parent-of
<section>          ::= <name-character> { <name-character> }
<name-character>   ::= <letter> | <digit>
<letter>           ::= "a" … "z"
<digit>            ::= "0" … "9"

<schema-type>      ::= <field-type>
                     | "unique" "(" <field-type> ")"
<field-type>       ::= <type-word> { "|" <type-word> }
<type-word>        ::= <text>
                     ; "number", "text", "boolean", "date", "time", "datetime",
                     ; or one value of a list
```

## Entries and lines

A file is read as physical lines, and an entry is one statement however many lines it
takes. Each physical line loses everything from its first `//` — that is its comment — and
the pieces are joined with a space. The entry ends on the first line after which the text
gathered so far has no unclosed `(` and does not end with `=>`:

```bnf
<entry>            ::= { <physical-line> }          ; while the text is still open, see below
<physical-line>    ::= <content> [ "//" <comment> ]
```

The reader's own test of "still open" is exactly two conditions, so this is the whole rule:

1. Take the next physical line.
2. Remove everything from its first `//`.
3. Append what is left to the entry, after a space.
4. If the text now has more `(` than `)` — a call is still open — or its trimmed end is `=>`,
   take the next line and go to 2.
5. Trim the text. If nothing is left, the entry is skipped: it was blank, or comments only.

That is why a body may be broken after its arrow or anywhere inside its parentheses, and
why nothing else may be broken:

```prolog
is-uncle-of(?x, ?y) => and(
	is-parent-of(?p, ?y),
	is-sibling-of(?x, ?p),
	has-gender(?x, male))

married-to(?y, ?x) =>
	married-to(?x, ?y)
```

A line ends at a line break, `\n` or `\r\n`, and the last line of a file need not end with
one. A file's line endings therefore make no difference to how it reads.

## Terms

Every field of a fact, and either side of a constraint, is one term, read by `termOf`:

- `?name` is a variable — an unknown, to be bound by the search.
- A `<number>` is a number, and is written bare.
- A field in double quotes is text: the quotes say where it ends, and what they hold is that
  text, never a number or a variable — `"24"` is the text `24`, and a `number` field refuses
  it.
- Anything else is text: the string itself, as it stands.

A number is written as one:

```bnf
<number>           ::= [ "-" ] <mantissa> [ <exponent> ]
<mantissa>         ::= <digits> [ "." { <digit> } ] | "." <digits>
<exponent>         ::= ( "e" | "E" ) [ "+" | "-" ] <digits>
```

So `24`, `-3`, `24.5`, `.5`, `5.` and `1e3` are numbers, and `1E-3` is one too. The
exponent needs a digit on each side of the `e`, the mantissa needs at least one digit, and
`-` may only open the number: `1e`, `e3`, `-`, `+5` and `1.2.3` all stay text, which is why
a mistyped age is a name no rule can reach rather than a zero.

Text is the rest. Bare, it has no top-level comma, since that separates fields and
conditions, and no unbalanced parenthesis, since that decides where a call ends and where an
entry continues. A value holding one of those is written in quotes, `has-home-town(guid,
"Dallas, TX")`, and so is a value that would otherwise read as a number or a variable; the
quotes are syntax, not part of the text, there is no escape for a double quote inside one,
and an unclosed quote refuses the entry. So `has-age(tim, "24")` is the text `24`, and the
schema refuses it where a number belongs. Two sequences cannot appear bare in a field: `//`,
because a comment starts there wherever it stands on the line, and, in a rule, `=>`, because
that splits the line into head and body; in quotes both are ordinary text.

## Predicate names

A name is lower case, its sections joined by `-`, none of them empty, and each of them
letters and digits. The first section starts with a letter, so a name never reads as a
number; a later one may open with a digit, which is how `has-1-child` is written. `is-parent-of`,
`married-to` and `has-1-child` are names; `Parent-Of`, `2nd-child`, `parent--of`,
`parent_of` and `parent of` are not.

The rule is not about the search - nothing in unification or proof cares what a predicate is
called. It is about saying a result: with `--nlp` an answer is said as a sentence, and the
sentence is the name with its dashes opened to spaces, so `has-uncle(oliver, zed)` is said
`oliver has uncle zed`. The name is the words, so there is no second table saying what each
predicate means, and a name no sentence could be made of is refused where it is read: in a
facts or rules file, in a schema line, and at the prompt. `?p(bill, susan)` is the one thing
that is not a name - a variable stands there - and an answer holding one keeps the fact form.

## Facts

```bnf
<fact>             ::= <call> [ <annotation> [ <annotation> [ <annotation> ] ] ]
<call>             ::= <name> <field-list>
<field-list>       ::= "(" <field> "," <field> ")"
<annotation>       ::= <temporal-annotation> | <confidence-annotation> | <source-annotation>
```

One fact is one triple, `predicate(subject, object)`, and a facts file is one fact per
entry. Exactly two fields: `is-parent-of(walter)` is refused, and so is a call with nothing in
its parentheses or a field with no text in it.

After the closing `)` a fact may carry three annotations: when it holds, how confident we are
that it does, and which service answered it and when. All are optional, so a fact may carry
any of them or none; they may stand in any order, and each appears at most once. Anything else
after the `)` is refused rather than read — a second call, a lone `@`, `~` or `#`, the same
annotation twice.

```prolog
has-birthdate(walter, 1948-03-14)
married-to(walter, doris)
won-prize(bill, sprint) @ 2002-04-05
works-at(tim, school) ~ 80%
wakes-up(anna, early) ~ 60% @ 07:30:00
```

The first two carry neither annotation, so each is `~ 100%` and not time-bound, which is what
every fact written before the annotations existed says.

Both doors read this. A fact typed at the prompt takes the same annotations through the same
reader, so `won-prize(bill, sprint) @ 2002-04-05` typed there is the fact the same line in a
 file is — kept with its text, and written back in that form by `/save-facts`.

A question may name the moment it wants, which is the one part of a fact's annotations that is
also part of a search. `has-temperature-2m(berlin, ?t) @ ?when` takes the moment of each reading
into `?when`, so a day of readings comes back with each answer's hour; `... @ 2026-11-22 20:30`
takes only a reading whose span holds that instant, which is how a question asks for one hour out
of a day. '@' may also hold a call that works the moment out rather than naming it:
`add-hours(has-time(?place, ?now), 3)` is three hours after the clock at the place, and the
reading whose span covers that moment is the one that answers. `has-time` names `session` for the
machine's own clock, and a place for the clock there: the machine's own when the session is
located at that place, otherwise its clock moved by how far the place and the machine stand from
UTC, which is a fact a service answers with. A place whose clock the session knows nothing about
has none, rather than the machine's standing in for it, and neither has a place whose offset was
answered on an earlier day: an offset is a reading, a place may have moved its clocks since, so
yesterday's is left out and the service is asked again rather than a stale clock answering: a
question that asks only what time it is at a place is missing that place's offset, and the map
answers it with a reply read for the zone alone. Reading a clock takes two offsets - the place's and
the machine's own - so a question missing both asks for both, and one that does not even know where
the machine is asks that first: the lookup that says where it is says how far its clock stands. `add-hours` moves a moment; `add`,
`subtract`, `multiply` and `divide` work out a number from two numbers, nested as deep as a
conversion needs, `round(value, places)` cuts a number to that many decimal places, and
`log(value, base)` is the log of a value in that base - the word `e` for the natural one - which is
how a file of probabilities reaches the log space `log-sum-exp` adds in, and `exp(log, base)` is
that base raised to it, so a log is reported as the probability it stands for again;
`equal(?f, add(divide(multiply(?c, 9), 5), 32))` in a constraint field is Celsius
in Fahrenheit, which is the only place a number is compared, since '@' holds a moment, and
`data/rules.kb` carries that pair as `has-fahrenheit-value` and `has-celsius-value`: each reads the
other's predicate and works the value out, so the reading in one unit answers the other and the
hour the reading covers comes through with it: a question that asks for one hour takes only the
conversion whose reading covered it, and the hour is what `@ ?when` takes. Both fields
must be numbers already - a word or a moment has no value, so the call settles nothing rather than
something surprising - and a division by zero has no value either. They are floating point, so a
conversion and its reverse print the same number without being the same one: a round trip lands a
hair from where it started unless the way back rounds it, which is what `round` is for. The pair in
`data/rules.kb` rounds to six places, so converting and converting back lands exactly on the reading
it started from, and a question cannot answer with a chain of near-copies.

A line that is only one of those calls is a value with an answer rather than a fact to store:
`add(3, 5)` typed at the prompt is `8`, and `round(2.567, 2)` is `2.57`, worked out where they are
typed. They need no '@' and no clock, which is the difference between them and the calls that read
one: `has-time` asks what time it is, and `add-hours` moves a moment it is handed, so a line naming
either is still not a fact. A call that still holds a variable, or divides by zero, has no value to
give and says so instead of being stored. None of the calls is a
fact, so none is stored, saved, or listed among the facts a session holds. The rest stay a stored fact's own: `~` and `#` are refused on a question rather than
answered with them dropped, a constraint line takes none at all, and a rule's head and every
condition are written bare, so an annotation on either is refused wherever the rule is read.

### When a fact holds

`@` followed by a date, a time, a datetime, or a span between two of them, says when the
fact holds: the one instant it happened, or the range of instants it covers.

```bnf
<temporal-annotation> ::= "@" ( <moment> | <timespan> )
<moment>           ::= <date> | <time> | <datetime>
<timespan>         ::= "[" <moment> "," <moment> "]"
```

A moment is any text the date reader parses as a `DateTime` — `2002-04-05`, `07:30:00`,
`2002-04-05 07:30:00` — and a part may be left short the way a person writes one, since the
annotation is read through the same reader that fills a short part in: `2019-04` is the first
of that month, `09:30` the start of that minute, and `2019-4-1` the first of April. The fact
keeps the text as it was written, so nothing here rewrites `2019-04` as `2019-04-01`; a text
the reader refuses, `2019-02-30` or `25:00:00`, is refused with it.

A fact with no `@` is not time-bound. It holds at no particular instant, and no question about
when it holds can separate it from a fact that carries one.

A span is any text the date reader parses as a `TimeSpan`: two moments in square brackets
with a comma between them, each as short as it likes. Both of its ends count, so a fact
holding `@ [2019-04-01 09:00:00, 2019-04-01 17:00:00]` holds at 09:00:00 and at 17:00:00 as
well as between. A span written the other way round covers the same instants,
since what it names is the ground between the two. The span stays on the line of the fact it
annotates: only `(` and `)` decide whether an entry runs on to the next line, so a line
ending in `[` does not.

```prolog
won-prize(bill, sprint) @ 2002-04-05
works-at(tim, school) @ [2019-04-01 09:00:00, 2019-04-01 17:00:00]
wakes-up(anna, early) @ 07:30:00
```

### How confident a fact is

```bnf
<confidence-annotation> ::= "~" <number> "%"
```

`~` followed by a number and a `%` says how confident we are that the fact holds. It is any
floating point number from 0 to 100 — `~ 87.5%` is a confidence — and a number outside that
range is refused.

A fact with no `~` is `~ 100%`: we are fully confident of it, which is what saying nothing
has always meant. The annotations do not depend on each other, so a fact may be sure of
when it holds, unsure, sure of an instant, or neither.

`~` is a credence in that line and nothing else. Readings are not shares of a whole: nothing
requires a group of them to add to 100, and nothing here reads one as a distribution, so
`belongs-to-topic(sentence-7, 3) ~ 62%` says how sure that reading is and not where the other
38% went. A group that has to add up says so in facts of its own — hold each reading's weight,
and the group's mass beside it, then divide — since `sum` and `divide` are values a rule can put
on either side of an `equal`. The arithmetic is then in the knowledge base where a reader can see
it, rather than in an annotation that only looks like a share.

```prolog
works-at(tim, school) @ [2019-04-01 09:00:00, 2019-04-01 17:00:00] ~ 80%
works-at(tim, school) ~ 80% @ [2019-04-01 09:00:00, 2019-04-01 17:00:00]
```

The last two lines are one fact written twice: the annotations may stand in either order.

### Which service answered a fact

```bnf
<source-annotation> ::= "#" <service> "/" <endpoint> <moment>
```

An annotation opens only after the call's closing `)`, so a `#` inside a value is part of the
value: `has-home-town(guid, "Dallas #1")` is one field holding a hash, and
`has-home-town(guid, "Dallas #1") # ipwho.is/lookup 2026-11-21` is that fact plus its source.

`#` followed by the service and endpoint that answered the fact, and the day they were asked,
says where the fact came from: `open-meteo/forecast`, `geocode.maps.co/search`,
`ipwho.is/lookup`. The service and the endpoint are one word each, joined by `/`, and the day
is a moment the date reader takes.

A fact with no `#` is nobody's answer: it was typed, or loaded from a file that had been. A
fact a service answered carries one, so a session — or a facts file it saves, since a fact's
line is what a file writes — can tell the two apart, and see how stale the answer is by its
day. Fetching the same fact again on another day is fetching the same claim: a session replaces
the line the earlier answer stood on with the newer one rather than keeping two, and a typed
fact that says the same thing is not written over at all. A question that would be answered by
a reading from an earlier day asks the service again before it answers, so an answer is today's
reading and not yesterday's; a reading nothing can fetch again still answers, rather than the
reader being asked for a fact the session holds, and the transcript says which day that reading
is from - the note carries the line a facts file would, its annotation with it, and only the
readings the answer stands on are named.

```prolog
has-location(session, place-4f2c) # ipwho.is/lookup 2026-11-21
has-temperature-2m(berlin, 18.4) @ [2026-11-21 09:00:00, 2026-11-21 10:00:00] # open-meteo/forecast 2026-11-21
```

A fact is known by its whole line, annotations and all, so those two lines are one fact and
`works-at(tim, school) @ 2002-04-05 ~ 80%` is another. Two facts that differ only in when they
hold, or only in how sure we are, are two facts: a reading at 1 pm and a reading at 2 pm sit
beside each other rather than one being taken for the other. An answer carries the annotation of
the fact it came from, and one a rule concluded carries the window its readings share (see
Rules), so a question about two hours says which hour each answer covers; with
`--nlp` it says so in words as well - `berlin has precipitation 4.1 during [2026-11-22 00:00,
2026-11-22 01:00], 40% confident` - rather than printing one sentence twice.

## Rules

```bnf
<rule>             ::= <call> "=>" <body>
<body>             ::= <condition> { "," <condition> }
<condition>        ::= <grouping> | <constraint> | <call>
```

A rule is one head and one body, joined by `=>`, which appears exactly once. The head is a
call: exactly two fields, and no annotation, since `@` and `~` say when a stored fact holds
rather than what follows from others. The body is one condition, or a comma-delimited list of
them — the implied *and*. A condition is a call, a constraint, or a grouping, and a call
there carries no annotation either.

The three groupings say their own name:

```bnf
<and>              ::= "and" <condition-list>
<or>               ::= "or"  <condition-list>
<not>              ::= "not" "(" <condition> ")"
<condition-list>   ::= "(" <condition> { "," <condition> } ")"
```

`and(...)` and `or(...)` take one condition or more; `and()` and `or()` are refused.
`and(...)` flattens into the conditions it holds, and nests without limit, so a body may say
its implied *and* out loud in any shape. `or(...)` becomes one condition holding
alternatives, each of which is a condition of its own, so `or(and(a, b), c)` reads as it
looks. `not(...)` takes exactly one condition — a body of several has to be joined out loud
as `not(and(a, b))`, and `not(a, b)` is refused rather than guessed at.

```prolog
is-sibling-of(?x, ?y) => and(is-parent-of(?p, ?x), is-parent-of(?p, ?y), not-equal(?x, ?y))
is-in-law-of(?x, ?y) => or(and(married-to(?x, ?p), is-sibling-of(?p, ?y)), and(is-sibling-of(?x, ?p), married-to(?p, ?y)))
is-only-child-of(?x, ?y) => and(is-parent-of(?y, ?x), not(is-sibling-of(?x, ?q)))
```

### When a conclusion holds

A rule says what follows, not when: neither its head nor a condition carries an annotation, so
the conclusion takes the time its body's readings share. Each reading a condition stood on is
read as a half-open interval — an hour whose span ends at 18:00 stops there — and the conclusion
holds for what they all cover, or, when they cover nothing together, for the span they cover
between them. A frost at 17:00–18:00 and rain at 20:00–21:00 therefore conclude over
17:00–21:00, a span that says the rule reasoned across those hours rather than that the claim was
true at one of them; a frost and rain in the same hour conclude over that hour. A body that also
stands on a fact with no `@` is timed by the reading it used, and a body of bare facts concludes
nothing about when. The window is what a question matches and what `@ ?when` binds, so a
question inside the span answers and one beyond it does not.

### A predicate a fact names

A condition's predicate may be a variable, and a fact may hold the name it stands for: written as
text in an object field, bound, then used where the name would be.

```prolog
has-transition-name(1, has-log-transition-to-1)   // which predicate state 1's cells carry
has-log-transition-to-1(0, -0.693147)             // ...and the cells themselves
has-log-transition-to-1(1, -0.510826)
```

The name is text — a bare word may hold it, since a name in an object field is text like any
other — and it is bound before the condition that uses it is proved:

```prolog
has-log-alpha(?row, ?log) =>
  and(at-slice(?row, ?t), equal(?previous-slice, subtract(?t, 1)), is-state(?row, ?to),
      is-state(?likelihood, ?to), has-log-likelihood(?likelihood, ?evidence),
      equal(?log-total, log-sum-exp(?term,
        and(at-slice(?previous, ?previous-slice), is-state(?previous, ?from),
            has-log-alpha(?previous, ?before), has-transition-name(?to, ?name),
            ?name(?from, ?transition), equal(?term, add(?before, ?transition))))),
      equal(?log, add(?evidence, ?log-total)))
```

`?name(?from, ?transition)` is a call whose predicate is a variable, and it is read the way the
same call would be with the name written out: the facts are grouped by predicate once a query
starts, so a predicate settled before the condition is proved still costs one lookup, and a family
of predicates needs one binding rather than one rule each. What it cannot do is build a name: the
text has to be written, in a fact or in a variable bound from one, so `?name` stands for a name a
file holds and never for one assembled at proof time.

The shape earns its facts when the alternative is a join: a cell a predecessor reads through three
predicates — `is-to`, `is-from` and `has-log-transition` — is one `?name` condition here.
`bench/logchain.ms` measures the difference over a three-state chain: 7.5 ms of a 33 ms slice.
Its cost is the schema: each state's cells name a predicate of their own, so a schema that
declares predicates declares the whole family, and one it does not know reads as a predicate
taking any number of values at one moment.

## Constraints

```bnf
<constraint>       ::= <constraint-name> <field-list>
<constraint-name>  ::= "not-equal" | "equal" | "years-since"
                     | "less-than" | "less-than-or-equal"
                     | "greater-than" | "greater-than-or-equal"
```

A constraint is a condition that is checked against the bindings rather than proved by
search, and it is written as a call so that a body keeps one shape. It takes exactly two
fields, both non-empty: `not-equal(?x)` and `equal(?n)` are refused.

`not-equal` and `equal` read their fields as they are, whatever type they hold; `equal` can
also bind a field that is still a variable. `years-since` reads its first field as a
`YYYY-MM-DD` date and binds the second to the whole years since it. The four comparisons read
arithmetically and
need a number on each side, so a name never passes for a zero.

```prolog
is-sibling-of(?x, ?y) => and(is-parent-of(?p, ?x), is-parent-of(?p, ?y), not-equal(?x, ?y))
belongs-to-age-group(?x, child) => and(has-age(?x, ?n), less-than-or-equal(?n, 18))
shares-age-group-with(?x, ?y) => and(belongs-to-age-group(?x, ?g), equal(?g, ?h), belongs-to-age-group(?y, ?h), not-equal(?x, ?y))
```

## The schema

```bnf
<schema-line>      ::= <name> <type-list>
<type-list>        ::= "(" <schema-type> "," <schema-type> ")"
<schema-type>      ::= <field-type>
                     | "unique" "(" <field-type> ")"
<field-type>       ::= <type-word> { "|" <type-word> }
<type-word>        ::= <text>
```

One line per predicate, giving the type of each field in the order a fact writes them.
Exactly two field types, both non-empty. A type is one of these:

| Type | What fits it |
| --- | --- |
| `number` | any number, whole or fractional |
| `text` | any text |
| `boolean` | the word `true` or the word `false` |
| `date` | a calendar date, `yyyy-MM-dd`: `2019-04-01`, a month or a day one or two digits |
| `time` | a clock time, `HH:mm:ss`: `09:30:00`, an hour one or two digits |
| `datetime` | a date and a clock time, `yyyy-MM-dd HH:mm:ss`: `2019-04-01 09:30:00` |
| `a\|b\|c` | one of these words, exactly |
| `unique(t)` | a value of type `t`, and at most one of them per subject |

The three date types keep their value as text in the fact, in the one shape the type
fixes, and a value written any other way - or a day the calendar does not have - is
refused like any other misfit. A time is written to the second, so one clock time has one
spelling and a `unique(time)` field cannot hold both `09:30` and `09:30:00` for one
subject. `src/temporal.ms` reads a fitting value into a `DateTime`, which formats it, moves it
by seconds and orders it against another of its kind. A reader, unlike a fact, also takes a
part left short - `2019-04` is the first of that month, `09:30` the start of that minute - and
reads a month, a day or an hour written with one digit too, since that is how a person writes a
date by hand, and it reads the text as that instant, so a script may hand it what a person
wrote and take the full shape back. Two values in square brackets, `[2019-04-01, 2019-04-03]`,
read as the `TimeSpan` between them, and one typed on a line of its own at the prompt is read
the same way and said back as a `TimeSpan` with the two ends it kept, so a line can be read
without asking a script. A line on its own that reads as a date, a time or a datetime is said
back as a `DateTime` with its type in front, so `2019-04-01` answers `DateTime 2019-04-01`; a
line the reader refuses is still said back as the text it was. The host's own dates begin in
1970, so an older date is checked and counted by that reader rather than by the host, and
prints in its kind's one shape; a date the host can hold prints in whatever `str(...)` format
asks for.

```prolog
is-parent-of(text, text)
has-gender(text, unique(male|female))
has-birthdate(text, unique(date))
belongs-to-age-group(text, child|adult)
```

The reader accepts any non-empty type word; the meaning is what the prompt gives it. A
predicate the schema does not name is accepted as it is written, and a schema line repeats
what it says — the last line for a predicate is the one kept.

`unique(...)` is the one shape the reader takes apart rather than keeping whole, and only
to check it: it wraps exactly one field type, so `unique()` and `unique(number, number)`
are refused, as is `unique(unique(number))`, and a bare `unique` is an ordinary word, so a
domain that allows that value still writes it. What it means is about the pair rather than
the value — `has-birthdate`'s date is one per person — so it is the prompt and the facts loader
that apply it, the value set there taking the place of the one already held, and
`unique(...)` on a predicate a rule concludes is refused when the program starts, since a
derived fact is never added anywhere a second one could be.

## Names the reader treats specially

Seven names never name a fact inside a rule body. `and`, `or` and `not` are groupings there,
and the seven constraint names above are constraints there. A call spelled with one of those
names is read that way, whatever it holds.

Outside a rule body they are ordinary text, because nothing there looks for them: in a facts
file, `not-equal(a, b)` is stored as a triple whose predicate is `not-equal`, and the prompt
is what refuses such a fact rather than the file reader.

The predicate goes through the same term reader as either field, so a variable or a number
stands in the predicate's place too: `?p(a, b)` and `18(a, b)` both parse. No file in the
repo writes one.

## Where the grammar lives

| Place | What it holds |
| --- | --- |
| `src/knowledge.ms` | `entries`, `parseFacts`, `parseRules`, `parseSchema`, and the writer that puts each back |
| `src/temporal.ms` | `DateTime` and `TimeSpan`, the values behind those types |
| `src/triples.ms` | `termOf` and `isNumber`, the reading of one term, and the two annotations a fact may carry, which the file and the prompt both read |
| `test/knowledge.ms` | 141 checks on the format, a fact's annotations, and its writer |
| `test/schema.ms` | 43 checks on the schema format, the field check and the one-value rule |
| `test/temporal.ms` | 79 checks on the three date types, the shapes a text reads from (a month, a day and an hour may be one digit), the value it is read into, the span between two, and whether a value stands inside one |
| `vscode-knowledge/` | the same shape as a TextMate grammar, for highlighting only |

A refusal names the entry it came from, `line N: ...`, where `N` is the first physical line
of that entry, and a loader prefixes the file's name.
