#!/usr/bin/env python3
"""Render the complete checked descriptor/readiness assembly in Kernel's original unit.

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
BEGIN='(* BEGIN SOMA GENERATED KERNEL DESCRIPTOR READINESS ASSEMBLY *)'
END='(* END SOMA GENERATED KERNEL DESCRIPTOR READINESS ASSEMBLY *)'

def audited_fragment(root=ROOT):
    receipt=json.loads((root/'build/soma-kernel_descriptor_readiness_root.json').read_text())
    if receipt['properties'] or set(receipt['assumptions'])-{'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}:
        raise ValueError('unexpected descriptor/readiness assembly audit')
    for section,base in [('source',root/'soma'),('products',root/'unikernel/lx')]:
        for name,expected in receipt[section].items():
            if Path(name).name!=name or hashlib.sha256((base/name).read_bytes()).hexdigest()!=expected:
                raise ValueError('descriptor/readiness assembly provenance differs: '+name)
    fragment=(root/'unikernel/lx/kernel_descriptor_readiness_root.rendered').read_text()
    if not fragment.startswith('let (reg, (set_reg, (u32, (s32, (process_fields, (get_fd, (close_descriptor_flow, (descriptor_effects_factory, (descriptor_effects, (fd_effects, (alloc_fd, (install_fd, (obj_open, (obj_close, (close_fd, (close_cloexec, (pipe_cap, (shared_maps, (shared_ranges, (shared_lookup, (sysio_mirror_effects, (shared_mirror_write, (readiness_effects, (poll_obj, (ready_mask, (gen_of, (epi_events, (deliverable, (wait_alive, (set_wait_interrupt, (wait_effects, (apply_abi_writes, (ts_ns, (write_ts, (uname_buf, tty_write))))))))))))))))))))))))))))))))))) =\n') or not fragment.endswith('  Checked.body\n'):
        raise ValueError('unexpected checked descriptor/readiness export shape')
    return fragment

def rendered(kernel, fragment):
    return unit_layout.checked_fragments(kernel, fragment)

def main():
    unit_layout.main(['kernel'])
    return 0

if __name__=='__main__':main()
