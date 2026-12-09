"""Compare a reporting implementation with the prepared Kykeon reference."""
import argparse
from pathlib import Path
import subprocess
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("lx", type=Path, help="prepared browser guest lx directory")
parser.add_argument("--generated", type=Path, help="Soma-extracted candidate prog.ml")
args = parser.parse_args()
here = Path(__file__).resolve().parent
runtime = (args.lx / "soma_effect.ml").read_text()
# Use the actual synchronous runtime. The omitted promise helpers require Lwt.
runtime = (runtime[:runtime.index("let promise_return")] +
           runtime[runtime.index("let new_callback body"):runtime.index("let new_callback6")] +
           runtime[runtime.index("let[@inline never] run_callback body"):runtime.index("let new_callback3")])
reference = (args.lx / "kernel_ready.ml").read_text().split("(** val soma_main")[0]
candidate = (here / "direct-report.ml").read_text()
if args.generated:
    generated = args.generated.read_text()
    if reference.split("(** val mask_for")[0] != generated.split("(** val sample_mask")[0]:
        raise ValueError("unmatched reference and extracted candidate")
    candidate = generated[generated.index("let sample_mask "):generated.index("(** val soma_main")]
source = "\n".join(["module Uint63 = struct", (args.lx / "uint63.ml").read_text(),
                    "end", "module Soma_effect = struct", runtime, "end", reference,
                    "let reference_report = epi_events", candidate, (here / "report-check.ml").read_text()])
with tempfile.TemporaryDirectory() as temp:
    path = Path(temp)
    (path / "oracle.ml").write_text(source)
    subprocess.run(["ocamlopt", "-w", "-a", "-o", "oracle", "oracle.ml"], cwd=path, check=True)
    subprocess.run([path / "oracle"], check=True)
