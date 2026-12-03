using System.Globalization;
using DocDbn.Core.Network;
using DocDbn.Core.Sequence;
using DocDbn.Core.Summarization;

// One of doc-dbn's own networks: the content-model HMM, trained on a sample document with the
// settings appsettings.yaml ships, then filtered by its own forward pass. Everything printed here
// is the reference micro-expert's knowledge base has to reproduce from facts:
//
//   dotnet run -c Release -- <document> 8 > dbnref.txt
//   python mkdata.py dbnref.txt
//
// The first argument is the document to train on, the second how many of its sentences to filter.
// The model is trained on all of them and filtered over the first `take`, which is what makes the
// first slice's evidence a real one rather than the whole corpus's.
//
// What it prints, one line each: the state and slice counts, the log mass the filter ends on, the
// log prior, one log transition row a predecessor, and then a slice a line with that slice's
// emission, its forward message and its posterior. The alphas come from HmmMath.Forward over the
// same logs the knowledge base is given, so they are the step to match; the posteriors are
// ContentModel.Filter's own, which is a different path through the same model - a bug in either
// one shows up as the two disagreeing about the same slice.

var path = args.Length > 0
	? args[0]
	: throw new ArgumentException("usage: dbnref <document> [slices]");
// Eight is what data/dbn/ holds: the reference is only comparable to the knowledge base at a
// slice count both were asked for.
var take = args.Length > 1 ? int.Parse(args[1], CultureInfo.InvariantCulture) : 8;

var text = File.ReadAllText(path);
var all = SentenceReader.FromText(text)
	.Select(s => (IReadOnlyList<string>)s.Words)
	.ToList();
var sentences = all.Take(take).ToList();

var options = new ContentModelOptions
{
	States = 6,
	EmIterations = 40,
	RandomRestarts = 4,
	Seed = 1,
	Smoothing = 0.1,
	TopicWeight = 1.0,
	Tolerance = 1e-4,
};

var model = ContentModel.Train(all, options);
var network = model.ToNetwork();
var stateVariable = HiddenChainNetwork.StateVariable;

var prior = network.PriorModel[stateVariable].DistributionGiven(Assignment.Empty);
var transition = new double[model.StateCount][];
for (var from = 0; from < model.StateCount; from++)
{
	var row = network.TransitionModel[stateVariable]
		.DistributionGiven(Assignment.Empty.With(stateVariable, from.ToString(CultureInfo.InvariantCulture)));
	transition[from] = new double[model.StateCount];
	for (var to = 0; to < model.StateCount; to++)
	{
		transition[from][to] = row[to.ToString(CultureInfo.InvariantCulture)];
	}
}

var posteriors = model.Filter(sentences);
var emission = new double[sentences.Count][];
for (var t = 0; t < sentences.Count; t++)
{
	emission[t] = new double[model.StateCount];
	for (var s = 0; s < model.StateCount; s++)
	{
		emission[t][s] = model.EmissionLogProbability(sentences[t], s);
	}
}

// The engine's own forward trellis, from the same numbers the knowledge base is given: the log
// alphas are the step it has to match, where the posteriors are those alphas normalized.
var logInitial = Enumerable.Range(0, model.StateCount)
	.Select(s => Math.Log(prior[s.ToString(CultureInfo.InvariantCulture)]))
	.ToArray();
var logTransition = transition.Select(row => row.Select(x => Math.Log(x)).ToArray()).ToArray();
var (alpha, logZ) = HmmMath.Forward(logInitial, logTransition, emission);

string N(double value) => value.ToString("R", CultureInfo.InvariantCulture);

Console.WriteLine("# doc-dbn content model, " + Path.GetFileName(path));
Console.WriteLine("# trained on all " + all.Count + " sentences: states=" + options.States + " seed=" +
	options.Seed + " em=" + options.EmIterations + " restarts=" + options.RandomRestarts +
	" smoothing=" + options.Smoothing + " topicWeight=" + options.TopicWeight);
Console.WriteLine("# filtered over the first " + sentences.Count + " sentences");
Console.WriteLine("states " + model.StateCount);
Console.WriteLine("slices " + sentences.Count);
Console.WriteLine("logz " + N(logZ));
Console.WriteLine("loginitial " + string.Join(" ", logInitial.Select(N)));
for (var from = 0; from < model.StateCount; from++)
{
	Console.WriteLine("logtransition " + from + " " + string.Join(" ", logTransition[from].Select(N)));
}

for (var t = 0; t < sentences.Count; t++)
{
	var line = "slice " + t + " ";
	line += "emission " + string.Join(" ", emission[t].Select(N)) + " ";
	line += "alpha " + string.Join(" ", alpha[t].Select(N)) + " ";
	line += "posterior " + string.Join(" ", Enumerable.Range(0, model.StateCount)
		.Select(s => N(posteriors[t][s.ToString(CultureInfo.InvariantCulture)])));
	Console.WriteLine(line);
}
