using System.Globalization;
using System.Text;
using DocDbn.Core.Documents;
using DocDbn.Core.Inference;
using DocDbn.Core.Network;
using DocDbn.Core.Probability;
using DocDbn.Core.Sequence;
using DocDbn.Core.Summarization;

// One of doc-dbn's own networks, written out as a knowledge base's facts. The network is not
// printed by hand: this walks the DynamicBayesianNetwork a model returns, so a model with another
// state count, another state name or another length needs no edit here.
//
//   dotnet run -c Release -- <document> [slices] [--states k] [--out dir] [--zero t]
//                          [--report]
//
//   ... tests/data/dbn, 8 sentences, 6 states
//   ... --states 4 --out ../../data/dbn/alt   the second model the checks run
//   ... --zero 3                              one sentence's evidence set to nothing
//   ... --report                              one block a sentence: its words, the posterior
//                                             it settles on and the tree under it; writes nothing
//   ... --bullets                             doc-dbn's own summary: its bullets, each with the
//                                             posterior it settles on and the tree under it;
//                                             writes nothing
//   ... --words                               each slice's sentence, as a fact of its own
//   ... --selftest                             the two shapes the writer refuses
//
// It writes two files into the output folder: facts.kb, the network as facts, and reference.kb,
// what doc-dbn's own engine answers over the same numbers. data/dbn/schema.kb and data/dbn/rules.kb
// are hand-written and shared by every chain, because the vocabulary below does not vary with the
// network - only the rows do.
//
// `--zero t` writes zero/t.kb instead: the same answers with sentence t's emission row set to 0 for
// every state, which is that sentence carrying no evidence at all. It is what a counterfactual in
// test/dbn.ms is held against - the knowledge base zeroes the row itself and derives the rest of
// the chain, and doc-dbn says what that should come to.
//
// What makes the walk generic is doc-dbn's own boundary: a 2-TBN plus a per-slice emission matrix,
// which is exactly what IInferenceEngine is handed. Everything model-specific is above that line
// (ContentModel.Train, EmissionLogProbability); below it, a network is a variable template, a
// prior CPT and a transition CPT, and a state's name is read out of the variable rather than
// assumed to be its index.

if (args.Length > 0 && args[0] == "--selftest")
{
	SelfTest();
	return;
}

var document = args.Length > 0
	? args[0]
	: throw new ArgumentException(
		"usage: dbnref <document> [slices] [--states k] [--out dir] [--zero t] [--report]" +
			" [--bullets] [--words]");
var slices = 8;
var states = 6;
var outDir = "../../data/dbn";
var zero = -1;
var report = false;
var bullets = false;
var words = false;
for (var at = 1; at < args.Length; at++)
{
	switch (args[at])
	{
		case "--states":
			states = int.Parse(args[++at], CultureInfo.InvariantCulture);
			break;
		case "--out":
			outDir = args[++at];
			break;
		case "--zero":
			zero = int.Parse(args[++at], CultureInfo.InvariantCulture);
			break;
		case "--report":
			report = true;
			break;
		case "--bullets":
			bullets = true;
			break;
		case "--words":
			words = true;
			break;
		default:
			slices = int.Parse(args[at], CultureInfo.InvariantCulture);
			break;
	}
}

// The document is read by the reader doc-dbn itself selects, so a paper's .html is extracted by
// its own HtmlTextExtractor rather than by a regex here, and a .md is plain text.
var text = DocumentReaders.SelectFor(document).ReadAsync(document).GetAwaiter().GetResult().Text;
var read = SentenceReader.FromText(text);
var all = read.Select(s => (IReadOnlyList<string>)s.Words).ToList();
var sentences = all.Take(slices).ToList();

var options = new ContentModelOptions
{
	States = states,
	EmIterations = 40,
	RandomRestarts = 4,
	Seed = 1,
	Smoothing = 0.1,
	TopicWeight = 1.0,
	Tolerance = 1e-4,
};

// Trained on the whole document and filtered over the first `slices`, which is what makes slice 0's
// evidence a real sentence's rather than a corpus's.
var model = ContentModel.Train(all, options);
if (bullets)
{
	// The bullets doc-dbn's own Summarize action selects, with the settings its appsettings.yaml
	// ships, read the way its REPL reads a document: paragraph-aware, with the hygiene filter that
	// drops headings and dangling fragments. The facts are written from the raw split, so each bullet
	// is matched back to the sentence it is before its block is printed - a bullet is a sentence, not
	// an index into a different spine.
	var origin = SentenceExtraction.ReadSentences(text);
	var picks = ExtractiveSummarizer.SelectIndices(origin, SummaryMethod.Hmm, true,
		SummarizerSettings(), SummaryModelSettings());
	var where = new List<int>(picks.Count);
	foreach (var pick in picks)
	{
		for (var t = 0; t < all.Count; t++)
		{
			if (all[t].SequenceEqual(origin[pick].Words) && !where.Contains(t))
			{
				where.Add(t);
				break;
			}
		}
	}

	Say(Read(model.ToNetwork(), Emissions(model, all)), all, SentenceFacts(all),
		read.Select(s => s.Text).ToList(), Path.GetFileName(document), where);
	return;
}

var chain = Read(model.ToNetwork(), Emissions(model, sentences));
if (report)
{
	Say(chain, all, SentenceFacts(sentences), null, Path.GetFileName(document), null);
	return;
}

var source = new Provenance(Label(outDir), Path.GetFileName(document), all.Count, sentences.Count,
	options);

Directory.CreateDirectory(outDir);
if (zero >= 0)
{
	WriteZero(chain, Path.Combine(outDir, "zero"), source, zero);
	return;
}

WriteFacts(chain, Path.Combine(outDir, "facts.kb"), source,
	words ? SentenceFacts(sentences) : null);
WriteReference(chain, Path.Combine(outDir, "reference.kb"), source);
Console.WriteLine(source.Label + ": " + chain.States.Count + " states over " + sentences.Count +
	" sentences, " + chain.Emission.Length + " rows");

// A chain's facts are one variable per slice with its transitions parented on itself; anything else
// is refused here rather than written as facts no rule in data/dbn/rules.kb would read.
static Chain Read(DynamicBayesianNetwork network, double[][] emission)
{
	if (network.Variables.Count != 1)
	{
		throw new ArgumentException(
			"a chain writes out as facts, and this network has " + network.Variables.Count + " variables");
	}

	var variable = network.Variables.Values.First();
	foreach (var cpt in network.TransitionModel.Values)
	{
		if (cpt.Parents.Count != 1 || cpt.Parents[0].Name != cpt.Child.Name)
		{
			throw new ArgumentException(
				"a chain's transition is parented on the slice before it, and " + cpt.Child.Name + "'s is not");
		}
	}

	if (emission.Length == 0 || emission[0].Length != variable.Cardinality)
	{
		throw new ArgumentException("the emission matrix does not have a column per state");
	}

	var states = variable.States;
	var prior = network.PriorModel[variable.Name].DistributionGiven(Assignment.Empty);
	var transition = network.TransitionModel[variable.Name];
	var logInitial = new double[states.Count];
	for (var s = 0; s < states.Count; s++)
	{
		logInitial[s] = Math.Log(prior[states[s]]);
	}

	var logTransition = new double[states.Count][];
	for (var from = 0; from < states.Count; from++)
	{
		var row = transition.DistributionGiven(Assignment.Empty.With(variable.Name, states[from]));
		logTransition[from] = new double[states.Count];
		for (var to = 0; to < states.Count; to++)
		{
			logTransition[from][to] = Math.Log(row[states[to]]);
		}
	}

	return new Chain(network, variable.Name, states, Suffixes(states), logInitial, logTransition,
		emission);
}

// A state's cells take a predicate of their own, named after the state as the network names it.
// The shipped model calls its states "0".."5", so this reproduces has-log-transition-to-3; a model
// that names them "sports" writes has-log-transition-to-sports under the same family line.
static string[] Suffixes(IReadOnlyList<string> labels)
{
	var taken = new HashSet<string>(StringComparer.Ordinal);
	var suffixes = new string[labels.Count];
	for (var s = 0; s < labels.Count; s++)
	{
		var suffix = Sanitise(labels[s]);
		var candidate = suffix;
		for (var n = 2; taken.Contains(candidate); n++)
		{
			candidate = suffix + "-" + n;
		}

		taken.Add(candidate);
		suffixes[s] = candidate;
	}

	return suffixes;
}

// A predicate is lower-case letters and digits joined by '-', so a name's other characters become
// the joins between them.
static string Sanitise(string label)
{
	var text = new StringBuilder();
	foreach (var c in label.ToLowerInvariant())
	{
		if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9'))
		{
			text.Append(c);
		}
		else if (text.Length > 0 && text[^1] != '-')
		{
			text.Append('-');
		}
	}

	var suffix = text.ToString().Trim('-');
	return suffix.Length == 0 ? "state" : suffix;
}

static string Label(string outDir)
{
	var label = outDir.Replace('\\', '/').TrimEnd('/');
	while (label.StartsWith("../", StringComparison.Ordinal))
	{
		label = label[3..];
	}

	return label.StartsWith("./", StringComparison.Ordinal) ? label[2..] : label;
}

// Round-trip shortest form, spelled the way the knowledge base's own reader and the files this
// replaced both spell a number: a lower-case exponent, and a '.0' on a whole one.
static string N(double value)
{
	var text = value.ToString("R", CultureInfo.InvariantCulture).Replace('E', 'e');
	return text.Contains('.') || text.Contains('e') ? text : text + ".0";
}

static string Row(int slice, int state) => "row-" + slice + "-state-" + state;

// The sentence a slice is, as the fact that says so: doc-dbn's own reader's words, quoted because
// a sentence holds spaces. No rule reads it; it is there so the report - and a check - can read the
// sentence back out of the facts rather than out of the document.
static List<string> SentenceFacts(IReadOnlyList<IReadOnlyList<string>> sentences)
{
	var facts = new List<string>(sentences.Count);
	for (var t = 0; t < sentences.Count; t++)
	{
		var words = string.Join(" ", sentences[t]).Replace("\"", string.Empty);
		facts.Add("has-sentence(" + t + ", \"" + words + "\")");
	}

	return facts;
}

// The words a sentence's fact carries: the fact is has-sentence(t, "words"), and the report reads
// the sentence back out of it rather than out of the document again.
static string Sentence(string fact) =>
	fact[(fact.IndexOf(", \"", StringComparison.Ordinal) + 3)..^2];

static string[] Header(Chain chain, Provenance source)
{
	var states = chain.States.Count;
	var lines = new List<string>
	{
		"// " + source.Label + "/facts.kb — one of doc-dbn's own networks, written out as facts.",
		"//",
		"// doc-dbn/src/DocDbn.Core/Sequence/ContentModel.cs trained on " + source.Document +
			" with the",
		"// settings appsettings.yaml ships: " + states + " latent states, seed 1, 40 EM iterations," +
			" 4 restarts,",
		"// smoothing 0.1, topicWeight 1; filtered over the first " + source.Slices + " of its " +
			source.Sentences + " sentences.",
		"// The network below is not written by hand: it is the DynamicBayesianNetwork ToNetwork()",
		"// returns, walked variable by variable, so a model with another state count, another state",
		"// name or another length writes out this way too. What is kept is its log space form, because",
		"// a chain's product underflows: the cell has-log-transition-to-<state> holds is",
		"// log P(s | the slice before), the prior is log P(state_0), and a row's has-log-likelihood",
		"// is the log of the emission for the words of one sentence.",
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
		"// Written by tools/dbnref/Program.cs, which walks the network rather than printing one model's",
		"// numbers: nothing here is this repository's arithmetic.",
	};
	return [.. lines];
}

static void WriteFacts(Chain chain, string path, Provenance source,
	IReadOnlyList<string>? sentences)
{
	var lines = new List<string>(Header(chain, source))
	{
		"",
		"// ── The chain: one row a sentence, one alpha a row ──────────────────────────",
		"",
	};

	for (var t = 0; t < chain.Emission.Length; t++)
	{
		lines.Add("// sentence " + (t + 1) + " of the document");
		// The words, when --words asks for them: inertia under these rules, but the fact is what
		// lets a check say which sentence an answer came from rather than saying so in a comment.
		if (sentences != null)
		{
			lines.Add(sentences[t]);
		}
		for (var s = 0; s < chain.States.Count; s++)
		{
			lines.Add("at-slice(" + Row(t, s) + ", " + t + ")");
		}

		for (var s = 0; s < chain.States.Count; s++)
		{
			lines.Add("is-state(" + Row(t, s) + ", " + s + ")");
		}

		for (var s = 0; s < chain.States.Count; s++)
		{
			lines.Add("has-log-likelihood(" + Row(t, s) + ", " + N(chain.Emission[t][s]) + ")");
		}

		lines.Add("");
	}

	lines.Add("// ── The CPT, as the cells a destination state names ────────────────────────");
	lines.Add("");
	for (var to = 0; to < chain.States.Count; to++)
	{
		lines.Add("has-transition-name(" + to + ", has-log-transition-to-" + chain.Suffixes[to] + ")");
	}

	lines.Add("");
	for (var to = 0; to < chain.States.Count; to++)
	{
		lines.Add("// P(state = " + chain.States[to] + " | state before)");
		for (var from = 0; from < chain.States.Count; from++)
		{
			lines.Add("has-log-transition-to-" + chain.Suffixes[to] + "(" + from + ", " +
				N(chain.LogTransition[from][to]) + ")");
		}

		lines.Add("");
	}

	lines.Add("// ── Where the filter starts: the prior, times the first sentence's evidence ──");
	lines.Add("");
	for (var s = 0; s < chain.States.Count; s++)
	{
		var log = chain.LogInitial[s] + chain.Emission[0][s];
		lines.Add("has-log-alpha(" + Row(0, s) + ", " + N(log) + ")");
	}

	Write(path, lines);
}

static void WriteReference(Chain chain, string path, Provenance source)
{
	var lines = new List<string>
	{
		"// " + source.Label + "/reference.kb — doc-dbn's own answers for the model in " +
			source.Label + "/facts.kb.",
		"//",
		"// The same content model's ForwardFilterEngine, asked over the same " + source.Slices +
			" sentences: a",
		"// has-reference-log-alpha per row is the log of its forward message alpha_t(s), and a",
		"// has-reference-posterior is that message over the mass the whole slice carries, which is the",
		"// filter's P(state_t | sentences 1..t). The two are one answer in two forms, kept as doc-dbn",
		"// printed them so a check can hold the knowledge base's own derivation against them.",
		"//",
		"// Written by tools/dbnref/Program.cs, built against DocDbn.Core: ContentModel.Train(all",
		"// " + source.Sentences + " sentences, the settings above), then HmmMath.Forward over the" +
			" first " + source.Slices,
		"// sentences' emissions. Nothing here is a knowledge base's arithmetic.",
		"",
	};

	var (alpha, _) = HmmMath.Forward(chain.LogInitial, chain.LogTransition, chain.Emission);
	var posteriors = new ForwardFilterEngine().Filter(chain.Network, chain.Emission, chain.Variable);

	for (var t = 0; t < chain.Emission.Length; t++)
	{
		lines.Add("// sentence " + (t + 1));
		for (var s = 0; s < chain.States.Count; s++)
		{
			lines.Add("has-reference-log-alpha(" + Row(t, s) + ", " + N(alpha[t][s]) + ")");
		}

		for (var s = 0; s < chain.States.Count; s++)
		{
			lines.Add("has-reference-posterior(" + Row(t, s) + ", " +
				N(posteriors[t][chain.States[s]]) + ")");
		}

		lines.Add("");
	}

	Write(path, lines);
}

// A chain's emission rows, one a sentence: the log of doc-dbn's per-state probability for it.
static double[][] Emissions(ContentModel model, IReadOnlyList<IReadOnlyList<string>> sentences)
{
	var emission = new double[sentences.Count][];
	for (var t = 0; t < sentences.Count; t++)
	{
		emission[t] = new double[model.StateCount];
		for (var s = 0; s < model.StateCount; s++)
		{
			emission[t][s] = model.EmissionLogProbability(sentences[t], s);
		}
	}

	return emission;
}

// What doc-dbn's appsettings.yaml ships for its Summarize action, so --bullets prints the bullets
// its own run prints rather than a selection this tool chose.
static SummarizerOptions SummarizerSettings() => new()
{
	Ratio = 0.2,
	MinSentences = 3,
	MaxSentences = 12,
	Diversity = 0.3,
	MinWords = 5,
	PositionWeight = 0.25,
};

// The content-model settings the REPL's Summarize action trains with: its own clamp to six states
// and two restarts, over the segmentation settings above.
static ContentModelOptions SummaryModelSettings() => new()
{
	States = 6,
	EmIterations = 40,
	RandomRestarts = 2,
	Seed = 1,
	TopicWeight = 1.0,
};

// A human-readable ledger of the chain: one line a sentence, with the state the filter settles
// on and how sure it is, so a reader can find a summary bullet and see which slice it is.
// The report, one block a slice: the words, read back out of the sentence's fact rather than out
// of the document a second time, the state the filter settles on with its posterior to four places,
// and the step that posterior stood on. The step is the filter's own tree, one slice deep: the
// posterior, its row's alpha, the facts the alpha reads and the cells it moved through, then the
// slice before as facts - whose own step is the block above, so the whole derivation is read by
// reading the blocks in order rather than printed a second time under every slice.
static void Say(Chain chain, IReadOnlyList<IReadOnlyList<string>> all,
	IReadOnlyList<string> sentences, IReadOnlyList<string>? texts, string name,
	IReadOnlyList<int>? bullets)
{
	var states = chain.States.Count;
	var order = bullets ?? Enumerable.Range(0, chain.Emission.Length).ToList();
	var posteriors = new ForwardFilterEngine().Filter(chain.Network, chain.Emission, chain.Variable);
	var alphas = Alphas(chain);
	Console.WriteLine(name + ": " + states + " states over " +
		(bullets == null ? "the first " + order.Count : order.Count + " bullets") +
		" of its " + all.Count + " sentences");
	for (var at = 0; at < order.Count; at++)
	{
		var t = order[at];
		var best = 0;
		for (var s = 1; s < states; s++)
		{
			if (posteriors[t][chain.States[s]] > posteriors[t][chain.States[best]])
			{
				best = s;
			}
		}

		var p = posteriors[t][chain.States[best]];
		Console.WriteLine();
		Console.WriteLine((at + 1) + ".  " + (bullets == null ? "" : "sentence " + t + "  ") +
			"state " + best + "  p=" + N(Math.Round(p, 4)));
		Console.WriteLine("    " + (texts == null ? Sentence(sentences[t]) : texts[t]));
		Console.WriteLine("    has-posterior(" + Row(t, best) + ", " + N(Math.Round(p, 4)) + ")");
		Console.WriteLine("      at-slice(" + Row(t, best) + ", " + t + ")");
		Console.WriteLine("      has-log-alpha(" + Row(t, best) + ", " + N(alphas[t][best]) +
			")" + (t == 0 ? "  (a fact)" : string.Empty));
		if (t > 0)
		{
			Alpha(chain, alphas, t, best);
		}

		for (var s = 0; s < states; s++)
		{
			if (s == best) continue;
			Console.WriteLine("      has-log-alpha(" + Row(t, s) + ", " + N(alphas[t][s]) +
				")  (the slice's mass)");
		}
	}
}

// One row's alpha, spelled out: the state it is, the evidence it read and the cell each
// predecessor came through. The slice before is derived in the block above rather than under this
// one, and each line there says so instead of calling a derivation a fact.
static void Alpha(Chain chain, double[][] alphas, int t, int best)
{
	const string indent = "        ";
	var states = chain.States.Count;
	Console.WriteLine(indent + "is-state(" + Row(t, best) + ", " + best + ")");
	Console.WriteLine(indent + "has-log-likelihood(" + Row(t, best) + ", " +
		N(chain.Emission[t][best]) + ")");
	for (var from = 0; from < states; from++)
	{
		Console.WriteLine(indent + "has-log-transition-to-" + best + "(" + from + ", " +
			N(chain.LogTransition[from][best]) + ")");
		Console.WriteLine(indent + "  has-log-alpha(" + Row(t - 1, from) + ", " +
			N(alphas[t - 1][from]) + ")  (its own step is above)");
	}
}

// The chain's alphas, by the recurrence data/dbn/rules.kb proves: slice 0's is its prior times
// its evidence, and a later one is its evidence over the mass the slice before hands on through
// the cell its state names. Used to print the tree, not to answer anything: the posteriors beside
// the numbers come from doc-dbn's engine, and the alphas are what that answer was built from.
static double[][] Alphas(Chain chain)
{
	var states = chain.States.Count;
	var alphas = new double[chain.Emission.Length][];
	alphas[0] = new double[states];
	for (var s = 0; s < states; s++)
	{
		alphas[0][s] = chain.LogInitial[s] + chain.Emission[0][s];
	}

	for (var t = 1; t < chain.Emission.Length; t++)
	{
		alphas[t] = new double[states];
		for (var to = 0; to < states; to++)
		{
			var carried = new double[states];
			for (var from = 0; from < states; from++)
			{
				carried[from] = alphas[t - 1][from] + chain.LogTransition[from][to];
			}

			alphas[t][to] = chain.Emission[t][to] + LogSumExp(carried);
		}
	}

	return alphas;
}

// log(sum(exp(v))) over the rows a state carries, shifted by the largest so a row far below it
// contributes nothing rather than underflowing to zero.
static double LogSumExp(IReadOnlyList<double> values)
{
	var most = double.NegativeInfinity;
	foreach (var value in values)
	{
		if (value > most) most = value;
	}

	var total = 0.0;
	foreach (var value in values)
	{
		total += Math.Exp(value - most);
	}

	return most + Math.Log(total);
}

// One sentence carrying no evidence at all: its emission row is 0 for every state, so the forward
// pass is the answer a counterfactual has to reach. Only the slices from the zeroed one on are
// written - the ones before it are reference.kb's own numbers, since a sentence cannot change what
// was already read.
static void WriteZero(Chain chain, string folder, Provenance source, int zero)
{
	if (zero < 0 || zero >= chain.Emission.Length)
	{
		throw new ArgumentException("--zero names a sentence, and this run filtered " +
			chain.Emission.Length);
	}

	var emission = chain.Emission.Select(row => (double[])row.Clone()).ToArray();
	for (var s = 0; s < emission[zero].Length; s++)
	{
		emission[zero][s] = 0.0;
	}

	var lines = new List<string>
	{
		"// " + source.Label + "/zero/" + zero + ".kb — doc-dbn's answers with sentence " +
			(zero + 1) + " silent.",
		"//",
		"// The model in ../facts.kb, and that sentence's emission row set to 0 for every state. A log",
		"// likelihood of 0 everywhere is a sentence that says nothing, so HmmMath.Forward over this",
		"// matrix is what test/dbn.ms holds a counterfactual derived there against.",
		"//",
		"// Only the slices from the zeroed one on are written: the ones before it are reference.kb's",
		"// own numbers, because a sentence cannot change what was already read.",
		"//",
		"// Written by tools/dbnref/Program.cs --zero " + zero + ".",
		"",
	};

	var (alpha, _) = HmmMath.Forward(chain.LogInitial, chain.LogTransition, emission);
	var posteriors = new ForwardFilterEngine().Filter(chain.Network, emission, chain.Variable);

	for (var t = zero; t < emission.Length; t++)
	{
		lines.Add("// sentence " + (t + 1) + (t == zero ? ", with no evidence" : string.Empty));
		for (var s = 0; s < chain.States.Count; s++)
		{
			lines.Add("has-reference-log-alpha(" + Row(t, s) + ", " + N(alpha[t][s]) + ")");
		}

		for (var s = 0; s < chain.States.Count; s++)
		{
			lines.Add("has-reference-posterior(" + Row(t, s) + ", " +
				N(posteriors[t][chain.States[s]]) + ")");
		}

		lines.Add("");
	}

	Directory.CreateDirectory(folder);
	Write(Path.Combine(folder, zero + ".kb"), lines);
}

// The writer takes a chain and refuses the two shapes doc-dbn does not build. No network in this
// tree can reach either refusal, so this is what runs them: --selftest exits non-zero if a shape
// is accepted, or if the chain every model here does build is refused.
static void SelfTest()
{
	var wellFormed = HiddenChainNetwork.Build([0.5, 0.5], [[0.9, 0.1], [0.2, 0.8]]);
	Read(wellFormed, [[0.0, 0.0]]);
	Console.WriteLine("accepted: the single-variable chain HiddenChainNetwork builds");

	var state = new RandomVariable("state", ["0", "1"]);
	var other = new RandomVariable("other", ["0", "1"]);
	var failures = 0;

	var two = new DynamicBayesianNetwork(
		new Dictionary<string, RandomVariable>(StringComparer.Ordinal)
		{
			["state"] = state,
			["other"] = other,
		},
		new Dictionary<string, ConditionalProbabilityTable>(StringComparer.Ordinal)
		{
			["state"] = Table(state, null),
			["other"] = Table(other, null),
		},
		new Dictionary<string, ConditionalProbabilityTable>(StringComparer.Ordinal)
		{
			["state"] = Table(state, state),
			["other"] = Table(other, state),
		});
	failures += Refuses(two, "two variables a slice", "writes out as facts");

	var across = new DynamicBayesianNetwork(
		new Dictionary<string, RandomVariable>(StringComparer.Ordinal) { ["state"] = state },
		new Dictionary<string, ConditionalProbabilityTable>(StringComparer.Ordinal)
		{
			["state"] = Table(state, null),
		},
		new Dictionary<string, ConditionalProbabilityTable>(StringComparer.Ordinal)
		{
			["state"] = Table(state, other),
		});
	failures += Refuses(across, "a transition parented on another variable", "parented on the slice");

	Environment.ExitCode = failures;
}

// Refused by the writer's own guard, not by doc-dbn throwing somewhere further in: the message has
// to be the one the guard writes, which is what makes this exercise the guard rather than a
// KeyNotFoundException that happens to be an ArgumentException too.
static int Refuses(DynamicBayesianNetwork network, string what, string guard)
{
	try
	{
		Read(network, [[0.0, 0.0]]);
		Console.WriteLine("NOT REFUSED: " + what);
		return 1;
	}
	catch (ArgumentException error) when (error.Message.Contains(guard, StringComparison.Ordinal))
	{
		Console.WriteLine("refused, " + what + ": " + error.Message);
		return 0;
	}
	catch (Exception error)
	{
		Console.WriteLine("refused for the wrong reason, " + what + ": " + error.GetType().Name +
			": " + error.Message);
		return 1;
	}
}

static ConditionalProbabilityTable Table(RandomVariable child, RandomVariable? parent)
{
	var values = new Dictionary<string, double>(StringComparer.Ordinal);
	foreach (var name in child.States)
	{
		values[name] = 1.0 / child.Cardinality;
	}

	var rows = new Dictionary<string, CategoricalDistribution>(StringComparer.Ordinal);
	if (parent == null)
	{
		rows[string.Empty] = new CategoricalDistribution(values);
	}
	else
	{
		foreach (var name in parent.States)
		{
			rows[parent.Name + "=" + name] = new CategoricalDistribution(values);
		}
	}

	return new ConditionalProbabilityTable(child, parent == null ? [] : [parent], rows);
}

static void Write(string path, List<string> lines)
{
	// CRLF whatever the platform, since that is how the rest of this repository's files end a line.
	File.WriteAllText(path, string.Join("\r\n", lines) + "\r\n");
}

internal sealed record Provenance(string Label, string Document, int Sentences, int Slices,
	ContentModelOptions Settings);

internal sealed record Chain(
	DynamicBayesianNetwork Network,
	string Variable,
	IReadOnlyList<string> States,
	string[] Suffixes,
	double[] LogInitial,
	double[][] LogTransition,
	double[][] Emission);
