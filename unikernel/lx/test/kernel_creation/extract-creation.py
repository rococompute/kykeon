#!/usr/bin/env python3
"""Test the actual production bindings and the exact public storage layout."""
from hashlib import sha256
from pathlib import Path
import shlex
import sys
source=Path(sys.argv[1]).read_text()
mode=sys.argv[2]
if mode=="types":
 if source.count("include Kernel_proc_layout.Layout\n") != 1:
  raise SystemExit("expected the generated process layout in Kernel")
 manifest=Path(sys.argv[6])
 header,entry=manifest.read_text().splitlines()
 symbol,_,_,name,digest=shlex.split(entry)
 if header!="soma-native-algebraic-v1" or symbol!="kernel_proc_layout_native.proc" or Path(name).name!=name:
  raise SystemExit("unexpected process layout receipt")
 data=(manifest.parent/name).read_bytes()
 if sha256(data).hexdigest()!=digest:
  raise SystemExit("process layout product hash differs")
 layout=data.decode().split("\nlet ",1)[0]
 # The fixture boxes the raw Guest and descriptor handles to measure Weak lifetimes.
 layout=layout.replace("Kernel_objects.Layout.fd","fd").replace("Kernel_process.process_state","Process.process_state")
 result=Path(sys.argv[3]).read_text()+"\n"+layout+"\n"+Path(sys.argv[4]).read_text()
 target=sys.argv[5]
else:
 start=source.index("module Creation=Kernel_creation")
 end=source.index("(* ---------------- exec ---------------- *)",start)
 prefix = """open Creation_fixture
module Kernel_creation_provider = struct
 let make =
  let stack = Kernel_creation.default_stack Kernel_creation.defaults in
  stack, (fun counter process_table signals descriptors ->
   let thread_record tid proc ctx clear_tid alive sigmask altstack pending interrupt =
    { tid; proc; ctx; clear_tid; alive; sigmask; altstack; pending; interrupt } in
   Kernel_creation.make_live_effects
    (fun owner -> owner.process_state) (fun owner state -> owner.process_state <- state)
    (fun () -> !counter) (fun value -> counter := value)
    Process.next_identifier signals descriptors Process.initial
    (fun process_state -> { process_state }) (Hashtbl.replace process_table)
    (Kernel_creation.native_thread thread_record stack)
    Process.read_threads Process.with_threads)
 let operations effects =
  (fun ?parent () -> Kernel_creation.process effects parent),
  (fun ?tid owner context -> Kernel_creation.thread effects tid owner context)
end
"""
 production=source[start:end]
 if "Kernel_creation_provider.operations creation_effects" not in production:
  raise SystemExit("expected the checked creation callable factory")
 result=prefix+production
 target=sys.argv[3]
Path(target).write_text(result)
