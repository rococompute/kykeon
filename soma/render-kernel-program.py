#!/usr/bin/env python3
"""Render the complete checked program-execution assembly in Kernel's original unit.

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
BEGIN='(* BEGIN SOMA GENERATED KERNEL PROGRAM ASSEMBLY *)'
END='(* END SOMA GENERATED KERNEL PROGRAM ASSEMBLY *)'

def audited_fragment(root=ROOT):
    receipt=json.loads((root/'build/soma-kernel_program_root.json').read_text())
    if receipt['properties'] or set(receipt['assumptions'])-{'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}:
        raise ValueError('unexpected program-execution assembly audit')
    for section,base in [('source',root/'soma'),('products',root/'unikernel/lx')]:
        for name,expected in receipt[section].items():
            if Path(name).name!=name or hashlib.sha256((base/name).read_bytes()).hexdigest()!=expected:
                raise ValueError('program-execution assembly provenance differs: '+name)
    fragment=(root/'unikernel/lx/kernel_program_root.rendered').read_text()
    if not fragment.startswith('let (program_effects, (spawn_program, (run_program, run_builtin))) =\n') or not fragment.endswith('  Checked.body\n'):
        raise ValueError('unexpected checked program export shape')
    return fragment

def rendered(shell,fragment):
    if BEGIN not in shell and END not in shell:
        # Bootstrap only the complete original program-execution group.
        start=shell.index('let program_effects =')
        end=shell.index('let exec_effects =',start)
        shell=shell[:start]+BEGIN+'\n'+END+'\n\n'+shell[end:]
    if shell.count(BEGIN)!=1 or shell.count(END)!=1:
        raise ValueError('expected one complete program region')
    start=shell.index(BEGIN)+len(BEGIN)
    end=shell.index(END)
    if start>=end:raise ValueError('reversed program region')
    return shell[:start]+'\n'+fragment+shell[end:]

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write',action='store_true')
    args=parser.parse_args()
    path=ROOT/'unikernel/lx/kernel.ml'
    before=path.read_text();after=rendered(before,audited_fragment())
    if before!=after:
        if not args.write:raise ValueError('program-execution assembly is stale; regenerate and render --write')
        descriptor,temporary=tempfile.mkstemp(prefix='.kernel-program-',dir=path.parent)
        try:
            with os.fdopen(descriptor,'w',encoding='utf-8',newline='')as stream:stream.write(after)
            os.chmod(temporary,path.stat().st_mode);os.replace(temporary,path)
        finally:
            if os.path.exists(temporary):os.unlink(temporary)
    print('Kernel program-execution assembly matches audited Soma output.')

if __name__=='__main__':main()
