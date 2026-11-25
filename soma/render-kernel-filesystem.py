#!/usr/bin/env python3
"""Render the complete checked filesystem assembly in Kernel's original unit.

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
BEGIN='(* BEGIN SOMA GENERATED KERNEL FILESYSTEM ASSEMBLY *)'
END='(* END SOMA GENERATED KERNEL FILESYSTEM ASSEMBLY *)'

def audited_fragment(root=ROOT):
    receipt=json.loads((root/'build/soma-kernel_filesystem_root.json').read_text())
    if receipt['properties'] or set(receipt['assumptions'])-{'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}:
        raise ValueError('unexpected filesystem assembly audit')
    for section,base in [('source',root/'soma'),('products',root/'unikernel/lx')]:
        for name,expected in receipt[section].items():
            if Path(name).name!=name or hashlib.sha256((base/name).read_bytes()).hexdigest()!=expected:
                raise ValueError('filesystem assembly provenance differs: '+name)
    fragment=(root/'unikernel/lx/kernel_filesystem_root.rendered').read_text()
    if not fragment.startswith('let (sysio_effects, (filesystem_native, (filesystem_effects, (filesystem_configure, (add_map, (remove_range, map_len_at)))))) =\n') or not fragment.endswith('  Checked.body\n'):
        raise ValueError('unexpected checked filesystem export shape')
    return fragment

def rendered(kernel,fragment):
    if BEGIN not in kernel and END not in kernel:
        # Bootstrap only the complete original filesystem group.
        start=kernel.index('(* Individual effects for syscall I/O;')
        end=kernel.index('(* ---------------- fixed-address images',start)
        kernel=kernel[:start]+'module Filesystem_runtime = Kernel_filesystem.NativeBindings\n'+BEGIN+'\n'+END+'\n\nlet filesystem_perform action = Filesystem.native_perform filesystem_effects action\n\n(* ---------------- memory ---------------- *)\n\n'+kernel[end:]
    if kernel.count(BEGIN)!=1 or kernel.count(END)!=1:
        raise ValueError('expected one complete filesystem region')
    start=kernel.index(BEGIN)+len(BEGIN)
    end=kernel.index(END)
    if start>=end:raise ValueError('reversed filesystem region')
    return kernel[:start]+'\n'+fragment+kernel[end:]

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write',action='store_true')
    args=parser.parse_args()
    path=ROOT/'unikernel/lx/kernel.ml'
    before=path.read_text();after=rendered(before,audited_fragment())
    if before!=after:
        if not args.write:raise ValueError('filesystem assembly is stale; regenerate and render --write')
        descriptor,temporary=tempfile.mkstemp(prefix='.kernel-filesystem-',dir=path.parent)
        try:
            with os.fdopen(descriptor,'w',encoding='utf-8',newline='')as stream:stream.write(after)
            os.chmod(temporary,path.stat().st_mode);os.replace(temporary,path)
        finally:
            if os.path.exists(temporary):os.unlink(temporary)
    print('Kernel filesystem assembly matches audited Soma output.')

if __name__=='__main__':main()
