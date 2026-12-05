#!/usr/bin/env bash
# Runs the dbn suite and the diagrams beside it: the cases in test/dbn.ms - the paper's twelve
# drawn boxes among them, held to the chain data/dbn/whole carries over all 282 of its sentences
# rather than to the ledger the drawing wrote - then the checks that
# data/dbn/paper/belief.svg and the boxes it drew in drawn.kb are still what tools/dbnref --svg
# draws from the paper, that the legend case in data/dbn/legend is still what it draws from the
# smaller document, and that the word-name plate in data/dbn/words - the same chain with words
# for its states - is still what --names draws, that each of the six drawings' pin still records
# the run that wrote it and no hand edit since, and that each of the three chains' Mermaid is
# still what --mermaid writes, cells and boxes and legend read whole rather than grepped.
# Run this from anywhere; it works out the repo root itself.

set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PAPER="$ROOT/../doc-dbn/samples/bayesian_networking/2110.04480v1.html"
LEGEND="$ROOT/../doc-dbn/samples/bayesian_networking/dynamic_bayesian_network.md"

# The word-name case's states, in one place: the plate's --names and the Mermaid cells, boxes and
# legend are all read from these, so a rename cannot reach one check and miss another.
NAMES="history,model,inference,application"

fail() {
    echo "[check-dbn] $*" >&2
    exit 1
}

# The Windows interpreter has an extension and the Linux one does not, so pick the one that is
# there rather than the one this machine's documents were written on.
if [ -x "$ROOT/3rd-party/miniscript-win/miniscript.exe" ]; then
    INTERPRETER="$ROOT/3rd-party/miniscript-win/miniscript.exe"
elif [ -x "$ROOT/3rd-party/miniscript-linux/miniscript" ]; then
    INTERPRETER="$ROOT/3rd-party/miniscript-linux/miniscript"
else
    fail "No MiniScript interpreter in 3rd-party/ - run bootstrap first."
fi

[ -f "$PAPER" ] || fail "The paper is not checked out at \"$PAPER\" - see tools/dbnref/README.md."
[ -f "$LEGEND" ] || fail "The legend case's document is not checked out at \"$LEGEND\"."

# A case file that hits a runtime error stops the interpreter where it stands and MiniScript still
# exits 0 - the summary never prints and the run looks green - so the cases are judged by their
# summary line rather than by the interpreter's status: no summary means they did not finish.
cases="$(cd "$ROOT" && "$INTERPRETER" test/run.ms --file dbn.ms 2>&1)" \
    || fail "The dbn cases failed."
echo "$cases"
grep -qE '[0-9]+ passed, [0-9]+ failed' <<<"$cases" \
    || fail "The dbn cases stopped before their summary - a case file hit a runtime error."

(cd "$ROOT/tools/dbnref" && dotnet run -c Release -- "$PAPER" 5 --states 4 \
    --out ../../data/dbn/paper --svg --check) \
    || fail "belief.svg is not what --svg draws."

# The legend case: its summary draws six of that document's nine sentences and leaves out the
# three state 3 settles on, so a legend read off the chain would name a state no box of the
# drawing settles on - a fourth line under six boxes.
(cd "$ROOT/tools/dbnref" && dotnet run -c Release -- "$LEGEND" 9 --states 4 \
    --out ../../data/dbn/legend --svg --check) \
    || fail "data/dbn/legend/belief.svg is not what --svg draws."

# The word-name plate: the legend's chain drawn with words for its states. A circle is sized by
# the name in it and the numbers are drawn clear of every arc and circle, and --svg refuses to
# write a plate that crowds one, so this is the case that would fail first.
(cd "$ROOT/tools/dbnref" && dotnet run -c Release -- "$LEGEND" 9 --states 4 \
    --names "$NAMES" --out ../../data/dbn/words --svg --check) \
    || fail "data/dbn/words/belief.svg is not what --svg draws."

# Each chain as Mermaid, written out and compared whole: a cell's probability, an arrow's
# direction or a box's words moving is a change nobody sees in a drawing nobody diffs, and a state
# named one way in the plate and another here is the mistake the pins exist for. The paper's is
# twelve bullet nodes, the legend case's six boxes over a three-line legend, the word-name case's
# nine slices with four words on them.
(cd "$ROOT/tools/dbnref" && dotnet run -c Release -- "$PAPER" 5 --states 4 \
    --out ../../data/dbn/paper --mermaid --check) \
    || fail "data/dbn/paper/chain.mmd is not what --mermaid draws."

(cd "$ROOT/tools/dbnref" && dotnet run -c Release -- "$LEGEND" 9 --states 4 \
    --out ../../data/dbn/legend --mermaid --check) \
    || fail "data/dbn/legend/chain.mmd is not what --mermaid draws."

(cd "$ROOT/tools/dbnref" && dotnet run -c Release -- "$LEGEND" 9 --states 4 \
    --names "$NAMES" --out ../../data/dbn/words --mermaid --check) \
    || fail "data/dbn/words/chain.mmd is not what --mermaid draws."
