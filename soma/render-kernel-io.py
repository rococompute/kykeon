#!/usr/bin/env python3
"""Render the complete checked object I/O assembly in Kernel's original unit.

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
BEGIN='(* BEGIN SOMA GENERATED KERNEL IO ASSEMBLY *)'
END='(* END SOMA GENERATED KERNEL IO ASSEMBLY *)'

def audited_fragment(root=ROOT):
    receipt=json.loads((root/'build/soma-kernel_io_root.json').read_text())
    if receipt['properties'] or set(receipt['assumptions'])-{'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}:
        raise ValueError('unexpected object I/O assembly audit')
    for section,base in [('source',root/'soma'),('products',root/'unikernel/lx')]:
        for name,expected in receipt[section].items():
            if Path(name).name!=name or hashlib.sha256((base/name).read_bytes()).hexdigest()!=expected:
                raise ValueError('object I/O assembly provenance differs: '+name)
    fragment=(root/'unikernel/lx/kernel_io_root.rendered').read_text()
    if not fragment.startswith('let (object_io_native, (io_source, (io_effects, (queue_transport_write, (transport_effects, (object_io_effects, (obj_read, (obj_write, sock_send)))))))) =\n') or not fragment.endswith('  Checked.body\n'):
        raise ValueError('unexpected checked object I/O export shape')
    return fragment

def rendered(shell, fragment):
    return unit_layout.checked_fragments(shell, fragment)

def main():
    unit_layout.main(['kernel'])
    return 0

if __name__=='__main__':main()
