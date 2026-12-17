# Node project toolchains for agent and CI guests

`scripts/agent.sh` accepts `--rootfs-dir DIR` to merge a prepared toolchain
payload before staging the source workspace. Set `KYKEON_ROOTFS_DIR` in a
launcher environment to supply the default overlay for its guests. An explicit
`--rootfs-dir` takes precedence. `--loopback` permits guest-local
IPv4 TCP; it adds no host/tender network allowance. `KYKEON_IMAGE` selects a
previously validated image without replacing the installed one. The default
invocation remains unchanged when these options are absent.

The Node project stager consumes the verified distribution from
`fetch-typescript-toolchain.py`, an operator-prepared Linux ARM64 dependency
installation with its lockfile, and the matching library sysroot:

```sh
zig cc -target aarch64-linux-gnu.2.28 -Os -fPIE -pie \
  scripts/node-project-launcher.c -o "$run/node-project-launcher"
python3 scripts/stage-node-project.py "$toolchain" "$dependencies" "$sysroot" \
  "$run/project-payload" --launcher "$run/node-project-launcher"
scripts/agent.sh sh --rootfs-dir "$run/project-payload/rootfs" --loopback \
  --workspace-dir "$project" --stdin-null --timeout 180 -- -c 'sh scripts/check.sh'
```

Prepare dependencies using a committed lockfile with installation hooks disabled;
when staging from macOS, npm's `--os=linux --cpu=arm64 --libc=glibc` options select
the guest platform packages. Nothing in the application runs on the host during
guest checks. The stager checks the pinned Node executable and records payload,
lockfile and transitive runtime hashes. Dependencies live at
`/home/agent/node_modules`, outside `/home/agent/work`, so workspace restoration
does not remove them and checkpoints do not serialize them.

Guest executable launchers invoke the actual Node/npm/Next.js/TypeScript CLIs.
They are PIE executables to avoid occupying Node's fixed-address image range.
Do not use successful shell stubs for these tools. A market-specific runner can
bind the payload path and image for both agent turns and evaluation; record that
same identity in its manifest so maintenance resumes the same environment.

Keep Next.js output in a disposable copy outside the source workspace and use
inline Webpack plus single-process Node tests, as described in
[TypeScript support](TYPESCRIPT-SUPPORT.md). Prefer sequential shell orchestration
for checks in the guest: retaining npm and multiple nested Node parents during
a build can exhaust memory or expose the remaining fork/isolation limitations.
The chess example validates a real build and production HTTP response using
that configuration. Its CI also hashes its pinned tooling before executing the
candidate's checks. App source and new tests remain editable.

This payload mechanism does not provide arbitrary in-guest dependency
installation, general native-addon compatibility or a durable node_modules
filesystem. A changed lockfile requires preparing a matching dependency payload.
