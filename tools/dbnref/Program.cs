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
//   ... --report                              one line a sentence, with its state and how sure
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
		"usage: dbnref <document> [slices] [--states k] [--out dir] [--zero t] [--report] [--words]");
var slices = 8;
var states = 6;
var outDir = "../../data/dbn";
var zero = -1;
var report = false;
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
if (report)
{
	Say(chain, all, Path.GetFileName(document));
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
	words ? sentences.Select(s => string.Join(" ", s).Replace("\"", string.Empty)).ToList() : null);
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

static void WriteFacts(Chain chain, string path, Provenance source, IReadOnlyList<string>? words)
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
		if (words != null)
		{
			lines.Add("has-sentence(" + t + ", \"" + words[t] + "\")");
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

// A human-readable ledger of the chain: one line a sentence, with the state the filter settles
// on and how sure it is, so a reader can find a summary bullet and see which slice it is.
static void Say(Chain chain, List<IReadOnlyList<string>> all, string name)
{
	var posteriors = new ForwardFilterEngine().Filter(chain.Network, chain.Emission, chain.Variable);
	Console.WriteLine(name + ": " + chain.States.Count + " states over the first " +
		chain.Emission.Length + " of its " + all.Count + " sentences");
	for (var t = 0; t < chain.Emission.Length; t++)
	{
		var best = 0;
		for (var s = 1; s < chain.States.Count; s++)
		{
			if (posteriors[t][chain.States[s]] > posteriors[t][chain.States[best]])
			{
				best = s;
			}
		}

		Console.WriteLine(t + ".  state " + best + "  p=" +
			N(Math.Round(posteriors[t][chain.States[best]], 4)) + "  " + string.Join(" ", all[t]));
	}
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
