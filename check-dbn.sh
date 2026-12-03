#!/usr/bin/env bash
# Runs the dbn suite and the diagram beside it: the cases in test/dbn.ms, then the check that
# data/dbn/paper/belief.svg is still what tools/dbnref --svg draws from the paper.
# Run this from anywhere; it works out the repo root itself.

set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PAPER="$ROOT/../doc-dbn/samples/bayesian_networking/2110.04480v1.html"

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

(cd "$ROOT" && "$INTERPRETER" test/run.ms --file dbn.ms) \
    || fail "The dbn cases failed."

(cd "$ROOT/tools/dbnref" && dotnet run -c Release -- "$PAPER" 5 --states 4 \
    --out ../../data/dbn/paper --svg --check) \
    || fail "belief.svg is not what --svg draws."
