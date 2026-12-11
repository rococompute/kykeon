# x86_64 Linux ABI bring-up image

On an x86_64 Linux host with KVM, GNU binutils and a built Solo5 HVT checkout,
run from the Kykeon repository root:

```sh
make -C unikernel/x86_64 SOLO5=/absolute/path/to/solo5 check
```

This builds `build/x86_64/linux-abi.hvt` and runs the same assembly fixture
as a native Linux executable and inside the HVT image. Set `HVT` to override
the tender path. The guest uses the x86_64 bootstrap page-table layout from
Solo5 revision `6987b2a`.

The build embeds the fixture's single text segment at its linked virtual address.
The fixture enters ring 3 with a writable stack, checks an invalid write for
`EFAULT`, writes to the console, and exits. The fixture is independent of the browser process loader.

`make browser-loader SOLO5=/absolute/path/to/solo5` builds the HVT kernel
that boots from the unikernel-browser USTAR disk. It maps the x86_64 PIE
and its PT_INTERP segments, builds the initial user stack and auxiliary vector,
and runs Linux processes and threads on a single virtual CPU. The supported diagnostics
are `loader-version`, `chrome-version`, and `fixture-dom`. Prefix a command
with `trace ` to log file opens and syscall errors. For the HVT launch and
version smoke test, see the sibling unikernel-browser README.

For x86_64 development without KVM, the `$(OUT)/browser-loader.virtio` make
target links the same runtime against Solo5's virtio bindings. It boots under
QEMU's x86_64 system emulator with a legacy virtio block device and serial console.


The `check-process` target boots a small Linux program in that virtio image
and checks fork, exec, Unix socket credentials, shared and private mappings,
poll, thread creation with TLS and futex-based joining, profile file I/O,
file locks, and enumeration of open descriptors. It also checks UID/GID maps,
PID translation, shared filesystem roots, passing a live descriptor to a parent,
data limits, and a sparse one-terabyte reservation. It needs QEMU
and an x86_64 Linux compiler. Set `GUEST_CC` when cross-compiling.
