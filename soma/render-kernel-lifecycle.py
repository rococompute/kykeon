#!/usr/bin/env python3
"""Render the complete checked lifecycle/creation assembly in Kernel's original unit.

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
BEGIN='(* BEGIN SOMA GENERATED KERNEL LIFECYCLE ASSEMBLY *)'
END='(* END SOMA GENERATED KERNEL LIFECYCLE ASSEMBLY *)'

def audited_fragment(root=ROOT):
    receipt=json.loads((root/'build/soma-kernel_lifecycle_root.json').read_text())
    if receipt['properties'] or set(receipt['assumptions'])-{'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}:
        raise ValueError('unexpected lifecycle/creation assembly audit')
    for section,base in [('source',root/'soma'),('products',root/'unikernel/lx')]:
        for name,expected in receipt[section].items():
            if Path(name).name!=name or hashlib.sha256((base/name).read_bytes()).hexdigest()!=expected:
                raise ValueError('lifecycle/creation assembly provenance differs: '+name)
    fragment=(root/'unikernel/lx/kernel_lifecycle_root.rendered').read_text()
    if not fragment.startswith('let (futexes, (lifecycle_effects, (futex_wake, (thread_exit, (release_vfork, (proc_exit, (creation_stack, (creation_factory, (creation_effects, (new_proc, new_thread)))))))))) =\n') or not fragment.endswith('  Checked.body\n'):
        raise ValueError('unexpected checked lifecycle/creation export shape')
    return fragment

def rendered(shell,fragment):
    if BEGIN not in shell and END not in shell:
        # Bootstrap only the complete original lifecycle/creation group.
        start=shell.index('let futexes =')
        end=shell.index('(* ---------------- exec ---------------- *)',start)
        shell=shell[:start]+'module Creation=Kernel_creation\n'+BEGIN+'\n'+END+'\n\n'+shell[end:]
    if shell.count(BEGIN)!=1 or shell.count(END)!=1:
        raise ValueError('expected one complete lifecycle/creation region')
    start=shell.index(BEGIN)+len(BEGIN)
    end=shell.index(END)
    if start>=end:raise ValueError('reversed lifecycle/creation region')
    return shell[:start]+'\n'+fragment+shell[end:]

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write',action='store_true')
    args=parser.parse_args()
    path=ROOT/'unikernel/lx/kernel.ml'
    before=path.read_text();after=rendered(before,audited_fragment())
    if before!=after:
        if not args.write:raise ValueError('lifecycle/creation assembly is stale; regenerate and render --write')
        descriptor,temporary=tempfile.mkstemp(prefix='.kernel-lifecycle-',dir=path.parent)
        try:
            with os.fdopen(descriptor,'w',encoding='utf-8',newline='')as stream:stream.write(after)
            os.chmod(temporary,path.stat().st_mode);os.replace(temporary,path)
        finally:
            if os.path.exists(temporary):os.unlink(temporary)
    print('Kernel lifecycle/creation assembly matches audited Soma output.')

if __name__=='__main__':main()
