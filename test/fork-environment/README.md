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

## Allocator state across fork

`heap.c` is the reproducer from the Next.js chess market, where builds
started by an agent aborted with `double free or corruption`. Build it
twice: `cc -O2 -no-pie heap.c -o heap-probe` and
`cc -O2 -no-pie -DRESIDENT_LAUNCHER heap.c -o resident-launcher`. Both
programs are linked at the same fixed address. The launcher forks and execs
the probe, so the probe's image overlaps the launcher's and is remapped
privately. The probe then allocates, forks, and lets the child write and
free the block while the parent waits.

On the serialized fallback the child ran on the parent's memory, and only
the stack, private window and TID slot were restored. glibc's arena lives in
libc's data, outside the window, so the child's `free` stayed in the parent,
and the parent's own `free` aborted with `double free or corruption (top)`.
A parent with a private window now forks copy-on-write: the child gets a
copy of the window and read-only views of the rest of guest memory. Stage
both programs in `/home/agent/work` with the ARM64 loader and libc, then
run `scripts/run.sh ROOTFS --cwd=/home/agent/work --cmd=./resident-launcher`.
A fixed image prints two `PASS: parent heap preserved` lines and exits 0.

## Memory reclamation across exec

Compile `exec-mappings.c` as a static Linux ARM64 binary and stage it at
`/bin/check`. Run `/bin/check` in a 4 GiB guest. The child replaces its
executable 256 times with a live 16 MiB allocation on each pass. The parent
then checks every byte of its original mapping. Both processes must exit 0.
