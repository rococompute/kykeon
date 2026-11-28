# Fork environment isolation

This regression uses a fixed-address glibc executable. It forks and execs
a second instance while the first waits. The second instance forks a child
that replaces its own `environ`, then checks that it still reads the
original value after the child exits.

On Linux ARM64, build the probe with `cc -O2 -no-pie probe.c -o probe`.
It exits successfully on the host. Stage the executable at
`/home/agent/probe` with the Linux ARM64 loader and libc from the same
sysroot used to compile it. A Node probe rootfs from
`scripts/test-typescript-guest.py --stage-only` already contains those
libraries. Run the resulting image with an isolated tender.

```sh
timeout 15 scripts/run.sh "$rootfs" --ipv4=192.0.2.1/32 --ipv4-only=true \
  --allow=127.0.0.1/32 --stdin-null --console=raw --timeout=10 \
  --cmd=/home/agent/probe
```

A successful guest run prints two `Fork preserved the parent environment`
messages and exits 0. The current image instead reports that the nested
child's write reached the second instance's environment. The documented
stack-only fallback for a private fixed-address image allows the write
to libc's global environment pointer to reach the waiting parent.
