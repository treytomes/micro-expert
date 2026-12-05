#!/usr/bin/env bash
# Runs the dbn suite and the diagrams beside it: the cases in test/dbn.ms, then the checks that
# data/dbn/paper/belief.svg and the boxes it drew in drawn.kb are still what tools/dbnref --svg
# draws from the paper, that the legend case in data/dbn/legend is still what it draws from the
# smaller document, and that the word-name plate in data/dbn/words - the same chain with words
# for its states - is still what --names draws, and that the Mermaid of that same chain, which is
# never written to a file, names its cells the same way.
# Run this from anywhere; it works out the repo root itself.

set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PAPER="$ROOT/../doc-dbn/samples/bayesian_networking/2110.04480v1.html"
LEGEND="$ROOT/../doc-dbn/samples/bayesian_networking/dynamic_bayesian_network.md"

# The word-name case's states, in one place: the plate's --names and the Mermaid cells, boxes and
# legend are all read from these, so a rename cannot reach one check and miss another.
NAMES="history,model,inference,application"
IFS=, read -r -a STATE_NAMES <<<"$NAMES"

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

(cd "$ROOT" && "$INTERPRETER" test/run.ms --file dbn.ms) \
    || fail "The dbn cases failed."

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

# The same chain as Mermaid: the cells' nodes are the states the plate draws as circles, and the
# boxes and the legend name the state each slice settles on, so all three have to say what the
# plate says - a plate reading "application" above a box reading "state 3, p=1.0" names one
# state two ways. Read from a run rather than a file, since nothing writes this one out.
mermaid="$(cd "$ROOT/tools/dbnref" && dotnet run -c Release -- "$LEGEND" 9 --states 4 \
    --names "$NAMES" --mermaid)"
for index in "${!STATE_NAMES[@]}"; do
    name="${STATE_NAMES[index]}"
    grep -Fqx "        t$index((\"$name\"))" <<<"$mermaid" \
        || fail "The Mermaid cells draw state $index as something other than \"$name\"."
done

# Every settled state named anywhere else. No index may survive as a label; the boxes may not go
# missing and must say one of the four names; and the legend is a state a line in state order, so
# a name read off the wrong end of the list shows up as state 0 called something it is not.
indexed="$(grep -Eoh 'state [0-9]+, p=|state [0-9]+: ' <<<"$mermaid" | head -1 || true)"
[ -z "$indexed" ] || fail "The Mermaid labels a state by its index: \"$indexed\""
[ -n "$(grep -E 'state [a-z]+, p=' <<<"$mermaid" || true)" ] \
    || fail "The Mermaid draws no box naming the state it settles on."
for label in $(grep -Eoh 'state [a-z]+, p=' <<<"$mermaid" \
    | sed -E 's/^state //; s/,.*$//' | sort -u); do
    known=
    for name in "${STATE_NAMES[@]}"; do
        [ "$name" != "$label" ] || known=1
    done
    [ -n "$known" ] || fail "The Mermaid names a state \"$label\", not one --names gave."
done
for index in "${!STATE_NAMES[@]}"; do
    grep -Fq "        b$index[\"state ${STATE_NAMES[index]}: " <<<"$mermaid" \
        || fail "The Mermaid legend does not name state $index \"${STATE_NAMES[index]}\"."
done
