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
begin='(* BEGIN SOMA GENERATED KERNEL IO ASSEMBLY *)'
end='(* END SOMA GENERATED KERNEL IO ASSEMBLY *)'
if source.count(begin)!=1 or source.count(end)!=1:
 raise SystemExit("expected one checked object-I/O assembly")
fragment=source.split(begin,1)[1].split(end,1)[0]
if "Kernel_transport_provider.make" not in fragment or "Kernel_flow_provider.queue_write" not in fragment:
 raise SystemExit("expected checked transport and queue providers")
# Compile the actual complete generated expression, without reconstructing its
# queue wiring. The typed fixture's other I/O leaves stay unused in flow tests.
root=(Path('kernel_io_root_prefix.txt').read_text()+'\n# 128 "kernel.ml"\n'+fragment+
      Path('kernel_io_root_suffix.txt').read_text())
Path(sys.argv[2]).write_text('(* The socket layout included by production Kernel. *)\ninclude Kernel_objects.Layout\n')
body=('module Actual_root = struct\n'+root+'\nend\nmodule Current = Actual_root.Build()\n'+
 'open Lwt.Infix\nopen Kernel_flow_native\nlet async_close : sock -> Net.flow -> unit = '+close+
 '\nlet queue_write = Current.queue_transport_write\n')
Path(sys.argv[3]).write_text('(* Actual authenticated Root expression; typed primitive observers only. *)\n'+body)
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
