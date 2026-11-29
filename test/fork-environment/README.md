# Fork environment isolation

This regression uses a fixed-address glibc executable. It forks and execs
a second instance while the first waits. The second instance forks a child
that replaces its own `environ`, then checks that it still reads the
original value after the child exits.

On Linux ARM64, build and run the host baseline from the repository root.
Then use the TypeScript guest runner with the verified toolchain and the
sysroot that supplied the probe's loader and libc. The runner adds the
probe to the rootfs and uses the offline tender.

```sh
cc -O2 -no-pie test/fork-environment/probe.c -o "$run/fork-environment"
"$run/fork-environment"
KYKEON_IMAGE=/path/to/agent.hvt KYKEON_HVT=/path/to/solo5-hvt \
  scripts/test-typescript-guest.py "$run/toolchain" / "$run" \
  --fork-probe "$run/fork-environment"
```

A successful guest run prints two `Fork preserved the parent environment`
messages and exits 0. Add `--stage-only` to inspect the rootfs and ELF
checksums without launching a VM. The original stack-only fallback
reported that the nested child's write reached the second instance's
environment. The updated Soma fallback saves the private ELF window
along with the stack and restores the calling thread's view after the
child releases it. The guest regression covers the restored state after
the child exits. The child still borrows the page table while it runs.

## Parent thread ID across fork

Build `rwlock.c` with `cc -O2 -no-pie -pthread rwlock.c -o rwlock`.
The probe starts and joins a thread, acquires a write lock, then forks.
The parent releases the lock and acquires it again with the nonblocking
pthread operation. A second executable instance repeats the lock check
with a privately remapped image. This catches corruption of the calling thread's
pthread ID even when the child exits successfully.

The probe prints `Fork preserved parent rwlock ownership` twice on Linux
ARM64 and on the Kykeon image with the child-TID change.
The Kykeon image before the child-TID change failed to reacquire the lock
with `EBUSY`. To run it in Kykeon, stage it as `/home/agent/rwlock` with
the ARM64 loader and libc, and pass `--cmd=/home/agent/rwlock` to
`scripts/run.sh` with the offline tender.
