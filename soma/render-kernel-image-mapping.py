#!/usr/bin/env python3
"""Render the complete checked image/mapping assembly in Kernel's original unit.

Only the authenticated compiler output is inserted. This preserves native
literal pooling and local primitive names without another policy authority.
"""
from __future__ import annotations
import unit_layout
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

def rendered(shell, fragment):
    return unit_layout.checked_fragments(shell, fragment)

def main():
    unit_layout.main(['kernel'])
    return 0

if __name__=='__main__':main()
