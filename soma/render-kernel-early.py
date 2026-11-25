#!/usr/bin/env python3
"""Render the complete checked early assembly in Kernel's original unit.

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
BEGIN='(* BEGIN SOMA GENERATED KERNEL EARLY ASSEMBLY *)'
END='(* END SOMA GENERATED KERNEL EARLY ASSEMBLY *)'

ORIGINAL_BLOCKS = ('let image_memory =\n  Kernel_machine_provider.build_image_memory Kernel_exec_provider.elf_error\n    Guest.raw_memmove Guest.space_new Guest.space_free\n', 'let signal_memory =\n  Kernel_signal_provider.memory Guest.get Guest.set Guest.get_u32 Guest.get_u64\n    Guest.memset Guest.set_u32 Guest.set_u64 Guest.memmove\n', 'let trace = Kernel_runtime_slots.tracing ()\n', 'let (mono_ns, real_s), sleep_ns = Kernel_root_base.clocks\n', 'let mkobj = Kernel_public_object.mkobj\n', 'let process_owned = Kernel_proc_layout.process_owned\n', 'let { Kernel_initial_state.procs; next_pid; changed; notify; console_tty; syscalls;\n      action_hook; init_exit; init_exit_u; init_pid } = Kernel_initial_state.initial\n')

def audited_fragment(root=ROOT):
    receipt=json.loads((root/'build/soma-kernel_early_root.json').read_text())
    if receipt['properties'] or set(receipt['assumptions'])-{'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}:
        raise ValueError('unexpected early assembly audit')
    for section,base in [('source',root/'soma'),('products',root/'unikernel/lx')]:
        for name,expected in receipt[section].items():
            if Path(name).name!=name or hashlib.sha256((base/name).read_bytes()).hexdigest()!=expected:
                raise ValueError('early assembly provenance differs: '+name)
    fragment=(root/'unikernel/lx/kernel_early_root.rendered').read_text()
    if not fragment.startswith('let (image_memory, (signal_memory, (trace, (((mono_ns, real_s), sleep_ns), (mkobj, (process_owned, { Kernel_initial_state.procs; next_pid; changed; notify; console_tty; syscalls; action_hook; init_exit; init_exit_u; init_pid })))))) =\n') or not fragment.endswith('  Checked.body\n'):
        raise ValueError('unexpected checked early export shape')
    return fragment

def rendered(kernel,fragment):
    if BEGIN not in kernel and END not in kernel:
        # Bootstrap only the complete original early group.
        for block in ORIGINAL_BLOCKS:
            if kernel.count(block)!=1:raise ValueError('expected original early binding exactly once')
            kernel=kernel.replace(block,'',1)
        anchor='include Kernel_proc_layout.Layout\n'
        if kernel.count(anchor)!=1:raise ValueError('expected original process layout anchor')
        kernel=kernel.replace(anchor,anchor+'\n'+BEGIN+'\n'+END+'\n',1)
    if kernel.count(BEGIN)!=1 or kernel.count(END)!=1:
        raise ValueError('expected one complete early region')
    start=kernel.index(BEGIN)+len(BEGIN)
    end=kernel.index(END)
    if start>=end:raise ValueError('reversed early region')
    return kernel[:start]+'\n'+fragment+kernel[end:]

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write',action='store_true')
    args=parser.parse_args()
    path=ROOT/'unikernel/lx/kernel.ml'
    before=path.read_text();after=rendered(before,audited_fragment())
    if before!=after:
        if not args.write:raise ValueError('early assembly is stale; regenerate and render --write')
        descriptor,temporary=tempfile.mkstemp(prefix='.kernel-early-',dir=path.parent)
        try:
            with os.fdopen(descriptor,'w',encoding='utf-8',newline='')as stream:stream.write(after)
            os.chmod(temporary,path.stat().st_mode);os.replace(temporary,path)
        finally:
            if os.path.exists(temporary):os.unlink(temporary)
    print('Kernel early assembly matches audited Soma output.')

if __name__=='__main__':main()
