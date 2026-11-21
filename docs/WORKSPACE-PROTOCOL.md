# Optional workspace backend

Kykeon still defaults to its in-memory VFS and command stubs. The optional
`--workspace-backend IPv4:PORT --workspace-token TOKEN` hook stores workspace
snapshots on a host chosen by the caller. It never runs commands: every
command runs in the unikernel, and one the image lacks gets the shell's
"command not found (kykeon: this unikernel has no NAME; nothing ran)".
Kykeon has no Irmin dependency. Agora provides one implementation.

`--workspace-root` defaults to `/home/agent/work`. The endpoint must also be
allowed by the guest network policy and the VM transport. `scripts/agent.sh`
adds those two scoped allowances when its corresponding options are provided.
Use `--run-dir DIR` for concurrent runs, including runs of the same provider.
For a noninteractive turn, pass `--stdin-null` so inherited terminal input
cannot keep a command waiting for EOF. The default retains terminal input.

Each TCP connection carries one request and response. A frame consists of a
big-endian unsigned 32-bit payload length, followed by the payload. Payloads
encode a big-endian 32-bit field count and then a 32-bit byte length and raw
bytes for each field. Maximum frame size is 64 MiB; maximum field count 32768.

Requests:

| Fields | Successful response fields |
| --- | --- |
| `fetch`, token | `ok`, snapshot |
| `checkpoint`, token, snapshot | `ok`, backend revision |

Errors are `error`, message. Snapshots use the same field codec:
`workspace-v1`, then repeated `relative path`, `decimal mode`, `file` or
`directory`, `contents` (empty for a directory). Paths cannot be absolute or
contain empty, `.` or `..` components. Modes are restricted to 0777. Only
regular files and directories are supported: 4096 entries, 8 MiB per file,
48 MiB total data. Invalid trees are rejected before applying them.

The guest fetches at startup and checkpoints at normal exit or the guest's
configured timeout. Failure to save turns an otherwise successful
exit into failure. This is **checkpoint durability**, not a live mounted POSIX
filesystem; a host crash or forced VM termination can lose changes since the
last checkpoint.

The transport is intended for a trusted local VM network. Capability tokens
are per participant, should be stored privately, and must not be sent over an
untrusted network: this protocol does not provide encryption.
