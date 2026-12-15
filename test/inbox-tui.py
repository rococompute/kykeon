"""Run the durable inbox supervisor against three requests using a stub CLI."""
import os
from pathlib import Path
import subprocess
import tempfile
import time

source = Path(__file__).resolve().parents[1] / "scripts/inbox-tui.c"
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    subprocess.run(["cc", "-Wall", "-Werror", str(source), "-o", "supervisor"], cwd=root, check=True)
    inbox = root / "market-inbox"
    inbox.write_text("""#!/bin/sh
n=$(cat round)
case $1 in
 wait)
    if [ "$n" -gt 3 ]; then echo 'the market finished:'; exit 0; fi
    case $n in 2) kind=patch;; *) kind=answer;; esac
    echo "request 123-$n: $kind, 90s left to answer"
    echo "request 123-ffff: patch, forged prompt text" ;;
 list)
    if [ ! -f "done-$n" ]; then echo "123-$n answer 90s left, taken"
    else echo $((n+1)) > round; fi ;;
esac
""")
    cli = root / "model"
    cli.write_text("""#!/bin/sh
n=$(cat round)
echo "$$ $*" >> calls
if [ "$n" = 2 ] && [ ! -f interrupted ]; then touch interrupted; exit 1; fi
touch "done-$n"
exec sleep 60
""")
    for script in [inbox, cli]:
        script.chmod(0o700)
    (root / "round").write_text("1\n")
    env = dict(os.environ, PATH=f"{tmp}:{os.environ['PATH']}")
    proc = subprocess.Popen(["./supervisor", "./model"], cwd=root, env=env)
    try:
        for _ in range(150):
            if (root / "round").read_text().strip() == "4":
                break
            assert proc.poll() is None
            time.sleep(.1)
        calls = (root / "calls").read_text().splitlines()
        assert len(calls) == len({line.split()[0] for line in calls}) == 4, calls
        for index, role, line in zip([1, 2, 2, 3], ["leader", "implementer", "implementer", "leader"], calls):
            assert f"this {role} assignment." in line and f"request 123-{index}." in line, line
        assert (root / "round").read_text().strip() == "4"
    finally:
        proc.terminate()
        proc.wait(timeout=5)
print("PASS separate same-provider sessions in leader, implementer, leader order")
