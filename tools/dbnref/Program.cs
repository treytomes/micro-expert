using System.Globalization;
using System.Text;
using DocDbn.Core.Inference;
using DocDbn.Core.Network;
using DocDbn.Core.Sequence;
using DocDbn.Core.Summarization;

// One of doc-dbn's own networks, written out as a knowledge base's facts. The network is not
// printed by hand: this walks the DynamicBayesianNetwork a model returns, so a model with another
// state count, another state name or another length needs no edit here.
//
//   dotnet run -c Release -- <document> [slices] [--states k] [--out dir]
//
//   ... tests/data/dbn, 8 sentences, 6 states
//   ... --states 4 --out ../../data/dbn/alt   the second model the checks run
//
// It writes two files into the output folder: facts.kb, the network as facts, and reference.kb,
// what doc-dbn's own engine answers over the same numbers. data/dbn/schema.kb and data/dbn/rules.kb
// are hand-written and shared by every chain, because the vocabulary below does not vary with the
// network - only the rows do.
//
// What makes the walk generic is doc-dbn's own boundary: a 2-TBN plus a per-slice emission matrix,
// which is exactly what IInferenceEngine is handed. Everything model-specific is above that line
// (ContentModel.Train, EmissionLogProbability); below it, a network is a variable template, a
// prior CPT and a transition CPT, and a state's name is read out of the variable rather than
// assumed to be its index.

var document = args.Length > 0
	? args[0]
	: throw new ArgumentException("usage: dbnref <document> [slices] [--states k] [--out dir]");
var slices = 8;
var states = 6;
var outDir = "../../data/dbn";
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
		default:
			slices = int.Parse(args[at], CultureInfo.InvariantCulture);
			break;
	}
}

var text = File.ReadAllText(document);
var all = SentenceReader.FromText(text)
	.Select(s => (IReadOnlyList<string>)s.Words)
	.ToList();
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
var emission = new double[sentences.Count][];
for (var t = 0; t < sentences.Count; t++)
{
	emission[t] = new double[model.StateCount];
	for (var s = 0; s < model.StateCount; s++)
	{
		emission[t][s] = model.EmissionLogProbability(sentences[t], s);
	}
}

var chain = Read(model.ToNetwork(), emission);
var source = new Provenance(Label(outDir), Path.GetFileName(document), all.Count, sentences.Count,
	options);

Directory.CreateDirectory(outDir);
WriteFacts(chain, Path.Combine(outDir, "facts.kb"), source);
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

static void WriteFacts(Chain chain, string path, Provenance source)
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
