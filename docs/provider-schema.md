# Provider documents: the schema

A service in this program is a file: `services/<name>.grfon`, GRFON text that
`src/services/loader.ms` finds and `src/services/document.ms` reads into the map
`src/services/declared.ms` asks. This page is that file's schema: every level a document may
write, the clauses each level may hold, and what each one becomes.

The tables are not a second description of the reader. `document.ms` holds the same three -
`keys` (each level's clauses), `lists`, and `what` (a line about each level) - and its
`describe()` prints the one below;
`test/document.ms` reads this page back and fails when a row here is not the row the reader
prints, so a clause added to one is a clause added to both. A clause outside its level is refused
rather than left as a field nobody reads:

```
? endpoints: {a: {path: /x; reply: {requrie: {city}}}}
error: a: a reply has no requrie
```

The editor's squiggles read the same print rather than a copy of it: `src/services/describe.ms`
runs `describe()` for `vscode-miniscript`, whose `grfon.js` marks a clause the level does not have
where it is written. It keeps no list of its own, so a clause added here is squiggled there.

## The clauses

| level | what it is | may hold |
| --- | --- | --- |
| `declaration` | the document itself | `auth`, `base`, `endpoints`, `groups`, `keyEnv`, `rules` *, `schema` *, `service` |
| `group` | one entry in `groups:` | `endpoint`, `facts`, `once`, `params`, `provides`, `reply`, `series`, `takes` * |
| `endpoint` | one entry in `endpoints:` | `auth`, `base`, `boolAs`, `key`, `keyEnv`, `method`, `params` *, `path`, `provides` *, `redact` *, `reply`, `use` |
| `auth` | a document's or an endpoint's `auth:` | `scheme`, `secret`, `user` |
| `reply` | an endpoint's `reply:` | `confirm`, `coordinates` *, `each`, `eachMode`, `facts` *, `label`, `once` *, `refuse`, `request` *, `require` *, `series` *, `subject`, `use` |
| `refuse` | a reply's `refuse:` | `is`, `message`, `present`, `when` |
| `subject` | a reply's `subject:` | `from` *, `join`, `kind`, `name` |
| `label` | a reply's `label:` | `also` *, `name` * |
| `series` | one entry in a reply's `series:` | `kind`, `path`, `variables` * |
| `each` | a reply's `each:` written as a map | `as`, `path` |
| `provides` | one entry in an endpoint's `provides:` | `about`, `fact` *, `from`, `request`, `timeout` |
| `param` | one entry in an endpoint's `params:` | `allowNan`, `default`, `doc`, `max`, `min`, `name`, `required`, `type`, `values` |
| `annotation` | the fourth part of a fact line | `at`, `confidence` |
| `span` | an annotation's `at:` written as a map | `or`, `span` |
| `term` | a fact line's subject or value written as a map | `from` *, `kind` |

A clause marked `*` is a list part. GRFON cannot say that one value is a list of one, so the
reader wraps whatever it finds: `redact: api_key` and `redact: {api_key}` resolve to the same
list, and `{api_key;}` is how a document says a list of one on purpose.

## The document

| clause | what it is |
| --- | --- |
| `service` | the name a fact's `#` line carries, and the word a refusal is about |
| `base` | the host every endpoint is asked on, unless the endpoint names its own |
| `keyEnv` | the environment variable this service's key is read from |
| `auth` | who is asking, sent in the `Authorization` header: below |
| `schema` | the predicates this service answers with, in the schema file's form: below |
| `rules` | rules that make those predicates answer a reader's questions, in the rules file's form: below |
| `groups` | fragments an endpoint or a reply names, described below |
| `endpoints` | the request-and-reply pairs the service is asked by; a document has at least one |

`service`, `base`, `keyEnv`, `auth`, `schema` and `rules` are optional, and a declaration whose endpoint names no key and
no variable is asked without one.

### `schema`: the service's own predicates

A service that answers with predicates the domain does not declare can declare them itself, one line
each in `data/schema.kb`'s own form:

```
schema: {
  has-issue-status(text, unique(text));
  has-open-issue(text, text)
}
```

The lines join the session's field types when the services are attached
(`session.adoptServiceSchema`, called by `main.ms`, a notebook's `/online` and any host), so a fact the
service answers is held to its types like a typed one. What matters most is how many values a
predicate takes: `unique(...)` is one value per subject at one moment, so a status read again replaces
the one held and two that differ are a disagreement, while a line without it - `has-open-issue` - is a
list, so a person's fifty open issues are fifty answers rather than one question answered fifty ways.
A predicate no schema declares keeps the older rule: a service's readings of one moment are one value.

The domain's own schema is the reader's and wins: a predicate it already declares keeps its line, and
the first document (by file name) to declare a predicate is the one whose line stands. The lines are
never saved into `schema.kb` by `/save-schema`, and a `/load-schema` keeps them for every predicate the
loaded file does not declare. A line that cannot be held - a name that is not one, a `unique(...)` on a
predicate a rule concludes, a pair the held facts already fill twice - is left out with a warning, and
costs that line rather than the service.

### `rules`: how a reader's question reaches the service's facts

A service's facts are about its own entities - an issue, a person - while a reader asks in their own
terms: "my open issues" is `has-open-issue(session, ?issue)`. A document can bring the rule that
joins the two, in `data/rules.kb`'s own form:

```
rules: {
  has-open-issue(session, ?issue) => and(has-person(session, ?me), has-open-issue(?me, ?issue))
}
```

The rules join the session's rules when the services are attached (`session.adoptServiceRules`,
after the schema, so a rule is held to the service's types too). A rule the session already holds is
not added twice, and one that does not read, or concludes a predicate the schema marks `unique(...)`,
is left out with a warning. They are never saved into `rules.kb` by `/save-rules`, and a
`/load-rules` keeps them beside what the loaded file holds.

### `auth`: credentials in a header

A service that will not take its credentials in the url - Jira's Basic authorization, an API
behind a bearer token - names them in `auth`, at the document or on one endpoint (the endpoint's
wins):

```
auth: {scheme: basic; user: ATLASSIAN_EMAIL; secret: ATLASSIAN_API_TOKEN}
auth: {scheme: bearer; secret: SOME_TOKEN}
```

| clause | what it is |
| --- | --- |
| `scheme` | `basic` (the user and secret, base64 encoded) or `bearer` (the secret alone) |
| `user` | the variable the user name is read from; `basic` only, and required there |
| `secret` | the variable the password, token or key is read from; required |

The values are the names of environment variables, never the credentials: a document is shared,
edited and printed in errors. The header is built when the request goes out and handed to the
transport's `get` as a third argument, so it never appears in the url a result carries. A variable
that holds nothing refuses the request the way a missing key does - `needs a key: set <NAME>` - rather
than sending half a credential.

## Groups

A group is a named fragment, and it holds one or more of `params`, `facts`, `once`, `series`,
`provides`, `reply` and `endpoint`. A reference is read as the kind it stands in for, so
`once: @zone` wants a group holding `once` and is refused by one holding `facts`:

```
groups: {other: {facts: {{has-timezone; ?place; $.timezone}}}}
endpoints: {e: {path: /x; reply: {once: @other}}}
=> e: other holds facts, and a once was expected
```

- `@name` uses the group wherever that kind belongs; a list part may name several, `{@hours; @days}`.
- `{use: @name; ...}` uses the group as an endpoint or a reply and then changes it: the local
  clauses win, wholesale.
- `takes: {a; b}` makes the group a fragment with arguments, written `@name(1, 2)`. A group's
  fragments may carry `<a>` anywhere in their values, and a whole value takes the argument's own
  type. A group with arguments may not use another group.
- A group may not reach itself, directly or through others.

## An endpoint

| clause | what it is |
| --- | --- |
| `path` | the path the request is sent to; required. A `<name>` that names one of the endpoint's parameters is that parameter's value, url-encoded and left out of the query: `/rest/api/3/issue/<key>`. The same works inside another parameter's value - a JQL of `assignee = <account>` - and a `<...>` that names no parameter is left as written |
| `method` | `GET`, the one method the reader sends. Any other word is refused rather than ignored |
| `base` | this endpoint's own host, for a service spread over several |
| `params` | the parameters the endpoint takes, one spec each |
| `provides` | the facts this endpoint can answer, one entry each |
| `reply` | what a reply becomes, below |
| `key` | the parameter a key travels as |
| `keyEnv` | the variable this endpoint's key is read from, after the document's |
| `auth` | this endpoint's own credentials header, in place of the document's |
| `redact` | the parameters whose values are hidden in the url a result carries |
| `boolAs` | how this service spells true and false, e.g. `\1/0` |
| `use` | the group this endpoint starts from |

A parameter spec holds `name` and `type` and may hold `min`, `max` (numbers and coordinates),
`values` (an enum), `default`, `required`, `allowNan` and `doc`. The types are:

| type | what it accepts |
| --- | --- |
| `text` | any string |
| `int` | a whole number, within `min` and `max` when given |
| `number` | any number, within `min` and `max` when given |
| `enum` | one of `values` |
| `bool` | true/false, 1/0, yes/no, on/off |
| `coordinates` | a number or a comma-separated list of them, each within `min` and `max` |
| `csv` | a comma-separated list, given as a string or as a list |
| `date` | `yyyy-mm-dd` |
| `datetime` | `yyyy-mm-ddThh:mm` |

A `provides` entry holds `fact` - the predicate and two terms the endpoint answers, a term that is
a variable being one the reply fills - and may hold `about` (the part the reply is read onto),
`from` (fields the request is filled with, each from one or more held predicates), `request` (the
options the request is sent with) and `timeout` (the seconds it may take).

## A reply

| clause | what it is |
| --- | --- |
| `each` | the list to read: `$`, a path to a list of objects, or `{path; as}` for parallel lists |
| `eachMode` | what those entries are: `object`, `objects` or `array` |
| `refuse` | a service that says no with a 200: `{when; is}` on a field, or `{present}` |
| `require` | the fields without which there is no subject to hang facts on |
| `subject` | the identity facts are read onto: `name`, `from`, and either `kind` (a generated term) or `join` (the service's own, such as `way/5013364`) |
| `request` | the request's own fields, bound for a fact that records what was asked |
| `facts` | one line per fact the reply becomes, below |
| `once` | lines said once about the place rather than per reading, read from the reply's root |
| `series` | tables of readings, one entry per table: `path`, `kind` and, optionally, `variables` |
| `confirm` | which fields make the reply the place the question named |
| `label` | what the reply is known by: `name`, `also` |
| `coordinates` | the fields that hold the place's latitude and longitude, in order |
| `use` | the group this reply starts from |

A `series` entry's `kind` is what one row covers: `instant` (a current reading, one instant), or
`hour`, `minutely`, `day`, `week` or `month` for a table whose `time` list is read that way.

## A fact line

A fact is a list of three parts - predicate, subject, object - or four, the fourth saying when it
holds and how sure it is:

```miniscript
{has-latitude; ?place; $.latitude as number}
{has-precipitation; ?place; $.hourly.precipitation[i];
 {at: {span: {?time; $.hourly.time[i+1]}; or: ?time}; confidence: $.hourly.precipitation_probability[i]}}
```

A side of a fact is one of:

| written | read as |
| --- | --- |
| `?name` | a name the reading bound: the subject, or a field of the request |
| `$.a.b[0]` | a path into the reply, an index allowed at any step |
| `$.a.b[i]`, `$.a.b[i+1]` | the same, indexed by the reading's own position in a series |
| `$.a as number` | the field read as that type; also `as text` and `as moment` |
| `{$.a as number; $.b[1] as number}` | a list of paths: the first the reply carries a value for |
| `{kind: person; from: {$.assignee.accountId}}` | a term generated from those fields, the way a reply's subject is - an entity the reply names beside its subject, such as an issue's assignee. Every reply that names the same account generates the same term |
| anything else | a literal term |

The fourth part, the annotations, holds `at` (a moment, or `{span; or}` for a range) and
`confidence` (a percentage, 0 to 100). Both are optional, and a confidence the reply does not
carry leaves the fact fully confident.

## What the clauses have to mean

The schema above says what a document may write. Three rules say whether what it wrote means
anything, and they are checked once both halves of an endpoint are read - the request it takes and
the reply it makes.

**A reply maps something.** Every reply declares `facts` or `series`. An empty list is still a
declaration, which is how Open-Meteo's `clock` endpoint writes a reply that says only `once`; a
reply that declares neither is refused, because `declared.read` would fail on it the first time it
was used:

```
endpoints: {a: {path: /x; reply: {refuse: {present: error}}}}
=> a: a reply declares facts or series, and this one declares neither
```

**A `provides` fact is one the reply writes.** The predicate of each entry's `fact` is a predicate
the reply's `facts` or `once` lines write, or a `has-<variable>` when the reply has a table: a series
reads every variable it carries, or the ones the request names, so any `has-<variable>` is one it
can write. An endpoint that declares no reply has no reply to check against and is left alone.

```
endpoints: {a: {path: /x; reply: {facts: {{has-x; ?p; $.x}}};
               provides: {{fact: {has-y; ?p; ?v}}}}}
=> a: an endpoint's provides[0] declares has-y, and the reply writes no such fact
```

**A `from` list may end with `term`.** The word `term` is not a predicate: it fills the field with
the subject's own term, the word the question named the place by. The list is tried in order, so a
fact the session holds is sent before the term, and a declaration that needs a name keeps its
predicate first.

```
endpoints: {a: {path: /x; params: {{name: q; type: text}};
               reply: {facts: {{has-x; ?p; $.x}}};
               provides: {{fact: {has-x; ?p; ?v}; from: {q: {has-name; term}}}}}
=> a: an endpoint's provides[0] asks by the place's name when the session holds one, and by its
   own term when it holds none
```

**Every `from` field is a parameter.** A field a capability fills from a fact the session holds is
sent as a request parameter, so the endpoint has to take it. Names are compared the way the request
layer compares them, without underscores, dashes or case, so a `from` of `start_date` matches a
parameter written `start_date` or `start-date`.

```
endpoints: {a: {path: /x; params: {{name: q; type: text}};
               reply: {facts: {{has-x; ?p; $.x}}};
               provides: {{fact: {has-x; ?p; ?v}; from: {city: has-city}}}}}
=> a: an endpoint's provides[0] fills city from a fact, and no parameter is city
```

## What is refused

The reader names the level and the clause it objects to, so a refusal is the sentence to fix:

| document | refused with |
| --- | --- |
| `reply: {requrie: {city}}` | `a reply has no requrie` |
| `subject: {name: p}` | `a reply's subject names nothing to identify it by` |
| `refuse: {when: error}` | `a reply's refuse says when and is, or present` |
| `series: {kind: hour}` | `a reply's series[0] names no path` |
| `series: {path: $.h; kind: munth}` | `a reply's series[0]'s kind is instant, hour, minutely, day, week or month, and this one is munth` |
| `params: {{name: q; typ: text}}` | `an endpoint's params[0] has no typ` |
| `params: {{name: q; type: munber}}` | `an endpoint's params[0] names the type munber, and a type is text, int, number, enum, bool, coordinates, csv, date or datetime` |
| `provides: {about: ?place}` | `an endpoint's provides[0] declares no fact` |
| `facts: {{has-x; ?place}}` | `a fact line is three parts or four, and this one is 2` |
| `facts: {{has-x; ?place; $.x; {at: $.t; confidance: 50}}}` | `a fact line's annotations has no confidance` |
| `method: POST` | `an endpoint's method is GET, and this one is POST` |
| `{method: GET}` with no path | `an endpoint names no path` |

Each one is prefixed with the endpoint it was found in, as in the example at the top, and a file
the loader reads fails on its own, beside its name, rather than stopping the run.

## Where to read more

- [`docs/provider-documents.md`](provider-documents.md) - why the format is what it is, the four
  GRFON rules a document keeps, and the two worked examples.
- [`docs/wiki/08-declaring-a-service.md`](wiki/08-declaring-a-service.md) - a service declared
  from scratch, and the checklist for a new one.
- `src/services/declared.ms` - the reading each clause of a reply turns into, in its own order.
- `src/providers.ms` - what a `provides` entry means to a session asking a question.
