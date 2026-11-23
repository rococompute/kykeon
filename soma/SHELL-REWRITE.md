# Shell rewrite on soma-rewrite

The shell and command subsystem is migrating to Soma in tested, committed
slices. C/assembly libraries remain unchanged. Each policy is checked with its
`.exp` properties and assumption audit, then extracted into the production
unikernel. The existing OCaml implementation is preserved only as a test oracle
when a policy moves. Generated OCaml is a compiler product, not source policy.

## In the production image

- `shell_parser.soma`: token/command syntax and command-list/pipeline/control
  parsing; seven local stream/fuel properties.
- `shell_words.soma`: variable/assignment recognition, display/pattern markers,
  quoting, ANSI-C decoding and assignment-value context; thirteen local properties.
- `shell_scan.soma`: nested substitution, tilde-prefix and dollar-expansion scans;
  eight local bounds/progress properties.
- `shell_encode.soma`: complete operand word encoding and marker emission;
  five local output/fuel properties.
- `shell_lexer.soma`: complete lexing, token emission and heredoc collection;
  twelve local cursor/output/slot properties.
- `shell_arith.soma`: complete arithmetic tokenization, parsing/evaluation and
  ordered effect plans; fifteen local stream/digit/effect properties.
- `shell_expand.soma`: complete parameter expansion and ordered effect plans;
  eleven local syntax/matching/default properties.
- `shell_glob.soma`: complete glob policy and prefix/suffix removal; five local
  properties.
- `shell_command.soma`: balanced dispatch for 119 names and 87 typed command
  actions, including git/jj and command-option guards; ten local properties.
  Builtin bodies, filesystem name normalization and execution remain separate
  migration work. 262,647 original-reference comparisons cover selections,
  PATH-query order/failures, arbitrary short bytes and option guards.

The native adapters retain existing shell APIs, shared heredoc slots and effect
boundaries. A standalone offline guest scenario checks these policies together
in the actual image (`sh test/soma-shell.sh`). Host regressions include all 268
existing shell cases plus differential parser, word, scanner and glob suites.

## Remaining OCaml slices

1. Remaining word expansion: command/arithmetic substitution orchestration,
   marker emission, field splitting and pathname expansion. Parameter operators
   and their array/positional handling are in Soma.
2. Execution policies: control flow, pipelines, redirections, functions,
   short-circuiting, errexit and cleanup.
3. Builtin/file-tool policies in shell, cmd, textutil, search, regex, sed, findx
   and stubs, with VFS/process/network effects kept explicit.
4. Reduce remaining OCaml state/effect adapters as the corresponding runtime
   interfaces move into Soma.

## Verification boundary

Current proofs establish the listed local properties. They do not establish
complete shell semantics, all recursion-bound adequacy, POSIX conformance or
correctness of the entire coding agent. Differential tests and guest checks
are behavioral evidence, not substitutes for those proofs. The compiler,
runtime, native machine layer and external agent binaries remain trusted
boundaries at this stage. The objective is to strengthen and compose the
contracts while migrating the remaining policies, before work on C libraries.

## Project-wide ordering

The active objective covers all handwritten production OCaml. Continue by the
largest remaining production portion, excluding generated products and test
oracles. The kernel was selected at 2,403 lines after parameter expansion;
after the kernel image/cleanup checkpoint, `shell.ml` (1,976 lines) is now
larger than `kernel.ml` (1,975 lines), followed by `textutil.ml` (1,011 lines).
Resume shell command/execution policy next, re-ranking after validated slices.
Remaining kernel initialization, lifecycle and syscall work stays in the full
objective. C/assembly remain unchanged.
