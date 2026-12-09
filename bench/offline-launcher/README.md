# Offline launcher exit latency

The Kykeon offline launcher drains an isolated datagram socket while the tender runs. Its original loop waited up to 100 ms for another packet before checking the child process. The launcher now monitors packet readiness and a signal wakeup socket together. Child exit wakes the selector immediately. The regression test exercises quiet and transmitting guests, nonzero exit codes and forwarding SIGINT, SIGTERM and SIGHUP. [Launcher](../../scripts/run-hvt-offline.py) and [regression test](../../test/run-hvt-offline.py)

Twelve pairs of fresh Kykeon VMs ran the same headless Chromium and verified the calculator DOM, guest exit and tender exit. Six pairs ran each configuration first, with the order of the pairs shuffled. Command time starts immediately before spawning the Python launcher and ends after it exits. The guest timer measures Chromium execution. Host timestamps measure the interval from reading the tender's last output line to launcher exit. The paired median command saving was 51.30 ms. The paired median guest time was 1.10 ms longer with the new launcher. [Individual launches](browser.csv)

| Median across 12 VMs (ms) | Previous launcher | Event-driven launcher |
|---|---:|---:|
| Host command duration | 465.82 | 414.49 |
| Chromium inside guest | 360.85 | 354.95 |
| Last tender output to wrapper exit | 48.84 | 5.22 |

Four additional pairs ran a silent child and sampled the Python launcher process over a 1.2-second interval. The old launcher made 24 Unix system calls and had 12 context switches in each interval. The new launcher recorded zero for both in every interval. The launcher resident set was about 21 MiB in both cases. [Idle process counters](idle.csv)
