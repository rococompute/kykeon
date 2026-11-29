# Loopback socket contract

Run on Linux ARM64 with a built Kykeon image and its compatible tender:

```sh
KYKEON_IMAGE=/path/to/agent.hvt KYKEON_HVT=/path/to/solo5-hvt \
  python3 test/loopback-socket-contract/run.py / "$run"
```

The runner compiles the same C probe for the native reference and guest, stages
its ELF closure from the supplied sysroot, and applies host/guest watchdogs.
Success requires both exit status zero and the guest's completion marker.

On macOS, compile a separate Linux ARM64 guest executable and supply it with
`--guest-probe`. For example, with Zig installed:

```sh
zig cc -target aarch64-linux-gnu.2.28 -O2 -no-pie \
  test/loopback-socket-contract/probe.c -o "$run/socket-probe"
KYKEON_IMAGE=/path/to/agent.hvt \
  python3 test/loopback-socket-contract/run.py /path/to/linux-arm64-sysroot \
  "$run" --guest-probe "$run/socket-probe"
```

The reference is then the laptop's native socket implementation; the guest
continues to execute the Linux ARM64 binary inside Kykeon.

The probe covers bind-before-connect, repeated connect rejection, simultaneous
clients, accepted local/peer addresses, writes after receive EOF, duplicated descriptors, and bound-port
release on final close. `SO_REUSEADDR` avoids a host TCP TIME_WAIT reservation
interfering with the final-close check. The guest remains restricted to IPv4
loopback with no Ethernet uplink.
