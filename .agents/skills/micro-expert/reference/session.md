# Running the session: output and refusals

The options table and the batch pattern are in [`../SKILL.md`](../SKILL.md); `--help` prints the
same declarations the parser uses. This page is what the session prints and the words it refuses
with.

## Prompt mechanics

- The prompt is `? `, printed with no trailing newline, so piped output often starts a line with
  it: `?p =   added is-parent-of(george, susan)`.
- A question with no answer prints the missing-fact report and then **asks for a value**. The next
  line of input is that answer, and `/exit` typed there is refused as a value. Send an empty line
  to stop the asking.
- A `boolean` or `a|b|c` field lists its options numbered (`1) true`, `2) false`) and takes the
  number or the word; a word outside the list is refused and asked for again.
- At a value prompt, `/undo` and `/retract <FACT>` also work, and a whole fact typed there asserts
  it instead of deriving it.
- `q` and `quit` leave, as `/exit` does.

## What the output lines mean

The feedback for adding a fact (`added`, `already known`, `replaced`) is in `../SKILL.md`; the rest
is here.

| Line | Meaning |
| --- | --- |
| `  <fact>` | an answer |
| `  <sentence>` | an answer with `--nlp` (`bill is uncle of anna`) |
| `  <fact>  => rule <rule>` | proof-tree node concluded by a rule; its conditions indent one level |
| `    <fact>  => fact` | proof-tree leaf, stored |
| `  no solution found at depth N` | empty answer set |
| `  A solution would need one of these:` | start of the missing-fact report, read in `../SKILL.md` |
| `  nothing answers <question>` | `/why` on a question nothing proves |
| `  weakest: <reading>` | `/why` names the reading behind an answer's confidence |
| `  <N> facts` / `  <N> rules` / `  <N> facts for <predicate>` | counts; they inflect (`1 fact for ...`) |
| `  answered at X%, below the Y% floor` | `--min-confidence` note |
| `  refused: <line>: <reason>` | schema or constraint refusal |
| `  took back ...` / `  retracted ...` / `  wrote N ... to <file>` / `  loaded ... from <file>` | command feedback |
| `  error: <file> line N: <reason>: <entry>` | a domain file refused at startup; the run ends |

Exit status is not a signal: this interpreter exits `0` even after an uncaught runtime error. The
absence of a refusal and the presence of the expected answer lines are the real check.

## Refusals worth recognising

| Input | Message |
| --- | --- |
| `Parent-Of(a, b)` | `a predicate is lower-case letters and digits, joined by '-': Parent-Of(a, b)` |
| `is-parent-of(walter)` | `malformed spo: expected 'predicate(subject, object)' or 'subject \| predicate \| object': is-parent-of(walter)` |
| `not-equal(?n, 18)` | `refused: not-equal(?n, 18): the predicate is a constraint, checked in a rule body rather than stored or asked` |
| a question with `~` | `refused: <line>: a question takes only an '@', and a constraint takes none` |
| a rule with an annotation | `an annotation belongs to a fact, not to a rule's head or condition: <rule>` |
| `/retract` with a variable | `/retract takes a fact, not a pattern: <line>` |
| `/retract` a fact not held | `no such fact: <line>` |
| a word the enum does not have, at a value prompt | `nope is not one of: true, false` (the list is shown again) |
| `/verbose maybe` | `/verbose takes on or off, or nothing to switch it; not maybe` |

## Logging

- `--log-level error` removes the `[INF]` startup and shutdown lines; `--log-level debug` logs
  every fact and rule as it loads, which is the fastest way to see what the engine was given.
- `NO_COLOR=1` turns off every escape code, prompt included.
- A refused domain file is an `error:` line and exit status `1` at startup, not a warning.

## Sessions elsewhere

`src/notebook.ms` serves the same session to `.kbnb` notebook cells (VS Code extension in
`vscode-knowledge/`). Cells share one session, so a fact in one cell is a fact in the next, and
`/exit` is refused there. `examples/explore.kbnb` is a worked tour.
