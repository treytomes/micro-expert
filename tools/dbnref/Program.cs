using System.Globalization;
using System.Security.Cryptography;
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
//   ... --all                                 every sentence the reader finds, which is the
//                                             walk a drawing over the whole document needs
//   ... --states 4 --out ../../data/dbn/alt   the second model the checks run
//   ... --zero 3                              one sentence's evidence set to nothing
//   ... --report                              three lines a sentence: the state it settles on,
//                                             its words and its posterior; writes nothing
//   ... --report --tree                        ... and the tree under that posterior, which is
//                                             the filter's own step, one slice deep
//   ... --bullets                             a paper's bullets, read from <out>/bullets.kb:
//                                             each with the posterior its sentence settles on
//                                             and the tree under it; writes nothing
//   ... --mermaid                              the belief network as Mermaid: a node a slice,
//                                             with the state the filter settles on, and the
//                                             arrow to the slice after it; writes <out>/chain.mmd
//                                             and the pin beside it
//   ... --svg                                  the same network as <out>/belief.svg, drawn by
//                                             hand rather than by a renderer, its boxes as
//                                             <out>/drawn.kb and the run that wrote them as
//                                             <out>/belief.svg.pin; writes all three
//   ... --svg --check                          draws them again and says whether they are what it
//                                             draws; exits 1 when any differs, or when the pin's
//                                             digest is not the drawing beside it
//   ... --names history,model,inference        the plate's states called these rather than 0..k-1:
//                                             the model keeps its own names, the picture its own
//
// A folder that records a summary - a bullets.kb, which --bullets reads - draws one box a
// bullet rather than a slice, so the drawing is that summary and not the first `slices`
// sentences: the twelve bullets of a paper's REPL summary, a box a bullet.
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

var document = args.Length > 0 && !args[0].StartsWith("--", StringComparison.Ordinal)
	? args[0]
	: throw new ArgumentException(
		"usage: dbnref <document> [slices|--all] [--states k] [--names a,b,c] [--out dir]" +
			" [--zero t] [--report] [--bullets] [--words]");
var slices = 8;
var states = 6;
var outDir = "../../data/dbn";
var zero = -1;
var report = false;
var bullets = false;
var words = false;
var mermaid = false;
var svg = false;
var tree = false;
var check = false;
var every = false;
var names = (IReadOnlyList<string>?)null;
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
		case "--mermaid":
			mermaid = true;
			break;
		case "--svg":
			svg = true;
			break;
		case "--tree":
			tree = true;
			break;
		case "--check":
			check = true;
			break;
		case "--words":
			words = true;
			break;
		case "--all":
			every = true;
			break;
		case "--names":
			names = args[++at].Split(',');
			break;
		default:
			slices = int.Parse(args[at], CultureInfo.InvariantCulture);
			break;
	}
}

if (check && !svg && !mermaid)
{
	throw new ArgumentException("--check compares the drawing --svg writes or the one --mermaid" +
		" prints, and neither is asked for");
}

// The twelve bullets are facts in a paper's bullets.kb, so the mode reads a summary rather than
// choosing one. A chain without one has none, and --bullets refuses before the document is read
// rather than printing another chain's bullets over this one.
Summary? summary = null;
if (bullets)
{
	var recorded = Summarize(Path.Combine(outDir, "bullets.kb"));
	if (recorded.Document != Path.GetFileName(document))
	{
		throw new ArgumentException(
			"--bullets prints the bullets " + Path.Combine(outDir, "bullets.kb") + " records for " +
				recorded.Document + ", and this is " + Path.GetFileName(document));
	}

	summary = recorded;
}

// The document is read by the reader doc-dbn itself selects, so a paper's .html is extracted by
// its own HtmlTextExtractor rather than by a regex here, and a .md is plain text.
var text = DocumentReaders.SelectFor(document).ReadAsync(document).GetAwaiter().GetResult().Text;
var read = SentenceReader.FromText(text);
var all = read.Select(s => (IReadOnlyList<string>)s.Words).ToList();
// --all is every sentence the reader found, so a drawing's own walk can be written out
// without a count that has to match the checkout.
if (every)
{
	slices = all.Count;
}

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
	Say(Read(model.ToNetwork(), Emissions(model, all)), all, SentenceFacts(all),
		read.Select(s => s.Text).ToList(), Path.GetFileName(document), summary!.Slices, false);
	return;
}

// A folder that records a summary draws one box a bullet rather than a slice: the chain is
// filtered over the whole document and the bullets are the slices drawn, so the paper's drawing
// is its summary. One without a summary draws the `slices` sentences the run filtered over.
var chain = Read(model.ToNetwork(), Emissions(model, sentences));
IReadOnlyList<int> order = Enumerable.Range(0, chain.Emission.Length).ToList();
var summaryPath = Path.Combine(outDir, "bullets.kb");
if ((mermaid || svg) && File.Exists(summaryPath))
{
	summary = Summarize(summaryPath);
	if (summary.Document != Path.GetFileName(document))
	{
		throw new ArgumentException("--mermaid and --svg draw the bullets " + summaryPath +
			" records for " + summary.Document + ", and this is " + Path.GetFileName(document));
	}

	chain = Read(model.ToNetwork(), Emissions(model, all));
	order = summary.Slices;
}

// doc-dbn names its states "0".."k-1", and the plate is the one place that reads the name, so
// --names trades the indexes for words in the picture without touching the model the facts are
// written from: has-log-transition-to-3 stays that, whatever the circle beside it is called.
if (names != null)
{
	if (names.Count != chain.States.Count)
	{
		throw new ArgumentException("--names gives " + names.Count + " names for " +
			chain.States.Count + " states");
	}

	chain = chain with { Names = names };
}

if (mermaid)
{
	var path = Path.Combine(outDir, "chain.mmd");
	var lines = Mermaid(chain, model, all, order);
	var pin = Path.Combine(outDir, "chain.mmd.pin");
	var record = Pin(new Recipe(Label(outDir), "chain.mmd", document, sentences.Count,
		order.Count, chain.States.Count, names), lines);
	if (check)
	{
		if (!(Same(path, lines, "--mermaid") & Same(pin, record, "--mermaid") & Pinned(pin)))
		{
			Environment.ExitCode = 1;
			return;
		}

		Console.WriteLine(path + " is what --mermaid draws, and " + pin + " is that run");
		return;
	}

	Directory.CreateDirectory(outDir);
	Write(path, lines);
	Write(pin, record);
	Console.WriteLine(path);
	Console.WriteLine(pin);
	return;
}

if (svg)
{
	var belief = Path.Combine(outDir, "belief.svg");
	var boxes = Path.Combine(outDir, "drawn.kb");
	var pin = Path.Combine(outDir, "belief.svg.pin");
	var drawing = Svg(chain, model, all, order, Label(outDir));
	var record = Pin(new Recipe(Label(outDir), "belief.svg", document, sentences.Count,
		order.Count, chain.States.Count, names), drawing.Svg);
	if (check)
	{
		// Every file, and every comparison made: a run says which one is stale rather than only
		// that something is, and the pin says whether the picture was drawn or edited after.
		if (!(Same(belief, drawing.Svg, "--svg") & Same(boxes, drawing.Boxes, "--svg") &
			Same(pin, record, "--svg") & Pinned(pin)))
		{
			Environment.ExitCode = 1;
			return;
		}

		Console.WriteLine(belief + " and " + boxes + " are what --svg draws, and " + pin +
			" is that run");
		return;
	}

	Directory.CreateDirectory(outDir);
	Write(belief, drawing.Svg);
	Write(boxes, drawing.Boxes);
	Write(pin, record);
	Console.WriteLine(belief);
	Console.WriteLine(boxes);
	Console.WriteLine(pin);
	return;
}

if (report)
{
	Say(chain, all, SentenceFacts(sentences), null, Path.GetFileName(document), null, tree);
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

// The twelve bullets a paper's REPL printed, as facts of its own: the document they summarize,
// and the slice each falls on. A folder without one has no summary, so --bullets asks for it
// rather than printing another chain's bullets over this one.
static Summary Summarize(string path)
{
	if (!File.Exists(path))
	{
		throw new ArgumentException("--bullets reads " + path + ", and no run has written it;" +
			" pass --out with the folder that holds one");
	}

	const string documentPrefix = "has-summary-document(\"";
	var document = string.Empty;
	var slices = new List<int>();
	foreach (var line in File.ReadAllLines(path))
	{
		var fact = line.Trim();
		if (fact.StartsWith(documentPrefix, StringComparison.Ordinal))
		{
			document = fact[documentPrefix.Length..^2];
		}
		else if (fact.StartsWith("has-summary-bullet(", StringComparison.Ordinal))
		{
			slices.Add(int.Parse(fact["has-summary-bullet(".Length..^1], CultureInfo.InvariantCulture));
		}
	}

	if (document.Length == 0 || slices.Count == 0)
	{
		throw new ArgumentException("--bullets reads " + path + ", and it has no summary in it");
	}

	return new Summary(document, slices);
}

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

// What a chain was filtered over, said the same way whether it is the whole document or a
// prefix of it: --all is the one case where the two counts are the same number.
static string Filtered(Provenance source) => source.Slices == source.Sentences
	? "over all " + source.Sentences + " of its sentences."
	: "over the first " + source.Slices + " of its " + source.Sentences + " sentences.";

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
		"// smoothing 0.1, topicWeight 1; filtered " + Filtered(source),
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

// A human-readable ledger of the chain: one line a sentence, with the state the filter settles
// on and how sure it is, so a reader can find a summary bullet and see which slice it is.
// The report, one block a slice: the words, read back out of the sentence's fact rather than out
// of the document a second time, the state the filter settles on with its posterior to four places,
// and, with --tree, the step that posterior stood on. The step is the filter's own tree, one slice
// deep: the posterior, its row's alpha, the facts the alpha reads and the cells it moved through,
// then the slice before as facts - whose own step is the block above, so the whole derivation is
// read by reading the blocks in order rather than printed again under every slice. A bullet's
// block keeps its tree because a summary is read by following it, so `bullets` prints one whether
// --tree is asked for or not.
static void Say(Chain chain, IReadOnlyList<IReadOnlyList<string>> all,
	IReadOnlyList<string> sentences, IReadOnlyList<string>? texts, string name,
	IReadOnlyList<int>? bullets, bool tree)
{
	var states = chain.States.Count;
	var verbose = tree || bullets != null;
	var order = bullets ?? Enumerable.Range(0, chain.Emission.Length).ToList();
	var posteriors = new ForwardFilterEngine().Filter(chain.Network, chain.Emission, chain.Variable);
	var alphas = Alphas(chain);
	Console.WriteLine(name + ": " + states + " states over " +
		(bullets == null ? "the first " + order.Count : order.Count + " bullets") +
		" of its " + all.Count + " sentences");
	for (var at = 0; at < order.Count; at++)
	{
		var t = order[at];
		var best = Best(chain, posteriors, t);
		var p = posteriors[t][chain.States[best]];
		Console.WriteLine();
		Console.WriteLine((at + 1) + ".  " + (bullets == null ? "" : "sentence " + t + "  ") +
			"state " + best + "  p=" + N(Math.Round(p, 4)));
		Console.WriteLine("    " + (texts == null ? Sentence(sentences[t]) : texts[t]));
		Console.WriteLine("    has-posterior(" + Row(t, best) + ", " + N(Math.Round(p, 4)) + ")");
		if (!verbose)
		{
			continue;
		}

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

// The state the filter settles on at a slice: the one whose posterior is largest there.
static int Best(Chain chain, IReadOnlyList<CategoricalDistribution> posteriors, int t)
{
	var best = 0;
	for (var s = 1; s < chain.States.Count; s++)
	{
		if (posteriors[t][chain.States[s]] > posteriors[t][chain.States[best]])
		{
			best = s;
		}
	}

	return best;
}

// A sentence's first words, so a node says what its slice is about as well as which index it is.
static string Opening(IReadOnlyList<string> sentence)
{
	const int count = 6;
	var words = sentence.Take(count);
	return string.Join(" ", words) + (sentence.Count > count ? "..." : string.Empty);
}

// What a state believes: its most probable words, which doc-dbn's TopWords is the name for.
static string Beliefs(ContentModel model, int state) =>
	string.Join(" ", model.TopWords(state, 6));

// The states the drawn slices settle on, in state order: the legend below a drawing says what
// each one believes once, rather than under every box that settled on it. Only `order` is read,
// since a state the chain settles on outside the drawing has no box to be the legend for.
static List<int> Settled(Chain chain, IReadOnlyList<CategoricalDistribution> posteriors,
	IReadOnlyList<int> order)
{
	var seen = new bool[chain.States.Count];
	for (var at = 0; at < order.Count; at++)
	{
		seen[Best(chain, posteriors, order[at])] = true;
	}

	var states = new List<int>();
	for (var s = 0; s < seen.Length; s++)
	{
		if (seen[s])
		{
			states.Add(s);
		}
	}

	return states;
}

// A label is XML or Mermaid text, so the characters either reads as markup are spelled out.
static string Escaped(string text) => text.Replace("&", "&amp;").Replace("<", "&lt;")
	.Replace(">", "&gt;").Replace("\"", "'");

// The belief network a chain is, as Mermaid: a node a slice in `order`, with the sentence's
// opening words and the state the filter settles on with its posterior, and the arrow to the
// slice after it; and a node a state the chain settles on under `subgraph believes`, with the
// words it believes. It is the walk Read makes, printed to the console or written beside the
// plate, so a chain of another length or another state count draws this way too.
static List<string> Mermaid(Chain chain, ContentModel model,
	IReadOnlyList<IReadOnlyList<string>> sentences, IReadOnlyList<int> order)
{
	var posteriors = new ForwardFilterEngine().Filter(chain.Network, chain.Emission, chain.Variable);
	var lines = new List<string> { "flowchart LR" };
	for (var at = 0; at < order.Count; at++)
	{
		var t = order[at];
		var best = Best(chain, posteriors, t);
		var p = Math.Round(posteriors[t][chain.States[best]], 4);
		lines.Add("    s" + at + "[\"" + (at + 1) + ". " + Escaped(Opening(sentences[t])) +
			"<br/>state " + Escaped(chain.Names[best]) + ", p=" + N(p) + "\"]");
		if (at > 0)
		{
			lines.Add("    s" + (at - 1) + " --> s" + at);
		}
	}

	// One node a state the drawn slices settle on, so a state's words are said once rather than
	// under every slice that settled there.
	var settled = Settled(chain, posteriors, order);
	if (settled.Count > 0)
	{
		lines.Add("    subgraph believes[\"state beliefs\"]");
		foreach (var state in settled)
		{
			lines.Add("        b" + state + "[\"state " + Escaped(chain.Names[state]) + ": " +
				Escaped(Beliefs(model, state)) + "\"]");
		}

		lines.Add("    end");
	}

	// The 2-TBN: a node a state, an arrow a transition cell with the probability it carries, and
	// a state's own cell its loop. It is what the chain's arrows are one step of.
	if (chain.States.Count > 1)
	{
		lines.Add("    subgraph cells[\"P(state t | state t-1)\"]");
		for (var s = 0; s < chain.States.Count; s++)
		{
			lines.Add("        t" + s + "((\"" + Escaped(chain.Names[s]) + "\"))");
		}

		lines.Add("    end");
		for (var from = 0; from < chain.States.Count; from++)
		{
			for (var to = 0; to < chain.States.Count; to++)
			{
				lines.Add("    t" + from + " -->|\"" + Escaped(Cell(chain.LogTransition[from][to])) +
					"\"| t" + to);
			}
		}
	}

	return lines;
}

// The same network as SVG, one box a slice in `order` with the sentence's opening words, its
// settled state and posterior, and an arrow between: written by this tool rather than by a
// renderer, so nothing but a text editor is needed to read it. The words each settled state
// believes are a line below the chain, once a state, rather than in every box that settled there;
// the boxes themselves come back as facts, for a check that reads them rather than the picture.
static Drawing Svg(Chain chain, ContentModel model,
	IReadOnlyList<IReadOnlyList<string>> sentences, IReadOnlyList<int> order, string label)
{
	var posteriors = new ForwardFilterEngine().Filter(chain.Network, chain.Emission, chain.Variable);
	// The chain keeps its 600 and its arrows; the 2-TBN gets a square to itself on the right,
	// where the drawing has the room: the cells every slice multiplies through are the one part
	// of the network the chain down the page never shows.
	const int top = 24;
	const int row = 78;
	const int box = 58;
	var (_, plate) = PlateSize(chain);
	var width = 660 + plate;
	var settled = Settled(chain, posteriors, order);
	var last = top + row * (order.Count - 1) + box;
	var legend = last + 26;
	var height = legend + 18 * (settled.Count - 1) + 12;
	var cells = chain.States.Count > 1;
	if (cells)
	{
		height = Math.Max(height, top + plate + top);
	}

	var plateTop = Math.Max(top, (height - plate) / 2);
	var lines = new List<string>
	{
		"<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"" + width + "\" height=\"" + height +
			"\" viewBox=\"0 0 " + width + " " + height + "\">",
		"  <defs><marker id=\"arrow\" markerWidth=\"10\" markerHeight=\"7\" refX=\"9\"" +
			" refY=\"3.5\" orient=\"auto\"><path d=\"M0,0 L10,3.5 L0,7 z\" fill=\"#333\"/><" +
			"/marker><marker id=\"arrow-plate\" markerWidth=\"8\" markerHeight=\"6\"" +
			" refX=\"7\" refY=\"3\" orient=\"auto\"><path d=\"M0,0 L8,3 L0,6 z\"" +
			" fill=\"#333\"/></marker></defs>",
	};

	for (var at = 0; at < order.Count; at++)
	{
		var t = order[at];
		var best = Best(chain, posteriors, t);
		var p = Math.Round(posteriors[t][chain.States[best]], 4);
		var y = top + at * row;
		if (at > 0)
		{
			lines.Add("  <line x1=\"320\" y1=\"" + (y - 20) + "\" x2=\"320\" y2=\"" + (y - 2) +
				"\" stroke=\"#333\" marker-end=\"url(#arrow)\"/>");
		}

		lines.Add("  <rect x=\"20\" y=\"" + y + "\" width=\"600\" height=\"" + box + "\" rx=\"6\"" +
			" fill=\"#fff\" stroke=\"#333\"/>");
		lines.Add("  <text x=\"34\" y=\"" + (y + 22) + "\" font-family=\"sans-serif\"" +
			" font-size=\"13\">" + (at + 1) + ".  " + Escaped(Opening(sentences[t])) + "</text>");
		lines.Add("  <text x=\"34\" y=\"" + (y + 42) + "\" font-family=\"sans-serif\"" +
			" font-size=\"13\">state " + Escaped(chain.Names[best]) + ", p=" + N(p) +
			"</text>");
	}

	for (var s = 0; s < settled.Count; s++)
	{
		lines.Add("  <text x=\"34\" y=\"" + (legend + 18 * s) + "\" font-family=\"sans-serif\"" +
			" font-size=\"13\">state " + Escaped(chain.Names[settled[s]]) + ": " +
			Escaped(Beliefs(model, settled[s])) +
			"</text>");
	}

	if (cells)
	{
		lines.AddRange(Plate(chain, plateTop));
	}

	lines.Add("</svg>");
	return new Drawing(lines, Drawn(chain, posteriors, order, label));
}

// A state's circle is as wide as the name it carries, with room either side of the letters.
static double NodeWidth(string name)
{
	return Math.Max(15, name.Length * 3.4 + 7);
}

// How close a number may come to an arc or a circle: two pixels at this size is a hairline, so a
// plate that draws one closer is a layout to fix rather than a picture to hand over.
const double Clearance = 2;

// The row's step and the plate's side: a circle twice the widest name plus the 70 pixels a loop's
// number needs beside it, and a square that holds that row, the widest arc over it and the
// numbers either side - 480 when the names are short enough for it to be the same as before.
static (double Step, int Side) PlateSize(Chain chain)
{
	var widest = 15.0;
	foreach (var name in chain.Names)
	{
		widest = Math.Max(widest, NodeWidth(name));
	}

	var step = 2 * widest + 70;
	var side = Math.Max(480, step * (chain.States.Count - 1) + 2 * widest + 150);
	return (step, (int)side);
}

// The 2-TBN beside the chain: the states in a row, a cell for every ordered pair of them, and a
// state's own cell the loop at its side. A cell that goes to a later state arches over the row and
// one that goes to an earlier state arches under it, so the two directions of a pair are an arc
// each side of the row; the arcs nest rather than cross, and each number sits on its own arc's
// apex, the one place in a nest no other arc reaches. That is what makes sixteen numbers legible
// on one plate, and what the ring it replaced could not do: there every arc had to bow out to a
// slot and the bows crossed each other and the nodes' own loops. A node and the step between
// two of them follow the names they carry, so a model whose states are words draws the same way.
static List<string> Plate(Chain chain, int top)
{
	var (step, plate) = PlateSize(chain);
	var centre = 660 + plate / 2;
	var states = chain.States.Count;
	var middle = top + plate / 2;
	var nodes = new double[states];
	var xs = new double[states];
	for (var s = 0; s < states; s++)
	{
		nodes[s] = NodeWidth(chain.Names[s]);
		xs[s] = centre + (s - (states - 1) / 2.0) * step;
	}

	// What the audit below measures: every arc as the curve it is drawn from, and every number
	// with the text it carries.
	var arcs = new List<double[]>();
	var numbers = new List<(double X, double Y, string Text)>();

	var lines = new List<string>
	{
		"  <text x=\"" + centre + "\" y=\"" + (top + 14) + "\" text-anchor=\"middle\"" +
			" font-family=\"sans-serif\" font-size=\"12\">the 2-TBN: P(state t | state t-1)</text>",
	};

	for (var from = 0; from < states; from++)
	{
		for (var to = 0; to < states; to++)
		{
			if (from == to) continue;
			var above = to > from;
			var apex = middle + (above ? -1 : 1) * Math.Abs(to - from) * step / 2;
			// The arc leaves and lands on the side it travels on - top-right to top-left over the
			// row, bottom-left to bottom-right under it - and the farther it reaches the further
			// round the node it lands, so cells arriving from one side are arrowheads side by side
			// rather than one on top of another.
			var reach = Math.Abs(to - from);
			var across = 0.42 + 0.16 * (reach - 1);
			var down = Math.Sqrt(1 - across * across);
			var sx = xs[from] + (above ? 1 : -1) * nodes[from] * across;
			var sy = middle + (above ? -1 : 1) * nodes[from] * down;
			var ex = xs[to] + (above ? -1 : 1) * nodes[to] * across;
			var ey = middle + (above ? -1 : 1) * nodes[to] * down;
			var midX = (xs[from] + xs[to]) / 2;
			// A quadratic through its apex, whose ends sit on the two nodes' circles.
			var (cx, cy) = (2 * midX - (sx + ex) / 2, 2 * apex - (sy + ey) / 2);
			arcs.Add([sx, sy, cx, cy, ex, ey]);
			lines.Add("  <path d=\"M" + At(sx) + "," + At(sy) + " Q" + At(cx) + "," + At(cy) +
				" " + At(ex) + "," + At(ey) +
				"\" fill=\"none\" stroke=\"#333\" marker-end=\"url(#arrow-plate)\"/>");
			// The number sits between its arc and the row rather than outside the arc, where the
			// wider arc from the same state crosses the box a number needs.
			var cell = (X: midX, Y: above ? apex + 20 : apex - 18,
				Text: Cell(chain.LogTransition[from][to]));
			numbers.Add(cell);
			lines.Add("  <text x=\"" + At(cell.X) + "\" y=\"" + At(cell.Y) +
				"\" text-anchor=\"middle\" font-family=\"sans-serif\" font-size=\"11\">" +
				Escaped(cell.Text) + "</text>");
		}
	}

	for (var s = 0; s < states; s++)
	{
		lines.Add("  <circle cx=\"" + At(xs[s]) + "\" cy=\"" + At(middle) + "\" r=\"" +
			At(nodes[s]) + "\" fill=\"#fff\" stroke=\"#333\"/>");
		lines.Add("  <text x=\"" + At(xs[s]) + "\" y=\"" + At(middle + 4) +
			"\" text-anchor=\"middle\" font-family=\"sans-serif\" font-size=\"12\">" +
			Escaped(chain.Names[s]) + "</text>");
	}

	// A state's own cell is a petal out of its left side and back into it, with the arrow landing
	// where it started and the number beside it: the row's own line between two nodes is empty,
	// since every other cell arches over or under it.
	for (var s = 0; s < states; s++)
	{
		var r = nodes[s];
		var sx = xs[s] - r * 0.87;
		var ex = sx;
		var apex = xs[s] - 0.935 * r - 12;
		arcs.Add([sx, middle + r * 0.5, xs[s] - r - 24, middle, ex, middle - r * 0.5]);
		lines.Add("  <path d=\"M" + At(sx) + "," + At(middle + r * 0.5) + " Q" + At(xs[s] - r - 24) +
			"," + At(middle) + " " + At(ex) + "," + At(middle - r * 0.5) +
			"\" fill=\"none\" stroke=\"#333\" marker-end=\"url(#arrow-plate)\"/>");
		var loop = (X: apex - 24, Y: middle + 4, Text: Cell(chain.LogTransition[s][s]));
		numbers.Add(loop);
		lines.Add("  <text x=\"" + At(loop.X) + "\" y=\"" + At(loop.Y) +
			"\" text-anchor=\"middle\" font-family=\"sans-serif\" font-size=\"11\">" +
			Escaped(loop.Text) + "</text>");
	}

	// The plate is arithmetic rather than a picture someone typed, so a number the layout crowds is
	// a bug here: the drawing fails instead of writing a file nobody can read, which is what
	// --svg --check needs it to do rather than hold a crowded file steady.
	foreach (var (x, y, text) in numbers)
	{
		var half = 3.1 * text.Length + 1;
		var gap = double.MaxValue;
		foreach (var arc in arcs)
		{
			gap = Math.Min(gap, Gap(x, y, half, arc));
		}

		for (var s = 0; s < states; s++)
		{
			var dx = Math.Max(Math.Max(xs[s] - (x + half), 0), (x - half) - xs[s]);
			var dy = Math.Max(Math.Max(middle - (y + 2), 0), (y - 9) - middle);
			gap = Math.Min(gap, Math.Sqrt(dx * dx + dy * dy) - nodes[s]);
		}

		if (gap < Clearance)
		{
			throw new InvalidOperationException("the plate's number " + text + " is " +
				N(Math.Round(gap, 1)) + " pixels from an arc or a state's circle, and needs " +
				N(Clearance) + ": the layout that drew it crowds it");
		}
	}

	// And a state's name has to fit the circle it was sized for.
	for (var s = 0; s < states; s++)
	{
		if (3.3 * chain.Names[s].Length + 2 > nodes[s])
		{
			throw new InvalidOperationException("the plate draws the state \"" + chain.Names[s] +
				"\" wider than the circle under it");
		}
	}

	return lines;
}

// A coordinate, to a tenth: the plate's geometry is computed rather than typed, and a whole number
// still says so, the way a number's text does everywhere in these files.
static string At(double value) => N(Math.Round(value, 1));

// The closest a number's box comes to one arc, whose curve is sampled: a plate is a few dozen of
// them and a drawing runs once, so a closed form would buy nothing this cannot.
static double Gap(double x, double y, double half, double[] arc)
{
	var best = double.MaxValue;
	for (var step = 0; step <= 200; step++)
	{
		var t = step / 200.0;
		var u = 1 - t;
		var px = u * u * arc[0] + 2 * u * t * arc[2] + t * t * arc[4];
		var py = u * u * arc[1] + 2 * u * t * arc[3] + t * t * arc[5];
		var dx = Math.Max(Math.Max(x - half - px, 0), px - (x + half));
		var dy = Math.Max(Math.Max(y - 9 - py, 0), py - (y + 2));
		best = Math.Min(best, Math.Sqrt(dx * dx + dy * dy));
	}

	return best;
}

// A cell's probability, to three places, and "small" where three places would say zero it is not.
static string Cell(double log)
{
	var probability = Math.Exp(log);
	return probability < 0.0005
		? "<0.001"
		: probability.ToString("0.000", CultureInfo.InvariantCulture);
}

// The boxes the picture drew, as facts: the box's number, the sentence it is, the state it settles
// on and the posterior it prints, to the four places it prints it. A picture is not something a
// knowledge base can read, so this is the drawing's own account of itself: a folder whose facts.kb
// filters over the same slices can hold a box to the posterior data/dbn/rules.kb derives for that
// sentence, which is what test/dbn.ms does for data/dbn/legend - --svg --check only fails a file
// that differs from the file it would write again.
static List<string> Drawn(Chain chain, IReadOnlyList<CategoricalDistribution> posteriors,
	IReadOnlyList<int> order, string label)
{
	var lines = new List<string>
	{
		"// " + label + "/drawn.kb — the boxes " + label + "/belief.svg drew, as facts.",
		"//",
		"// One box a drawn slice, in the order the drawing puts them: the box's number, the sentence",
		"// it is - the chain's own index, which is what facts.kb's at-slice says for that slice - the",
		"// state the box settles on and the posterior it prints, to the four places it prints it.",
		"//",
		"// Written by tools/dbnref/Program.cs --svg, by the walk that writes belief.svg beside it.",
		"",
	};

	for (var at = 0; at < order.Count; at++)
	{
		var t = order[at];
		var best = Best(chain, posteriors, t);
		var p = Math.Round(posteriors[t][chain.States[best]], 4);
		var box = "box-" + (at + 1);
		lines.Add("// box " + (at + 1) + ", slice " + t);
		lines.Add("has-drawn-box(" + box + ", " + (at + 1) + ")");
		lines.Add("has-drawn-sentence(" + box + ", " + t + ")");
		lines.Add("has-drawn-state(" + box + ", " + best + ")");
		lines.Add("has-drawn-posterior(" + box + ", " + N(p) + ")");
		lines.Add("");
	}

	return lines;
}

// Whether a drawing on disk is the one this run made, and which one is not - --check compares two
// files and a run says which is stale rather than only that something is. The line endings are
// normalised rather than compared, because this tool writes CRLF and a checkout elsewhere may
// hand it the same file with LF: a drawing that is right in every other way is not stale for that.
static bool Same(string path, List<string> lines, string said)
{
	if ((File.Exists(path) ? File.ReadAllText(path) : string.Empty).Replace("\r\n", "\n") ==
		Content(lines))
	{
		return true;
	}

	Console.Error.WriteLine(path + " is not what " + said + " draws");
	return false;
}

// The text of one of these files with its line endings normalised: the tool writes CRLF and a
// checkout elsewhere may hand the same drawing back with LF, so the comparison and the digest below
// read one form of it rather than two.
static string Content(List<string> lines) => string.Join("\n", lines) + "\n";

// A file's digest, lower-case hex, over that normalised text: a drawing that arrives with CRLF and
// one that arrives with LF are the same drawing, and a pin is not stale for a checkout's sake. What
// it does catch is a byte no run wrote.
static string Digest(string text) =>
	Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(text.Replace("\r\n", "\n"))))
		.ToLowerInvariant();

// The pin beside a drawing: the run that wrote it, as facts - the document it was filtered from and
// that document's digest, the sentences it read and the boxes it drew, the states and the names it
// drew them under, and the digest of the file itself. --check redraws and compares, which holds a
// drawing to this code; the pin holds it to a run, so a drawing that changed while its pin did not
// is an edit and not a regeneration, and a pin that changed over an unchanged recipe is
// the same run over a different document.
static List<string> Pin(Recipe recipe, List<string> drawn)
{
	var lines = new List<string>
	{
		"// " + recipe.Label + "/" + recipe.Pin + " — the run that wrote it, as facts of its own.",
		"//",
		"// The document the chain was filtered from and that document's own digest, the sentences",
		"// read and the boxes drawn, the states and the names they were drawn under, and the digest",
		"// of the file. A comment beside a drawing says what a run says; these lines are what a check",
		"// can compare.",
		"//",
		"// Written by tools/dbnref/Program.cs, in the run that writes " + recipe.Pin + ".",
		"",
		"has-pin-file(\"" + recipe.Pin + "\")",
		"has-pin-document(\"" + Path.GetFileName(recipe.Document) + "\")",
		"has-pin-document-digest(\"" + Digest(File.ReadAllText(recipe.Document)) + "\")",
		"has-pin-sentences(" + recipe.Sentences + ")",
		"has-pin-boxes(" + recipe.Boxes + ")",
		"has-pin-states(" + recipe.States + ")",
	};

	if (recipe.Names != null)
	{
		lines.Add("has-pin-names(\"" + string.Join(",", recipe.Names) + "\")");
	}

	lines.Add("has-pin-drawn-digest(\"" + Digest(Content(drawn)) + "\")");
	return lines;
}

// Whether the drawing beside a pin is still the one the pin records. The digest is read out of the
// pin on disk rather than out of this run, so the comparison is with what the file says: redrawing
// holds the picture to the code, and this is what tells a picture that was never drawn this way
// from one that was drawn and then edited.
static bool Pinned(string path)
{
	const string filePrefix = "has-pin-file(\"";
	const string digestPrefix = "has-pin-drawn-digest(\"";
	var file = string.Empty;
	var digest = string.Empty;
	foreach (var line in File.Exists(path) ? File.ReadAllLines(path) : [])
	{
		var fact = line.Trim();
		if (fact.StartsWith(filePrefix, StringComparison.Ordinal))
		{
			file = fact[filePrefix.Length..^2];
		}
		else if (fact.StartsWith(digestPrefix, StringComparison.Ordinal))
		{
			digest = fact[digestPrefix.Length..^2];
		}
	}

	var drawing = Path.Combine(Path.GetDirectoryName(path) ?? string.Empty, file);
	if (file.Length > 0 && digest.Length > 0 && File.Exists(drawing) &&
		Digest(File.ReadAllText(drawing)) == digest)
	{
		return true;
	}

	Console.Error.WriteLine(path + " does not record the drawing beside it");
	return false;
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

internal sealed record Summary(string Document, IReadOnlyList<int> Slices);

internal sealed record Recipe(string Label, string Pin, string Document, int Sentences, int Boxes,
	int States, IReadOnlyList<string>? Names);

internal sealed record Drawing(List<string> Svg, List<string> Boxes);

internal sealed record Chain(
	DynamicBayesianNetwork Network,
	string Variable,
	IReadOnlyList<string> States,
	string[] Suffixes,
	double[] LogInitial,
	double[][] LogTransition,
	double[][] Emission)
{
	// The names the plate draws: the states' own, unless --names put words where doc-dbn puts
	// indexes. Nothing else reads this - the filter and the facts key on States.
	public IReadOnlyList<string> Names { get; init; } = States;
}
