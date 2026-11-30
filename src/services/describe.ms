// describe.ms — the reader's schema on stdout, as its own page prints it: one Markdown row per
// level, the clauses in backticks, a list part marked *. The editor's squiggles read these rows
// (vscode-miniscript/grfon-schema.js), so the clause lists are the reader's rather than a second
// copy of them written in JavaScript.
//
//   miniscript src/services/describe.ms
//   | level | what it is | may hold |
//   | --- | --- | --- |
//   | `declaration` | the document itself | `base`, `endpoints`, `groups`, `keyEnv`, `service` |
//   ...
//
// Nothing imports this file: it is a probe, and the reader it asks is the one beside it.

import "document"

print globals["document"].describe
