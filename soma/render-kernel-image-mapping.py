#!/usr/bin/env python3
"""Render the complete checked image/mapping assembly in Kernel's original unit.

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
BEGIN='(* BEGIN SOMA GENERATED KERNEL IMAGE MAPPING ASSEMBLY *)'
END='(* END SOMA GENERATED KERNEL IMAGE MAPPING ASSEMBLY *)'

def audited_fragment(root=ROOT):
    receipt=json.loads((root/'build/soma-kernel_image_mapping_root.json').read_text())
    if receipt['properties'] or set(receipt['assumptions'])-{'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}:
        raise ValueError('unexpected image/mapping assembly audit')
    for section,base in [('source',root/'soma'),('products',root/'unikernel/lx')]:
        for name,expected in receipt[section].items():
            if Path(name).name!=name or hashlib.sha256((base/name).read_bytes()).hexdigest()!=expected:
                raise ValueError('image/mapping assembly provenance differs: '+name)
    fragment=(root/'unikernel/lx/kernel_image_mapping_root.rendered').read_text()
    if not fragment.startswith('let (fixed_images, (in_resv, ((allocate_memory, ((hvm_frame, (hvm_page, hvm_release)), (ensure_hvm, make_cow_child))), (resv_remove, (image_effects, ((release_all, (leave_fixed, (drop_space, claim_fixed))), (mapping_state, (mapping_high_log, mapping_effects)))))))) =\n') or not fragment.endswith('  Checked.body\n'):
        raise ValueError('unexpected checked image/mapping export shape')
    return fragment

def rendered(shell,fragment):
    if BEGIN not in shell and END not in shell:
        # Bootstrap only the complete original image/mapping group.
        start=shell.index('let fixed_images =')
        end=shell.index('(* ---------------- process lifecycle',start)
        shell=shell[:start]+BEGIN+'\n'+END+'\n\n'+shell[end:]
    if shell.count(BEGIN)!=1 or shell.count(END)!=1:
        raise ValueError('expected one complete image/mapping region')
    start=shell.index(BEGIN)+len(BEGIN)
    end=shell.index(END)
    if start>=end:raise ValueError('reversed image/mapping region')
    return shell[:start]+'\n'+fragment+shell[end:]

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write',action='store_true')
    args=parser.parse_args()
    path=ROOT/'unikernel/lx/kernel.ml'
    before=path.read_text();after=rendered(before,audited_fragment())
    if before!=after:
        if not args.write:raise ValueError('image/mapping assembly is stale; regenerate and render --write')
        descriptor,temporary=tempfile.mkstemp(prefix='.kernel-image-mapping-',dir=path.parent)
        try:
            with os.fdopen(descriptor,'w',encoding='utf-8',newline='')as stream:stream.write(after)
            os.chmod(temporary,path.stat().st_mode);os.replace(temporary,path)
        finally:
            if os.path.exists(temporary):os.unlink(temporary)
    print('Kernel image/mapping assembly matches audited Soma output.')

if __name__=='__main__':main()
