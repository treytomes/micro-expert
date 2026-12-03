"""Turns dbnref's dump into the two files data/dbn/ holds.

    dotnet run -c Release -- <document> 8 > dbnref.txt
    python mkdata.py dbnref.txt

The first file is the model as facts - the transition CPT as cells, one sentence's evidence a
row, slice 0's alphas - and the second is doc-dbn's own answers for the same rows, which
test/dbn.ms holds the knowledge base against. Both are written beside this folder's parent, so a
rerun rewrites data/dbn/ in place rather than beside it.
"""

import io
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", "data", "dbn"))
DUMP = sys.argv[1] if len(sys.argv) > 1 else "dbnref.txt"

text = io.open(DUMP, "r", encoding="utf-8").read().splitlines()

states = 0
slices = 0
loginitial = []
logtransition = {}
emission = {}
alpha = {}
posterior = {}

for line in text:
	line = line.strip()
	if line.startswith("states "):
		states = int(line.split()[1])
	elif line.startswith("slices "):
		slices = int(line.split()[1])
	elif line.startswith("loginitial "):
		loginitial = [float(x) for x in line.split()[1:]]
	elif line.startswith("logtransition "):
		parts = line.split()
		logtransition[int(parts[1])] = [float(x) for x in parts[2:]]
	elif line.startswith("slice "):
		t = int(line.split()[1])
		rest = line.split()
		at = rest.index("emission")
		alphaAt = rest.index("alpha")
		posteriorAt = rest.index("posterior")
		emission[t] = [float(x) for x in rest[at + 1:alphaAt]]
		alpha[t] = [float(x) for x in rest[alphaAt + 1:posteriorAt]]
		posterior[t] = [float(x) for x in rest[posteriorAt + 1:]]

assert len(logtransition) == states and len(emission) == slices, (logtransition, emission)


def n(value):
	return repr(float(value))


def row(t, s):
	return "row-" + str(t) + "-state-" + str(s)


facts = [
	"// data/dbn/facts.kb — one of doc-dbn's own networks, written out as facts.",
	"//",
	"// doc-dbn/src/DocDbn.Core/Sequence/ContentModel.cs trained on",
	"// samples/bayesian_networking/bayesian_network.md with the settings appsettings.yaml ships:",
	"// 6 latent states, seed 1, 40 EM iterations, 4 restarts, smoothing 0.1, topicWeight 1. It is a",
	"// hidden chain - the transition CPT its ToNetwork() builds plus a per-sentence word emission -",
	"// and what is kept here is its log space form, because a chain's product underflows: the cell",
	"// that has-log-transition-to-N holds is log P(state_t = N | state_{t-1} = from), the prior is",
	"// log P(state_0), and a row's has-log-likelihood is the log of the emission for the words of",
	"// one sentence.",
	"//",
	"// A state names its own cells rather than joining them through an edge, which is one fact a",
	"// predecessor where the joined shape asks three: has-transition-name says which predicate a",
	"// destination state's cells live under, so one rule answers every state of a slice. data/dbn/",
	"// schema.kb declares the whole family in one line, and its '*' is what DONE.md's entry on what",
	"// a chain slice costs calls the cost of the naming.",
	"//",
	"// Slice 0's alphas are facts, the prior times that slice's evidence, exactly as doc-dbn's",
	"// first forward step answers them. Every later slice is derived by data/dbn/rules.kb.",
	"//",
	"// Written by tools/dbnref/mkdata.py from tools/dbnref/Program.cs's dump, which is the only",
	"// thing here that is doc-dbn's arithmetic rather than this repository's.",
	"",
	"// ── The chain: one row a sentence, one alpha a row ──────────────────────────",
	"",
]

for t in range(slices):
	facts.append("// sentence " + str(t + 1) + " of the document")
	for s in range(states):
		facts.append("at-slice(" + row(t, s) + ", " + str(t) + ")")
	for s in range(states):
		facts.append("is-state(" + row(t, s) + ", " + str(s) + ")")
	for s in range(states):
		facts.append("has-log-likelihood(" + row(t, s) + ", " + n(emission[t][s]) + ")")
	facts.append("")

facts.append("// ── The CPT, as the cells a destination state names ────────────────────────")
facts.append("")
for to in range(states):
	facts.append("has-transition-name(" + str(to) + ", has-log-transition-to-" + str(to) + ")")
facts.append("")
for to in range(states):
	facts.append("// P(state = " + str(to) + " | state before)")
	for frm in range(states):
		facts.append("has-log-transition-to-" + str(to) + "(" + str(frm) + ", " +
			n(logtransition[frm][to]) + ")")
	facts.append("")

facts.append("// ── Where the filter starts: the prior, times the first sentence's evidence ──")
facts.append("")
for s in range(states):
	facts.append("has-log-alpha(" + row(0, s) + ", " +
		n(loginitial[s] + emission[0][s]) + ")")

io.open(ROOT + "/facts.kb", "w", encoding="utf-8", newline="\r\n").write("\n".join(facts) + "\n")

reference = [
	"// data/dbn/reference.kb — doc-dbn's own answers for the model in data/dbn/facts.kb.",
	"//",
	"// The same content model's ForwardFilterEngine, asked over the same eight sentences: a",
	"// has-reference-log-alpha per row is the log of its forward message alpha_t(s), and a",
	"// has-reference-posterior is that message over the mass the whole slice carries, which is the",
	"// filter's P(state_t | sentences 1..t). The two are one answer in two forms, kept as doc-dbn",
	"// printed them so a check can hold the knowledge base's own derivation against them.",
	"//",
	"// Written by tools/dbnref/Program.cs, built against DocDbn.Core:",
	"// ContentModel.Train(all 179 sentences, the settings above), then HmmMath.Forward over the",
	"// first eight sentences' emissions. Nothing here is a knowledge base's arithmetic.",
	"",
]

for t in range(slices):
	reference.append("// sentence " + str(t + 1))
	for s in range(states):
		reference.append("has-reference-log-alpha(" + row(t, s) + ", " + n(alpha[t][s]) + ")")
	for s in range(states):
		reference.append("has-reference-posterior(" + row(t, s) + ", " + n(posterior[t][s]) + ")")
	reference.append("")

io.open(ROOT + "/reference.kb", "w", encoding="utf-8", newline="\r\n").write("\n".join(reference) + "\n")

print("facts.kb:", len(facts), "lines; reference.kb:", len(reference), "lines")
print("states", states, "slices", slices)
