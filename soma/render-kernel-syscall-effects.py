#!/usr/bin/env python3
"""Render the complete checked syscall effects assembly in Kernel's original unit.

Only the authenticated compiler output is inserted. This preserves native
literal pooling and local primitive names without another policy authority.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import os
from pathlib import Path
import tempfile

ROOT=Path(__file__).resolve().parents[1]
BEGIN='(* BEGIN SOMA GENERATED KERNEL SYSCALL EFFECTS ASSEMBLY *)'
END='(* END SOMA GENERATED KERNEL SYSCALL EFFECTS ASSEMBLY *)'

def audited_fragment(root=ROOT):
    receipt=json.loads((root/'build/soma-kernel_syscall_effects_root.json').read_text())
    if receipt['properties'] or set(receipt['assumptions'])-{'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}:
        raise ValueError('unexpected syscall effects assembly audit')
    for section,base in [('source',root/'soma'),('products',root/'unikernel/lx')]:
        for name,expected in receipt[section].items():
            if Path(name).name!=name or hashlib.sha256((base/name).read_bytes()).hexdigest()!=expected:
                raise ValueError('syscall effects assembly provenance differs: '+name)
    fragment=(root/'unikernel/lx/kernel_syscall_effects_root.rendered').read_text()
    if not fragment.startswith('let (events_effects, (deliver, (sigreturn, (deliver_pending, (read_sockaddr, (write_sockaddr, (network_native, (network_effects, (process_call_effects, (signal_call_effects, (nsys, (futex_effects, (system_effects, (syscall_path_log, syscall_unsupported_log)))))))))))))) =\n') or not fragment.endswith('  Checked.body\n'):
        raise ValueError('unexpected checked syscall effects export shape')
    return fragment

def rendered(shell,fragment):
    if BEGIN not in shell and END not in shell:
        # Bootstrap only the complete original syscall effects group.
        start=shell.index('module Events = Kernel_events\n')
        end=shell.index('(* BEGIN SOMA GENERATED KERNEL SYSCALL ROUTING *)',start)
        shell=shell[:start]+'module Events = Kernel_events\nmodule Network = Kernel_network\nmodule Network_runtime = Kernel_network\nmodule Process_calls = Kernel_process_calls\nmodule Process_calls_runtime = Kernel_process_calls.NativeBindings\nmodule Signal_calls = Kernel_signal_calls\nmodule Signal_calls_runtime = Kernel_signal_calls\nlet ret v = Lwt.return v\n'+BEGIN+'\n'+END+'\n\n'+shell[end:]
    if shell.count(BEGIN)!=1 or shell.count(END)!=1:
        raise ValueError('expected one complete syscall effects region')
    start=shell.index(BEGIN)+len(BEGIN)
    end=shell.index(END)
    if start>=end:raise ValueError('reversed syscall effects region')
    return shell[:start]+'\n'+fragment+shell[end:]

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write',action='store_true')
    args=parser.parse_args()
    path=ROOT/'unikernel/lx/kernel.ml'
    before=path.read_text();after=rendered(before,audited_fragment())
    if before!=after:
        if not args.write:raise ValueError('syscall effects assembly is stale; regenerate and render --write')
        descriptor,temporary=tempfile.mkstemp(prefix='.kernel-syscall-effects-',dir=path.parent)
        try:
            with os.fdopen(descriptor,'w',encoding='utf-8',newline='')as stream:stream.write(after)
            os.chmod(temporary,path.stat().st_mode);os.replace(temporary,path)
        finally:
            if os.path.exists(temporary):os.unlink(temporary)
    print('Kernel syscall effects assembly matches audited Soma output.')

if __name__=='__main__':main()
