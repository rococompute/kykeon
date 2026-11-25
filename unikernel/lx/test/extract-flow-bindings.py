#!/usr/bin/env python3
"""Extract actual socket storage and the exact checked close and queue entry expressions."""
from pathlib import Path
import re,sys
source=Path(sys.argv[1]).read_text()
def once(pattern,text):
 matches=list(re.finditer(pattern,text,re.S))
 if len(matches)!=1:raise SystemExit('expected one kernel flow boundary: '+pattern)
 return matches[0].group(1)
if source.count("include Kernel_objects.Layout\n") != 1:
 raise SystemExit("expected one checked kernel object layout include")
if ("descriptor_kind descriptor_pipe descriptor_flow close_descriptor_flow notify" not in source
    and "Kernel_descriptor_api.configured close_descriptor_flow notify" not in source):
 raise SystemExit("expected checked descriptor provider to use the native close callback")
close=once(r'let close_descriptor_flow =\s*(.*?)\n\nlet descriptor_effects',source)
if "Kernel_transport_provider.make Mirage_crypto_rng.generate queue_transport_write notify" not in source:
 raise SystemExit("expected checked transport to use the native queue callback")
write=once(r'let queue_transport_write =\s*(.*?)\n\nlet transport_effects',source)
Path(sys.argv[2]).write_text('(* The socket layout included by production Kernel. *)\ninclude Kernel_objects.Layout\n')
body='open Lwt.Infix\nopen Kernel_flow_native\nlet async_close : sock -> Net.flow -> unit = '+close+'\nlet queue_write = '+write+'\n'
Path(sys.argv[3]).write_text('(* Actual production closures extracted without policy rewriting. *)\n'+body)
observed = """module Kernel_flow_runtime = struct
 include Kernel_flow_runtime
 let native_operators = {
  schedule=Kernel_flow_trace.Lwt.async; catch=Kernel_flow_trace.Lwt.catch;
  bind=Kernel_flow_trace.Lwt.bind; map_reply=Kernel_flow_trace.Lwt.map;
  ready=Kernel_flow_trace.Lwt.return_unit
 }
end
"""
Path(sys.argv[4]).write_text(observed+body)
