# dbnref — doc-dbn's network, written out as a knowledge base

`data/dbn/` is one of doc-dbn's own networks as facts, and `data/dbn/reference.kb` is what
doc-dbn's own engine answers for the same rows. Neither is hand-written: this folder is the
program that writes them, and it walks the network rather than printing one model's numbers.

## What it needs

* the .NET 10 SDK
* a checkout of `doc-dbn` beside this repository — `../doc-dbn`, whose
  `src/DocDbn.Core/DocDbn.Core.csproj` is what is referenced. A checkout somewhere else:
  `dotnet run -c Release -p:DocDbnCore=<path to DocDbn.Core.csproj> -- <document> 8`

## Running it

    cd tools/dbnref
    DOC=../../../doc-dbn/samples/bayesian_networking/bayesian_network.md
    dotnet run -c Release -- $DOC 8
    dotnet run -c Release -- $DOC 5 --states 4 --out ../../data/dbn/alt

The first writes `data/dbn/facts.kb` and `data/dbn/reference.kb` in place; the second writes the
four-state model the checks run beside it. The arguments are the document, how many of its
sentences to filter (8), `--states k` (6) and `--out dir` (`../../data/dbn`). The model is always
trained on the whole document — 179 sentences for the sample here — and filtered over the first
`take`, which is what makes slice 0's evidence a real sentence's rather than a corpus's.

The run is deterministic — a fixed seed, no clock, no network — so a regenerated file that diffs
clean against the one before it is the check that it still is.

## Reading a paper

    PAPER=../../../doc-dbn/samples/bayesian_networking/2110.04480v1.html
    dotnet run -c Release -- $PAPER 5 --states 4 --report
    dotnet run -c Release -- $PAPER 5 --states 4 --report --tree

`--report` writes nothing, and by default it prints three lines a sentence: the state the filter
settles on with its posterior to four places, the sentence's words (read back out of the
`has-sentence` fact the writer would write, so a bullet is named the way the facts name it), and
its `has-posterior`. `--tree` adds the tree under that posterior — the filter's own step, one
slice deep. The step is the posterior, its row's alpha (the state, the evidence it read, and each
cell a predecessor came through) and the slice before as facts, whose own step is the block
above, so a reader follows the whole derivation down the blocks without running `test/dbn.ms`. The
alphas beside the posterior agree with `has-reference-log-alpha` to the last digit, and the
posteriors with `has-reference-posterior` to four places. 2110.04480v1 is 282 sentences to
doc-dbn's reader, and the twelve bullets its REPL prints fall on slices 3, 4, 20, 21, 45, 70, 156,
173, 222, 268, 269 and 275.

`--bullets` prints that block for exactly those twelve bullets, in that order: the slices
recorded above from the REPL's run, now facts in `data/dbn/paper/bullets.kb` rather than a choice
this tool makes — one fact a bullet, and one saying which document they summarize. Each block is
the bullet's sentence verbatim, then the state the filter settles on and the tree under it; the
chain is filtered over every sentence rather than the first five, because a bullet can fall
anywhere in the document, and it writes nothing. A folder without a `bullets.kb` has no summary,
and the mode refuses another document rather than printing this paper's bullets over it:

    dotnet run -c Release -- $PAPER 5 --states 4 --out ../../data/dbn/paper --bullets

The document is read by the reader doc-dbn selects, so a `.html` is extracted by its own
`HtmlTextExtractor` and a `.md` is plain text. `data/dbn/paper/` is that paper's chain — four
states over its first five sentences, written by

    dotnet run -c Release -- $PAPER 5 --states 4 --out ../../data/dbn/paper --words

— and it earns its place by one check: the fifth sentence is the paper's BAS bullet, and
`test/dbn.ms` holds the proof tree under its posterior to what a bullet leaves out. The paper's
own file is not checked in, because the facts are the network and the network is what a check
reads.

`--all` reads every sentence the reader found rather than the first N, so the walk a drawing of
the whole document makes can be written out without a count that has to match the checkout.
`data/dbn/whole/` is that chain for the same paper - all 282 sentences, four states, written
by

    dotnet run -c Release -- $PAPER --all --states 4 --out ../../data/dbn/whole

- and it is what the paper's twelve drawn boxes are held to: a filter reaches sentence 275
only by carrying the 271 before it, so the folder is the walk that reaches them. `test/dbn.ms`
walks it through the same two functions as every other chain - `parity` steps it against
doc-dbn's own alphas and posteriors a slice at a time, and `drawing` reads the twelve boxes
out of `data/dbn/paper` and asks each for the state and the number it prints at its sentence.
Held whole, the same walk takes minutes in the search; given its own rows and the slice before
- all the rules read - it takes seconds, and reaches doc-dbn's answers at every slice.

`--words` writes one `has-sentence(t, "...")` fact a slice: no rule reads it, and it is there so
the report and the check read the sentence back out of the facts rather than out of the document.
The check says slice 4 is the bullet from that fact, so a document whose sentences move fails it,
which is the difference between a check and a claim.

## Drawing the network

    dotnet run -c Release -- $PAPER 5 --states 4 --mermaid
    dotnet run -c Release -- $PAPER 5 --states 4 --out ../../data/dbn/paper --svg
    dotnet run -c Release -- $PAPER 5 --states 4 --out ../../data/dbn/paper --svg --check

`--mermaid` prints the belief network as Mermaid: a `flowchart LR` that is one node a slice,
labelled with the sentence's opening words and the state the filter settles on with its
posterior, with an arrow from each slice to the one after it; a state the chain settles on gets
a node of its own under `subgraph believes`, with the words it believes most (`TopWords`).
`--svg` writes the same network to `belief.svg` in the output folder, one box a slice and an
arrow between, drawn by this tool rather than by a renderer: a box says what its slice is about
and the state it settled on with its posterior, and the words each state believes are a line
below the chain, once a state rather than in every box that settled there - and read off the
boxes the drawing draws rather than off the whole chain, so a state the bullets never settle on
has no line. `data/dbn/legend` is that case: its `bullets.kb` names six of
`dynamic_bayesian_network.md`'s nine sentences and leaves out the three state 3 settles on, so
the drawing there is six boxes over a three-line legend, and a legend read off the chain would
put a fourth line under them. Its `facts.kb` is that same chain - nine sentences over four
states, written by the run without `--svg` - which is what the boxes below are held against. A
folder that
records a summary - a `bullets.kb`, which `--bullets` reads - draws one box - a node in
Mermaid - a bullet instead, over the whole document, so the paper's drawing is its twelve
bullets rather than its first five sentences: a box is the bullet's number and the sentence's
opening words with its state and posterior, from sentence 3 to 275. `data/dbn/alt` records no
summary and still draws its five slices. Beside `belief.svg` the same run writes `drawn.kb`, the
boxes as facts - each one's number in the drawing, its sentence, the state it settles on and the
posterior it prints - because a picture is not something a check can read: `test/dbn.ms` derives
the legend case's posteriors from its `facts.kb` with `data/dbn/rules.kb` and holds each of its
six boxes to them, so a box that settles on the wrong state or prints the wrong number fails
there rather than passing as art. (The paper's twelve boxes fall on sentences 3 to 275, so
they are held to `data/dbn/whole`, the walk that reaches them; the legend's six are held to
the nine-sentence chain beside them.) `--check` draws
both files again and exits non-zero unless each is what it draws, line for line whatever line
endings the checkout gave it, naming the stale
one, so a diagram or a ledger that stops matching the data fails a run.

Beside each drawing is its pin - `belief.svg.pin` beside the plate, `chain.mmd.pin` beside the
graph - and it is the run that wrote the file, as facts: the document and that document's own
digest, the sentences read and the boxes drawn, the states and the names they were drawn under,
and the digest of the file itself. Redrawing holds a drawing to this code and cannot say whether
the file on disk was ever what a run wrote. The pin is the run's own account of it, so a drawing
that moved while its pin did not is an edit and not a regeneration, a pin that moved over an
unchanged recipe is the same run over a different document, and a pin that is stale while the
drawing still matches its digest is this code having moved on. `--check` compares the pin as it
compares the drawing and reads its digest back off the file beside it, so a folder whose pin is
missing or hand-edited fails with its drawing. Beside the chain is the
2-TBN itself: the states in a row - a node a state, as wide as the name it carries - with every
transition cell a curve from the state it comes from to the state it goes to, labelled with the
probability the cell carries, and a state's own cell the petal at its side. A cell into a later
state arches over the row and one into an earlier state arches under it, so the two directions of
a pair are an arc each side; the arcs nest rather than cross, and each number sits between its arc
and the row, the one place the wider arcs from the same state do not reach. The labels are the
CPT's own cells - `exp` of `has-log-transition-to-*`, to three places - rather than a second
answer, so a reader can multiply the chain's arrows by them. `--mermaid` draws the same graph
under `subgraph cells`, an edge a cell. The canvas is 1140 wide for the two: 640 for the chain,
480 for the plate - or wider when the states' names need it, the row's step being twice the
widest name's circle plus the 70 pixels a loop's number takes beside it. A box is a node because
a chain is a sequence of them, and the states are what a box's label says it settled on; the
plate is where the states are nodes in their own right.

`--names a,b,c` calls the states those rather than the indexes doc-dbn gives them, everywhere the
drawing names one: the plate's circles, the state a box settles on, the legend below the chain
and the nodes of the Mermaid cells, so a word-named drawing does not call a state two things.
The model keeps its own names, so `has-log-transition-to-3` is still that, and the facts and the
filter are untouched. `--mermaid --out dir` writes that graph to `chain.mmd` beside the plate, and
`--check` compares it as it compares the drawing, so every folder that draws a chain has one -
`data/dbn/paper`, `data/dbn/legend` and `data/dbn/words` - and a cell's probability, an arrow's
direction or a box's words moving is a diff of the drawing rather than a reading of a transcript.
`data/dbn/words` is the case it exists for - the legend's chain with four
words for its states, "history" to "application", drawn at 1375 by 798 - because a circle sized
by its name cannot be seen on a plate of indexes. `--svg` measures the plate it is about to
write: every number's box against every arc and every circle, and every state's name against
the circle it was sized for, and it refuses to write a plate that puts a number within two
pixels of a line or a circle, or a name outside its circle. `--check` therefore fails on a
crowded plate rather than holding one steady, and `test/dbn.ms` reads the same drawing to hold
the names inside their circles and every number outside every circle and clear of every curve -
the last one because a file only the code that would rewrite it has measured is a file nobody
has read.

## Running the check with the suite

`check-dbn.sh` at the repository root runs the dbn cases and then this check, so a stale
`belief.svg` fails with the suite rather than being noticed later - on the paper and on the
legend case in `data/dbn/legend`, which is what fails if the legend goes back to the chain:

    ./check-dbn.sh

It runs `test/run.ms --file dbn.ms` with the interpreter in `3rd-party/` and then the checks
above from this folder, three `--svg --check` runs and three `--mermaid --check`: the paper's
drawing and its twelve-bullet Mermaid, the legend case's six boxes and its Mermaid, and the
word-name plate and its own, all read from `doc-dbn`'s own samples. It exits non-zero when any
of the six fails, and needs the same `doc-dbn` checkout as the commands here. It judges the cases
by their summary line rather than by the interpreter's status, since a case file that stops on a
runtime error leaves MiniScript exiting 0 with nothing printed. The suite reads
those three `chain.mmd` files too - a cell against the CPT the facts carry, a box against
`drawn.kb`, and on the slices a chain derives, against the posterior the rules answer - so a
pinned graph is also a checked one. The root `.gitattributes`
stores every `*.sh` with LF, so a checkout on Windows still hands a Linux shell a shebang it can
read.

## What it writes, and what it does not

Two files. `facts.kb` is the network: a row a slice with its evidence, the transition CPT as cells
named after their destination state, and slice 0's alphas as facts. `reference.kb` is doc-dbn's
answers for the same rows: `HmmMath.Forward`'s log alphas and `ForwardFilterEngine`'s posteriors.

`data/dbn/schema.kb` and `data/dbn/rules.kb` are **not** written. They are checked in, they are
the knowledge, and one copy serves every chain — a row, its evidence, a cell per destination
state under one family line, an alpha and a posterior are the same facts whatever the model's
size. `data/dbn/alt/` is the proof: four states over five sentences, written by the second
command above, read by the same schema and the same two rules, and held against doc-dbn by the
same checks — one more call in `test/dbn.ms` rather than another body.

## What "generic" means here, exactly

The walk is over doc-dbn's own boundary: a `DynamicBayesianNetwork` — a variable template, a prior
CPT, a transition CPT — plus the per-slice emission matrix, which is exactly what
`IInferenceEngine` is handed. Above that line sits what only a model knows (`ContentModel.Train`,
`EmissionLogProbability`), and that is the one thing this program asks a model for.

Below it everything is read from the network: the state count and each state's name come from the
`RandomVariable`, the cells come from the CPT's rows, and a state's cells are named after the
state — `has-log-transition-to-3` for the shipped model, `has-log-transition-to-sports` for one
that names its states that way, both under the same family line.

Two shapes are refused rather than written as facts no rule reads: a network with more than one
variable a slice, and a transition parented on anything but its own previous slice. doc-dbn builds
one shape (`HiddenChainNetwork`, a single hidden variable), and those two refusals are how that
limit is said out loud instead of left as a file nothing reads.

`--selftest` is what runs those two refusals, since no network in this tree can reach them: it
builds a two-variable network and a one-variable network whose transition is parented on another
variable, and exits non-zero if either is accepted or if the chain every model here builds is
refused.

## Asking doc-dbn a counterfactual

    dotnet run -c Release -- $DOC 8 --zero 3
    dotnet run -c Release -- $DOC 5 --states 4 --out ../../data/dbn/alt --zero 3

`--zero t` writes `zero/t.kb` instead of the two files: the same model, with sentence `t`'s
emission row set to 0 for every state, and the forward pass over that matrix. A log likelihood of
0 everywhere is a sentence that says nothing, so it is doc-dbn's answer to "what would the filter
have read without that sentence". `data/dbn/zero/` and `data/dbn/alt/zero/` are those runs, one
file a sentence, and `test/dbn.ms` derives each counterfactual itself and holds it against them.

Only the slices from the zeroed one on are written, because a sentence cannot change what was
already read. Sentence 1 has no file: slice 0's alphas are facts with that sentence's evidence
already inside them, so there is no starting point in the facts without it.

What the check then reports is in [DONE.md](../../DONE.md), under "The filter, on doc-dbn's own
model", "A bridge that walks the network" and "One sentence's worth of evidence".
