#!/usr/bin/env bash
# ask.sh — send prompt lines to micro-expert and print only what it says.
#
#   ./ask.sh < lines.txt
#   ./ask.sh --domain examples/devices --verbose <<'EOF'
#   needs-attention(?d, high-cpu)
#   /exit
#   EOF
#
# Every line is one prompt line: a fact, a question, a rule or a /command. The run is
# --offline and --log-level error, so no log lines, no network, and no escape codes;
# the "Type a fact..." hint and the "? " prompt markers are stripped. Set
# MICRO_EXPERT_ROOT if the skill is not inside the micro-expert repository, and
# MICRO_EXPERT_ONLINE=1 to let a question reach a service.

set -uo pipefail

root="${MICRO_EXPERT_ROOT:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../../.." && pwd)}"
flags=(--log-level error)
if [ "${MICRO_EXPERT_ONLINE:-0}" != "1" ]; then
	flags=(--offline "${flags[@]}")
fi

NO_COLOR=1 "$root/micro-expert.sh" "${flags[@]}" "$@" |
	sed -e '/^Type a fact, a question or a rule as/d' -e 's/^? //'
