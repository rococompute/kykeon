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
- `shell_fields.soma`: runtime marker scanning/emission, quoted/unquoted value
  encoding, tilde defaults, substitution newline trimming, quoted-at handling,
  field splitting and pathname traversal. Explicit continuation states retain
  unbounded scanning, DFS result order, repeated existence/directory lookups,
  hidden-name rules and directory-only filtering. Eighteen local properties
  include a general strict-input-progress contract for every marked-word step.
  180,934 original-reference comparisons cover values, flags, ordered effects,
  async environment changes, injected faults, malformed markers, all short
  byte strings and large words. A shared primitive executor is used by host
  tests and production. Actual nested shell execution, arithmetic invocation
  and VFS handles remain native boundaries. These contracts do not prove
  complete word-expansion or filesystem correctness.
- `shell_output.soma`: complete printf directive/argument/padding/repetition
  policy, echo/printf escape rules and option-bundle parsing. Fifteen local
  properties cover stop/empty/default behavior, negative string precision,
  padding and retaining the first bundled flag. 432,047 original-reference
  comparisons check bytes, output, diagnostics, conversion-call order and
  exceptions, including dynamic widths/precision, signed words, floating values,
  truncated directives, 1 MiB inputs and 50,000 format repetitions. Explicit
  iteration states add no limit or prebuilt recursive action chain. Native
  numeric conversion/rendering and string allocation remain pure intrinsics;
  allocation retains the original runtime bounds/errors. Current behavior is
  preserved, including signed `%u`, negative-width alignment and `%b` stop
  behavior. These contracts do not prove complete printf conformance or runtime
  correctness.

`shell_execution.soma` now owns lists, conditional lists/scopes, pipelines,
status/pipefail/errexit, all command AST dispatch, command-error, While/For,
case-arm and function-registration decisions. Forty-nine local properties and
77,781 original-reference comparisons retain
complete state/effects and async phases, including direct promise identity
and mapped final-stage errors. Loop cases check the original 100,001-iteration
guard, last status, depth propagation and consumable input identity/cleanup,
including cancellation. Case patterns expand serially within an arm, while
later arms stay lazy; function replacement retains body/suffix identity.
Redirections, expansion, simple-command internals, channels/storage and Lwt
remain native boundaries.

`shell_redirection.soma` owns left-to-right token scanning, sink/input/alias
selection and ordered file-buffer plans. Fifteen local properties and 23,461
reference checks preserve descriptor parsing, malformed tokens, heredoc slot
identity, first-file append flags, shared buffers and expansion fault phases.
File-name expansion/allocation stays inside the original map boundary; channel
setup, input validation, precreation, body/flush/finally remain subsequent work.

`search_match.soma`, `search_output.soma`, `search_select.soma`,
`search_options.soma` and `search_walk.soma` own matching, replacement, output/context/binary
decisions, ignore/path predicates, option/type tables, normalization and initial
dispatch, recursive traversal/operand plans and diagnostics. Sixty-two local
properties and 224,015 differential checks cover ordered primitive calls/faults,
complete command outcomes, mutable state and output phases. Native VFS/storage
and async iteration/map/bind execution remain explicit boundaries.

`find_format.soma` owns find permission/numeric argument policy and printf
format scanning/selection. Twelve local properties and 193,299 comparisons
cover signed bounds, all directive/escape bytes, permission bits, ordered
VFS/time/rendering calls and faults, live mutations and large formats. Native
string/Buffer/storage/rendering operations remain primitives.
`find_expression.soma` adds leading/path selection, expression grammar,
default printing and short-circuit evaluation. Fourteen local properties
(without assumptions) and 138,503 checks preserve token consumption, primary
faults, right association, map/bind phases and async scope.
`find_predicate.soma` adds all primary predicate and global-option decisions:
twelve local properties and 89,573 compilation/state/fault/phase checks retain
late-bound options, numeric/regex errors, permissions, reference identity and
exact native scalar age expressions. Actions remain migration work.
`find_traversal.soma` adds starting-point and visit/child traversal, live
depth/follow/prune decisions, physical seen checks, flush/report ordering and
scoped Quit handling. Ten local properties and 9,206 reference comparisons
cover cyclic/aliased nodes, signed bounds, mutations, faults, delayed callbacks
and cancellation. Native VFS observations, entry storage, Lwt and final batching
remain explicit boundaries.

`regex_parser.soma` owns named classes, simple/class/hex escapes, bracket/range/
collation/equivalence scanners, intervals and the complete BRE/ERE/Rust grammar,
groups/flags/quantifiers, capture counts and AST case/compile preferences.
Twenty-five local properties include strict scanner progress (under explicit
forward-find contracts) and equivalence of a constant-memory flag summary.
98,883 reference comparisons cover constructor/return graphs/order, engine
results and exact native failure scopes. Native Re construction/execution and
strict conversions remain boundaries; complete regex equivalence is not proved.
Host 16 MiB flag probes use about 25 MiB RSS versus 70 MiB originally, although
the Source scan is slower (6.42 s versus 0.08 s in the measured case).

`pinbox_json.soma` and `pinbox_config.soma` own inbox JSON/quoting/member and
config/address/ID/mode policies: twenty-four local properties, 294,834 JSON
and 115,835 config checks. Opaque string/buffer primitives keep 64 MiB JSON
within measured native resource bounds; I/O/Lwt remain explicit.
`pinbox_protocol.soma` adds HTTP request/response framing, body collection,
egress/connect/write/read decisions and JSON status/error policy. Nine local
properties and 75,615 fake-network comparisons preserve the original 64 MiB
answer cap, malformed/signed lengths and map/finalize failure boundaries.
`pinbox_archive.soma` adds tar/PAX/GNU-long-name and path/VCS selection, with
eight local properties and 8,654 result/conversion/fault checks.
`pinbox_bid.soma` adds path union/validation, mode/content selection and git-diff
framing, with seven local properties and 20,556 hunk-effect/fault checks.
Strict malformed/negative slices and historical header/name-reset quirks remain.
`pinbox_command.soma` and `pinbox_wait.soma` add non-wait commands, frontend/
file selection, checkout/remember/description, wait deadlines/clamping and
lost-request recovery. Twenty-one local properties, 1,984 command/state/effect
comparisons and 7,997 unwrapped recovery phase checks retain request/output
order, original limits, only-Failed handling and callback-only application
scope. Deferred paths keep request faults protected while later remember/output
throws remain outside that protection; large seen/request lists use tail folds.
Timeout/pick, hunk preparation and directory walking still need migration.
No complete equivalence is claimed.

`tty_screen.soma` owns VT scroll/cursor/erase/resize, CSI parameter/dispatch,
OSC query and alternate-grid policy. Twelve local properties and 242,409
comparisons cover screen/row alias identity, partial array faults, invalid
dimensions, signed bounds, large parameters and production output streams.
`tty_stream.soma` adds byte-parser/UTF8, output conversion/feed, canonical/raw
input/echo/editing, read-buffer consumption and query reply ordering. Ten local
properties and 174,619 checks cover Buffer identity, live flags, stale parser
states, faults, reentrant callbacks and large inputs. Native arrays/Bytes/
Buffer/storage remain primitives. `tty_policy.soma` adds default termios byte
plans, ordered initialization, flags/readability and screen rendering/search.
Eleven local properties and 14,312 reference checks cover allocation/byte-write
fault prefixes, invalid dimensions, live rows/grid aliases and large strings.
TTY logical policy is in Source; native storage/API/interpreters remain explicit.

`shell_predicates.soma` owns `expr`, `test` and `[[` parsing and predicate
policy, including ordered VFS/environment/regex/arithmetic actions. Twenty
local properties and 52,600 comparisons cover full state, result/error traces,
eager boolean effects, NaN timestamps and large/deep expressions. Primitive
storage/regex/numeric operations and the unbounded driver remain native.

`textutil_core.soma` and `textutil_sort.soma` own cat/head/tail/wc/uniq/cut/tr/
rev/tac/paste/comm/cmp transformations and sort parsing/comparison/grouping.
Twenty-eight checked local properties include input progress, fuel adequacy
and bounded byte-table behavior; 317,758 original-reference comparisons check
native command outcomes, ordered effects and failures. Command I/O/options,
numeric conversion and stable sorting remain explicit native boundaries.
`textutil_diff.soma` additionally owns Myers, blocks/hunks, normal/unified
formatting/ranges and normalization: eighteen local properties and 2,114,133
exact algorithm/format/array/time/fault comparisons pass. Native arrays/time
rendering/buffers remain explicit primitives; complete equivalence is unproved.
`textutil_date.soma` and `textutil_seq.soma` add twelve and six properties,
89,724 date and 28,117 sequence comparisons, preserving exact native scalar
float expressions and the original sequence counter check. Runtime Ptime,
Scanf, float/rendering primitives remain explicit. Diff command/VFS/directory
orchestration is now in `textutil_diff_command.soma`, including sequential
loads, blank-block filtering, sorted unbounded directory traversal and status/
output decisions. Twelve local properties and 70,141 comparisons preserve
lookup/render/fault order, post-read timestamps, map/bind/application scope,
resolved/delayed promises and wide/deep/cyclic directory prefixes. Native VFS,
arrays, checked diff-engine calls and Lwt remain primitives.
`textutil_sort_command.soma` owns the shared sequential input fold and sort
option/validation/check/output control. Thirteen local properties and 4,809
comparisons preserve default/repeated stdin, callback application boundaries,
error-reset-to-one versus successful max status, stable/hash-sort choices and
output-file/stdout results. Tail folds handle 200,000 flags and key options;
sorting/comparison bridges and I/O remain explicit primitives.
`textutil_mktemp.soma` and
`textutil_checksum.soma` own temporary-name/RNG/collision/create decisions and
checksum listing, verification and reporting. Fifteen local properties and
4,952 mktemp plus 80,044 checksum comparisons preserve ordered faults, RNG/VFS
state, 101 collision attempts, ignored flags, status quirks and large inputs.
Native RNG, crypto, storage and I/O remain explicit primitives.

`sed_policy.soma` now owns replacement expansion/substitution, address and
range selection, ordered execution actions, cycle completion, visualization
and input splitting, complete script/address/flag parsing, script scanners and block flattening.
Thirty-one checked
local properties and 66,816 original-
reference comparisons cover outcomes, mutable state, ordered regex/group
calls, failure prefixes and large inputs. Native primitives retain regexes,
buffers, references and unbounded instruction iteration. Continuing script
scanner steps provably advance the cursor; large text finishes only once.
The AST/API bridge, mutable PC/cycle driver and async command wrapper remain
native boundaries; complete sed equivalence is not proved.

`shell_state.soma` now owns the logical shell-state record, binding lookup and
updates, locals, assignment/unset transitions, option bundles, shifts, exit/loop
arguments, trap updates and scope restoration. Native I/O closures and channels
remain outside the logical state. Scope restoration retains the current command
and substitution statuses while restoring the saved environment/options.
Fifteen local properties and 552,149 original-reference comparisons cover full
state transitions, values/errors, duplicate bindings, absent locals, arbitrary
bytes, option consumption and numeric bounds. All 268 shell cases pass. The
native image tests combine locals, subshell flags, pipefail, trap output/status
and negative exit/shift arguments. Integer parsing/formatting and bounded native
nat/word conversions remain runtime intrinsics. Async execution policies still
need migration; these are not proofs of the complete shell or runtime.

The native boundaries retain shell execution APIs, shared heredoc slots and effect
boundaries. A standalone offline guest scenario checks these policies together
in the actual image (`sh test/soma-shell.sh`). Host regressions include all 268
existing shell cases plus differential parser, word, scanner and glob suites.

## Remaining OCaml slices

1. Remaining word-expansion integration: nested command execution, arithmetic
   invocation and multiword orchestration. Marker emission, field splitting,
   pathname traversal and parameter operators are in Soma.
2. Execution policies: control flow, pipelines, redirections, functions,
   short-circuiting, errexit and cleanup.
3. Builtin/file-tool policies in shell, cmd, textutil, search, regex, sed, findx
   and stubs, with VFS/process/network effects kept explicit. Echo escapes,
   printf formatting and common option parsing are in Soma.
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

`boot_policy.soma` owns command quoting, default/environment merging, key and
escape handling, raw driver splitting, egress rules and driver steps/waits.
Fourteen local properties and 286,594 reference comparisons preserve ordered
numeric/IP failures, environment suffix identity, async/cancellation scope and
the original 601 screen checks/600 sleeps. A native guest Python fixture receives
scripted keyboard input. Startup/system/network adapter policy remains separate;
platform IP, Buffer/string, terminal and Lwt operations remain primitives.

## Project-wide ordering

The active objective covers all handwritten production OCaml. At the eighth
parallel checkpoint (`5fd1288`), tracked production `.ml` files under
`unikernel/`, excluding tests and generated products, total 8,181 lines.
New native adapters are included. The original `b10edaf` baseline is 10,412:
a 21.43% net line reduction, measuring source volume rather than semantic or
formal-verification coverage.

Largest remaining files: `shell.ml` 1,501 (18.35% of remaining OCaml),
`kernel.ml` 1,483 (18.13%), `textutil.ml` 316 (3.86%), `search.ml` 315 (3.85%).
Continue kernel/syscall and shell execution work with independent file owners;
re-rank after validated slices and review/integrate before publication.
C/assembly remain unchanged.
