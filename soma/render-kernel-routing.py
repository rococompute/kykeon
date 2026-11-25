#!/usr/bin/env python3
"""Render the complete checked syscall routing in Kernel's original unit.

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
BEGIN='(* BEGIN SOMA GENERATED KERNEL SYSCALL ROUTING *)'
END='(* END SOMA GENERATED KERNEL SYSCALL ROUTING *)'

def audited_fragment(root=ROOT):
    receipt=json.loads((root/'build/soma-kernel_routing_root.json').read_text())
    if receipt['properties'] or set(receipt['assumptions'])-{'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}:
        raise ValueError('unexpected syscall routing audit')
    for section,base in [('source',root/'soma'),('products',root/'unikernel/lx')]:
        for name,expected in receipt[section].items():
            if Path(name).name!=name or hashlib.sha256((base/name).read_bytes()).hexdigest()!=expected:
                raise ValueError('syscall routing provenance differs: '+name)
    fragment=(root/'unikernel/lx/kernel_routing_root.rendered').read_text()
    if not fragment.startswith('let (syscall_routes, syscall) =\n') or not fragment.endswith('  Checked.body\n'):
        raise ValueError('unexpected checked routing export shape')
    return fragment

def rendered(shell,fragment):
    if BEGIN not in shell and END not in shell:
        # Bootstrap only the existing complete function, ending at its next section.
        start=shell.index('let syscall_routes =')
        end=shell.index('(* ---------------- the thread loop ---------------- *)',start)
        shell=shell[:start]+BEGIN+'\n'+END+'\n\n'+shell[end:]
    if shell.count(BEGIN)!=1 or shell.count(END)!=1:
        raise ValueError('expected one complete routing region')
    start=shell.index(BEGIN)+len(BEGIN)
    end=shell.index(END)
    if start>=end:raise ValueError('reversed routing region')
    return shell[:start]+'\n'+fragment+shell[end:]

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write',action='store_true')
    args=parser.parse_args()
    path=ROOT/'unikernel/lx/kernel.ml'
    before=path.read_text();after=rendered(before,audited_fragment())
    if before!=after:
        if not args.write:raise ValueError('syscall routing is stale; regenerate and render --write')
        descriptor,temporary=tempfile.mkstemp(prefix='.kernel-routing-',dir=path.parent)
        try:
            with os.fdopen(descriptor,'w',encoding='utf-8',newline='')as stream:stream.write(after)
            os.chmod(temporary,path.stat().st_mode);os.replace(temporary,path)
        finally:
            if os.path.exists(temporary):os.unlink(temporary)
    print('Kernel syscall routing matches audited Soma output.')

if __name__=='__main__':main()
