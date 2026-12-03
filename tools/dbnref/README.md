# dbnref — doc-dbn's own answers, for `data/dbn/`

`data/dbn/reference.kb` holds numbers this repository did not work out: doc-dbn's own log alphas
and posteriors for the model in `data/dbn/facts.kb`. This folder is the harness that produced
them, kept beside the data so the figures can be regenerated and disagreed with rather than taken
on trust. `test/dbn.ms` is what holds the knowledge base against them.

## What it needs

* the .NET 10 SDK
* a checkout of `doc-dbn` beside this repository — `../doc-dbn`, whose
  `src/DocDbn.Core/DocDbn.Core.csproj` is what is referenced. A checkout somewhere else:
  `dotnet run -c Release -p:DocDbnCore=<path to DocDbn.Core.csproj> -- <document> 8`

## Running it

    cd tools/dbnref
    dotnet run -c Release -- ../../../doc-dbn/samples/bayesian_networking/bayesian_network.md 8 > dbnref.txt
    python mkdata.py dbnref.txt

The second command rewrites `data/dbn/facts.kb` and `data/dbn/reference.kb` in place, so a rerun
on the same document leaves this repository as it was apart from what a changed doc-dbn says. The
run is deterministic - a fixed seed, no clock, no network - so a dump that diffs clean against the
one before it is the check that it still is.

The arguments are the document and how many of its sentences to filter. The model is always
trained on the whole document (179 sentences for the sample here) and filtered over the first
`take`, which is what makes slice 0's evidence a real sentence's rather than a corpus's; `take`
of 8 is what `data/dbn/` holds, and a different one produces a reference the facts beside it do
not match.

## What it does

`Program.cs` trains doc-dbn's `ContentModel` with the settings `appsettings.yaml` ships - six
latent states, seed 1, 40 EM iterations, four restarts, smoothing 0.1, topicWeight 1, tolerance
1e-4 - over the document's sentences, builds the hidden chain with `ToNetwork()`, and prints:

| What | Where it comes from |
|---|---|
| `loginitial` | the prior distribution, logged |
| `logtransition <from> …` | one row of `ToNetwork()`'s transition CPT, logged |
| `emission` a slice | `EmissionLogProbability(sentence, state)` |
| `alpha` a slice | `HmmMath.Forward` over the three above |
| `posterior` a slice | `ContentModel.Filter` over the same sentences |

The alphas and the posteriors are two paths through the same model, which is why both are kept:
the knowledge base's filter is held against the alphas, and a doc-dbn that disagreed with itself
about a slice would show up as the two columns not normalizing to one.

`mkdata.py` reads that dump and writes the two data files: the model as facts - a
`has-log-transition-to-N` cell per predecessor, `has-transition-name` saying which predicate a
destination state's cells live under, a row a sentence with its evidence, and slice 0's alphas -
and doc-dbn's answers as `has-reference-log-alpha` and `has-reference-posterior`, a row each.

What the check then reports is in [DONE.md](../../DONE.md), under "The filter, on doc-dbn's own
model".
