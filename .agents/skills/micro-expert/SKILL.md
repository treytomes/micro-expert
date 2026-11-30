---
name: micro-expert
description: Talk to a micro-expert knowledge base: write facts, rules and schema files, run questions, read answers, proof trees and missing-fact reports, and drive the session with slash commands and command-line options. Use whenever the task involves asserting facts, adding rules, designing a domain, querying the engine, or explaining why an answer did or did not come back.
license: MIT
metadata:
  category: knowledge-base
  project: micro-expert
  language: MiniScript 2
---

# micro-expert

micro-expert is a small, deterministic expert system. You give it three text files — facts, rules
and a schema — and it answers `predicate(subject, object)` questions by **backward chaining**:
it unifies the goal with stored facts and with rule heads, proves each rule body in turn, and
returns the fact that proves the goal together with the tree of steps that reach it. Nothing
derived is stored; every answer is recomputed and can be explained.

There is no API, no JSON mode, no server. **The program is a REPL**, and the way to communicate
with it is to feed it one knowledge line per line of standard input.

- Entry point: `src/main.ms`, run through `micro-expert.sh` (Linux/macOS) or
  `micro-expert.bat` (Windows), which read `MINISCRIPT_EXE_PATH` and `ENTRY_POINT` from `.env`.
- Default domain: `data/facts.kb`, `data/rules.kb`, `data/schema.kb` (54 facts, 18 rules).
- References: [`reference/kb-grammar.md`](reference/kb-grammar.md) for the `.kb` format,
  [`reference/constraints.md`](reference/constraints.md) for the seven built-ins, and
  [`reference/session.md`](reference/session.md) for output and refusals.
- Worked domain: [`examples/devices/`](examples/devices/) (3 files, 3 rules, runs offline).
- Batch runner: [`scripts/ask.sh`](scripts/ask.sh).

## The one rule to remember

A line is classified by **shape**, not by intent:

| Line you send | What the session does |
| --- | --- |
| `is-parent-of(walter, bill)` | **Adds** it as a fact — a ground line is an assertion. |
| `is-uncle-of(bill, ?p)` | **Asks** it — any variable makes the line a question. |
| `is-grandparent-of(?x, ?y) => is-parent-of(?x, ?p), is-parent-of(?p, ?y)` | **Adds** it as a rule — the line holds `=>`. |
| `and(is-parent-of(?p, ?c), has-gender(?c, female))` | Asks a one-off rule body; nothing is stored. |
| `add(3, 5)` | Answers `8`; nothing is stored. |
| `less-than(5, 3)` | Answers `false` (a ground constraint is checked). |
| `oliver` | Echoes the value back as a fact would write it. |
| `/facts` | Runs a session command. |

So **a question must contain a variable.** `is-uncle-of(bill, anna)` is not "is Bill Anna's
uncle?" — it asserts that he is. To test a ground claim, ask with a variable and check whether
the answer set is empty:

```
is-uncle-of(bill, ?p)
```

## Running the engine

From the repository root:

```bash
./micro-expert.sh --offline --log-level error     # Linux/macOS, no network, no log lines
micro-expert.bat --offline --log-level error      # Windows
```

`bootstrap.sh` / `bootstrap.bat` fetch the MiniScript interpreter into `3rd-party/`, the
submodules, and a starter `.env`; they are safe to re-run. `--help` lists every option.

| Option | Meaning |
| --- | --- |
| `--depth <N>` | Maximum rule levels the search may descend. Default `8`; `0` is facts only. |
| `--verbose` | Print the proof tree before each answer. |
| `--nlp` | Say answers (and trees) as sentences instead of facts. |
| `--offline` | Refuse every network call. Use this for reproducible runs. |
| `--domain <DIR>` | Folder holding `facts.kb`, `rules.kb`, `schema.kb`. Default `data`. An absolute path may point outside the repository. |
| `--facts`, `--rules`, `--schema <FILE>` | Replace one component; the domain still supplies the other two. |
| `--min-confidence <N>` | After a low-confidence answer, add `answered at 40%, below the 50% floor`. |
| `--log-level <LEVEL>` | `debug`, `information` (default), `warning`, `error`, `fatal`. |

`--log-level error` is what a programmatic caller wants: it removes the `[INF] ...` startup and
shutdown lines. The one-line hint `Type a fact, ...` still prints, and every prompt is `? ` with
no trailing newline.

## Talking to it without a terminal

Pipe a batch of lines. Each line is one prompt line, in order; the responses are:

```bash
printf '%s\n' \
  'managed-by(rtr-1, ?p)' \
  'needs-attention(?d, ?high)' \
  '/exit' |
  NO_COLOR=1 ./micro-expert.sh --offline \
    --domain .agents/skills/micro-expert/examples/devices --log-level error
```

```text
  managed-by(rtr-1, alice)
  needs-attention(rtr-1, high-cpu)
  needs-attention(srv-1, high-cpu)
```

`scripts/ask.sh` is that pipeline with the hint line and the `? ` markers stripped, and the
flags defaulted:

```bash
./.agents/skills/micro-expert/scripts/ask.sh \
  --domain .agents/skills/micro-expert/examples/devices <<'EOF'
needs-attention(?d, ?high)
/exit
EOF
```

`MICRO_EXPERT_ROOT` points it at a repository that is not four levels above the script;
`MICRO_EXPERT_ONLINE=1` drops `--offline`.

### Batch hazards

- **A question with no answer starts an interview.** The session prints the missing-fact report
  and then asks for a value (`?p = `). The *next line of your batch is consumed as that answer*,
  not as a command — `/exit` included, which is refused as a value. Always answer the prompts,
  or send an empty line to stop the asking with the report standing, before the next command.
- `/save-*` is the only way the knowledge base reaches disk (`/mermaid FILE` writes a diagram,
  nothing else). Facts and rules typed at the prompt live in memory for that run.
- Answer order is search order, not alphabetical. An answer proved more than one way is printed
  once, after one block per derivation when `--verbose` is on.
- The exit status is `0` even after an uncaught runtime error in this interpreter. Read the
  output; do not rely on `$?`.

## Facts

One triple per line, two fields, both non-empty. Every predicate is binary: a property with one
place gives the second field a literal — `has-speed(omelette, quick)`, typed
`has-speed(text, quick|slow)` — rather than dropping it.

```prolog
is-parent-of(walter, bill)
has-gender(bill, male)
has-birthdate(bill, 1972-01-30)
has-home-town(guid, "Dallas, TX")
```

Terms:

| Written | Read as |
| --- | --- |
| `?x` | a variable (never in a stored fact) |
| `24`, `-3`, `24.5`, `.5`, `1e3` | a number, written bare |
| `"24"`, `"Dallas, TX"` | text; quotes are syntax and make digits text |
| anything else | text as it stands |

Bare text may not contain a top-level comma, an unbalanced parenthesis, `//`, or (in a rule)
`=>` — quote a value that does. There is no escape for a double quote inside a quoted value, and
an unclosed quote refuses the entry.

**The pipe form** is the same triple spelled the other way: `bill | is-parent-of | susan`, or
with annotations after its last field: `anna | wakes-up | early @ 2019-04-05 ~ 60%`.

**Names** are lower case, sections joined by `-`, each section letters and digits, the first
starting with a letter: `is-parent-of`, `has-1-child`, `has-temperature-2m`. The name *is* the
sentence, so `--nlp` renders `has-uncle(oliver, zed)` as `oliver has uncle zed`. `Parent-Of`,
`parent_of`, `parent--of` and `2nd-child` are refused where they are read.

### When, how sure, and who said so

After the closing `)`, a fact may carry up to three annotations, in any order:

```prolog
won-prize(bill, sprint) @ 2002-04-05
works-at(tim, school) @ [2019-04-01 09:00:00, 2019-04-01 17:00:00] ~ 80%
has-temperature-2m(berlin, 18.4) @ [2026-11-21 09:00:00, 2026-11-21 10:00:00] # open-meteo/forecast 2026-11-21
```

- `@` — the instant or `[start, end]` span the fact holds over. No `@` means not time-bound.
- `~ N%` — confidence from 0 to 100. No `~` means 100%.
- `# service/endpoint day` — the reading's source. A service's answers carry this; a fact you
  type usually does not.

A fact's identity is its **whole line**, annotations included, so two readings of one claim at
different hours or certainties are two facts. A rule's conclusion is not annotated: it takes the
window its body's readings share and the weakest confidence among them.

### What happens when you add one

| Output | Meaning |
| --- | --- |
| `added has-gender(zed, male)` | stored |
| `already known: has-birthdate(tim, 2002-04-05)` | identical fact already held; nothing changed |
| `replaced has-birthdate(tim, 2002-04-05) with has-birthdate(tim, 2003-04-05)` | a `unique(...)` field's old value was corrected in place |
| `refused: has-age(tim, "24"): the object should be a number` | held against the schema and rejected |

## Schema

`schema.kb` types each predicate's two fields. It is not knowledge and the solver never reads
it: the prompt and the facts loader do, so a fact no rule could use is refused where it is
written, and a question is held to the same types before it is searched.

```prolog
is-parent-of(text, text)
has-gender(text, unique(male|female))
has-birthdate(text, unique(date))
has-age(text, number)
```

| Type | Accepts |
| --- | --- |
| `number` | any number, whole or fractional |
| `text` | any text, including words and names |
| `boolean` | `true` or `false` |
| `date` | `yyyy-MM-dd` |
| `time` | `HH:mm:ss` |
| `datetime` | `yyyy-MM-dd HH:mm:ss` |
| `a\|b\|c` | exactly one of those words |
| `unique(t)` | a `t`, at most one per subject |

- **Type every predicate**, stored and derived. A predicate the schema omits is accepted as
  written, which hides typos instead of catching them. Only stored facts and questions are
  checked, never a rule's conclusion.
- `unique(t)` is about the pair, not the value: a second value replaces the first, in the place
  the first stood. `unique(text)` in the *subject* position means one subject per object.
- `unique(...)` on a predicate a rule concludes is refused at startup, and by `/load-schema`,
  `/load-rules` and a typed rule — a derived fact is never added, so there is nothing to refuse.
- A schema line repeated for one predicate keeps the last.
- `boolean` and `a|b|c` fields give the prompt a numbered choice when it asks for a value, and
  take either the number or the word.

**Types do not check rule conclusions.** Only stored facts and questions are read against the
file: a rule may conclude `has-speed(toast, moderate)` while the field is `quick|slow`, and the
answer comes back. Type derived predicates so questions about them are checked, but do not rely
on the schema to catch a wrong literal in a rule head.

## Rules

One rule per line, one `=>`, head first:

```prolog
is-uncle-of(?x, ?y) => and(is-parent-of(?p, ?y), is-sibling-of(?x, ?p), has-gender(?x, male))
```

- The head is exactly one triple. It carries no annotation, and neither does any condition.
- The body is one condition or a comma-delimited list — an implied `and`. `and(...)` says it out
  loud and nests; `or(...)` holds alternatives; `not(...)` takes exactly one condition.
- Variables are shared across head and body. A body-only variable is existential.
- A predicate may be **both stored and derived**: `managed-by` is stored for a switch and
  concluded for the devices upstream of it. One schema line types both, and `unique(...)` is not
  allowed on a predicate a rule concludes.
- **Negation cannot go looking.** `not(...)` passes only if the search finds no proof with the
  bindings already made, so the conditions that bind its variables must come first.
- Entries may run over several physical lines inside open parentheses or directly after `=>`.
- A rule typed at the prompt is live for the rest of the run: `added rule <text>`. `/rules` prints
  the same form, so a rule line can move between prompt and file unchanged.

### Recursive rules

A recursive rule can be silently incomplete. When the recursive goal comes first, the search
will not re-enter it for some question shapes, so the branch dies with no warning and the answer
is a subset of the closure. With `linked(a, b)`, `linked(b, c)` and `linked(c, d)`:

```prolog
reachable(?x, ?y) => linked(?x, ?y)
reachable(?x, ?z) => and(reachable(?x, ?y), linked(?y, ?z))
```

`reachable(a, ?z)` answers only `reachable(a, b)`, and `reachable(?x, ?y)` answers only the three
direct links. Put the recursive goal last and let a different predicate bind its subject first:

```prolog
reachable(?x, ?y) => linked(?x, ?y)
reachable(?x, ?z) => and(linked(?x, ?y), reachable(?y, ?z))
```

That version answers all six pairs, `reachable(a, d)` included, for every placement of the
variables. `/forward` derives the full closure either way, so a disagreement between `/forward`
and a question is the signal that a recursive branch was pruned.

### Constraints

Seven names are checked against bindings instead of proved, and are reserved in a rule body:
`not-equal`, `equal`, `years-since`, `less-than`, `less-than-or-equal`, `greater-than`,
`greater-than-or-equal`. Each takes two fields. Only `equal` and `years-since` bind; the rest
check what the conditions before them settled.

- Comparisons are arithmetic, not textual: both sides must already be numbers, and `"9"` or an
  unbound variable ends the branch rather than passing for zero.
- `equal` is how a body says "the same one" about a value it just reached.
- A constraint adds no proof step and asks for no fact in a missing-fact report.
- At the prompt, a **ground** constraint is checked (`less-than(5, 3)` → `false`); one holding a
  variable is refused.

[`reference/constraints.md`](reference/constraints.md) has each one's semantics and the ordering
traps.

## Asking questions

Put the variable where the unknown is. Every predicate reads as
`?x is the <predicate> of ?y`, so the subject goes first:

```text
is-uncle-of(bill, ?p)      → who is Bill an uncle of?
is-grandpa-of(?who, tim)   → who is Tim's grandpa?
is-grandma-of(?x, ?y)      → every grandmother/grandchild pair
```

Both fields may be variables. A question may also name a moment: `has-temperature-2m(berlin, ?t)
@ ?when` binds each reading's span to `?when`, `@ 2026-11-22 20:30` keeps only a reading whose
span holds that instant, and `@ add-hours(has-time(?place, ?now), 3)` works the moment out.
A question takes only `@`; `~` and `#` are refused on it.

Depth matters: each rule level costs one, so a two-rule chain such as
`is-uncle-of → is-sibling-of → facts` needs `--depth` of at least 2, and the default 8 is ample.

### Reading answers

The default answer is the fact that proves the question, indented two spaces:

```text
  is-uncle-of(bill, anna)
  is-uncle-of(bill, mark)
```

With `--nlp` the same answers are sentences: `bill is uncle of anna`.

With `--verbose` each answer is preceded by its proof tree:

```text
  is-grandma-of(doris, tim)  => rule is-grandma-of(?x, ?y) => is-parent-of(?p, ?y), is-parent-of(?x, ?p), has-gender(?x, female)
    is-parent-of(bill, tim)  => fact
    is-parent-of(doris, bill)  => fact
    has-gender(doris, female)  => fact
  is-grandma-of(doris, tim)
```

- The top line is the goal plus its reason; each level of indentation is one rule body, in the
  order the body wrote its conditions.
- A leaf ends in `=> fact`: a stored triple, nothing taken on trust.
- An answer can have several derivations: `--verbose` prints one block per derivation and the
  answer once at the end.
- The arrow in a tree is the same `=>` a rule file uses.

### When there is no answer

An empty answer set is a report, not silence:

```text
  no solution found at depth 8
  A solution would need one of these:
    a fact like is-uncle-of(?p, susan)
    through rule is-uncle-of(?x, ?y) => is-parent-of(?p, ?y), is-sibling-of(?x, ?p), has-gender(?x, male)
      is-parent-of(?p', susan)
      is-sibling-of(?p, ?p')
      has-gender(?p, male)  (checked once the facts above exist)
    (a name ending in ' is the rule's own variable, not one you asked about)
```

How to act on it:

- `a fact like <goal>` is the goal's own shape. `through rule ...` lists what a rule would still
  need underneath.
- **Write down the untagged lines**; they are the facts to add. A line tagged
  `(checked once the facts above exist)` is not a gap — a fact above it would bind it.
- A name ending in `'` is the rule's own variable, primed apart from yours: `?p'` is not `?p`.
- `no solution found at depth N` with facts you believe exist usually means the depth bound, a
  variable in the wrong field, or a term stored differently than you asked (text vs number), not a
  missing fact.
- `--depth 1` bounds the report to one rule level, which makes the first missing fact obvious.

If you are driving interactively, the session goes on to **ask for the missing values** and add
the fact it completes:

```text
  is-parent-of(?p', susan)
  ?p' = george
  added is-parent-of(george, susan)
```

Only the fact's own variables are asked for, then the question's variable if nothing else is
left. A value given once is carried to the rest of that rule's facts. Typing a whole fact at a
value prompt asserts it instead of deriving it. An empty value stops the asking. At a value
prompt, `/undo` and `/retract <FACT>` also work.

## Slash commands

One line starting with `/` is aimed at the session, not the knowledge base.

| Command | Effect |
| --- | --- |
| `/help [NAME]` | list commands, or one command's line (the `/` is optional in the name) |
| `/exit` | leave (also `q`, `quit`) |
| `/facts` | every fact held, with a count (`54 facts`) |
| `/rules` | every rule held, with a count |
| `/depth` | `searching to depth 8` |
| `/verbose [ON\|OFF]` | proof trees on, off, or toggled |
| `/nlp [ON\|OFF]` | sentence answers on, off, or toggled |
| `/retract <FACT>` | remove a stored fact by name, wherever it stands |
| `/undo` | take back the last change (add, replacement, retraction, or a service's whole answer) |
| `/conflicts` | claims held twice, and questions answered two ways |
| `/why <QUESTION>` | name the weakest reading behind an answer |
| `/forward [PREDICATE]` | print everything that follows, or one predicate's closure |
| `/mermaid [FILE]` | print the facts as a Mermaid flowchart, or write `FILE.mmd` and `FILE.svg` |
| `/save-facts`, `/save-rules`, `/save-schema [FILE]` | write a component back to disk |
| `/load-facts`, `/load-rules`, `/load-schema [FILE]` | replace a component from a file |

- A file name is taken from the line; quote a path with spaces (`'my notes.kb'`). A bare name gets
  `.kb` and is written relative to the run's working directory (the wrapper makes that the
  repository root), so give a path to choose.
- Saves write a temp file and swap it in, so a failed save cannot truncate the file it replaces.
- **A save rewrites the whole component in canonical form.** Comments and blank lines are
  dropped, and `and(...)` bodies become comma lists. Save to a scratch path if the file carries
  comments you want to keep.
- `/load-facts` replaces the facts and clears `/undo`'s history.
- `/retract` takes a fact, not a pattern; a variable is refused with
  `/retract takes a fact, not a pattern:`.
- `/why` on an uncertain answer prints the answers and then `weakest: <reading>`.
- `/forward` is the other direction: it derives the closure of the rules over the facts and
  prints it. It skips any rule whose body holds `not(...)`, and says which predicates backward
  chaining still answers — so `nothing follows for X` there does not mean nothing answers.

## Setting up a domain

A domain is a folder with these three files. Each is required, but `--facts`, `--rules` and
`--schema` can each replace its file, and with all three named the folder may be empty. A
component neither in the folder nor named by its flag ends the run with
`error: <file>: could not read ...` and exit status 1. `--domain DIR` loads the folder, and an
absolute path may point outside the repository; with no option the folder is `data/`.

```text
my-domain/
  schema.kb   predicate(field type, field type)
  facts.kb    predicate(subject, object)
  rules.kb    head => body
```

The schema is loaded before the facts because it enforces `unique(...)` while the facts load.

Order of work that avoids most rework:

1. **List the predicates as sentences first.** The predicate name is the sentence, so decide
   `managed-by(?d, ?p)` and `needs-attention(?d, high-cpu)` before writing anything. Lower case,
   dashes, first section starts with a letter.
2. **Write `schema.kb` for every predicate**, stored *and* derived. Use `a|b|c` for closed
   vocabulary and `unique(...)` for one-per-subject fields. Types are the engine's only guard
   against a typo becoming a silent name no rule can reach.
3. **Write `facts.kb`** — ground triples only. A variable in a stored fact is meaningless.
4. **Write `rules.kb`** — one head, a body that binds every variable the head needs, and
   constraints last (except `equal`, which binds where it stands).
5. **Load and verify:**

```bash
./micro-expert.sh --offline --domain my-domain --log-level error <<'EOF'
/facts
/rules
/depth
<one query you know the answer to>
/forward
<one query you know is empty>

/exit
EOF
```

Replace both placeholders. `/forward` goes before the empty query because an empty answer set
starts the value interview (see Batch hazards); the blank line answers it, and `/exit` follows.

6. **Iterate at the prompt, then persist:** type the rule, query it, and `/save-rules` writes it
   back to the file it came from; `/save-rules /tmp/draft.kb` writes elsewhere. A save rewrites
   the file without its comments (see Slash commands).

The example in [`examples/devices/`](examples/devices/) is this whole workflow in three short
files: a stored link graph, a rule that walks it backwards (`managed-by(rtr-1, ?p)` → `alice`), a rule
with a numeric comparison, and a rule whose `equal(...)` binds a second lookup. Copy it as a
starting shape.

### Verification checklist

After any edit to a domain, check all five, because each failure mode is quiet:

1. `/facts` and `/rules` counts are what you expect — a refused entry is reported where it is
   read, with `line N:`.
2. A query you know must succeed returns the expected fact(s).
3. A query you know must fail returns `no solution found` — not a wrong answer, and not a
   refusal.
4. `--verbose` on one answer reaches `=> fact` at every leaf, so the chain is grounded.
5. `/forward PREDICATE` agrees with the backward answer, unless the rule holds `not(...)` or
   recurses; a recursive rule written the wrong way round silently answers a subset (see Rules).

Exit codes will not tell you any of this.

## Gotchas

- **A schema line typed at the prompt is not a schema change.** It is read as a fact — refused
  when the predicate is already typed, stored when it is not. Change types in the file and
  `/load-schema`.
- **`--offline` keeps questions local.** Without it, a question needing a service fact (the
  session's location, a place's coordinates, a forecast) may call out and fail with a warning,
  then fall back to asking you for the fact.
- **The prompt is `? `**, and `?` also begins variables — do not strip `?` from a query when
  copying it out of a transcript.

## Where things live

| Path | What it is |
| --- | --- |
| `src/main.ms` | logging, options, the terminal session |
| `src/session.ms` | line classification, questions, values, slash commands |
| `src/triples.ms` | terms, unification, search, proof trees, constraints |
| `src/knowledge.ms` | reader and writer for `facts.kb`, `rules.kb`, `schema.kb` |
| `src/rete.ms` | forward chain behind `/forward` |
| `src/mermaid.ms` | facts as a Mermaid flowchart |
| `src/notebook.ms` | the same session served to `.kbnb` notebook cells |
| `data/` | the shipped family domain |
| `docs/wiki/` | the tutorial wiki; `docs/wiki/kb-grammar.md` is normative for the format |
