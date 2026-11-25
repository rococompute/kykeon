#!/usr/bin/env python3
"""Render the complete checked channel/state assembly in Shell's original unit.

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
BEGIN='(* BEGIN SOMA GENERATED SHELL STATE ASSEMBLY *)'
END='(* END SOMA GENERATED SHELL STATE ASSEMBLY *)'

def audited_fragment(root=ROOT):
    receipt=json.loads((root/'build/soma-shell_state_root.json').read_text())
    if receipt['properties'] or set(receipt['assumptions'])-{'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}:
        raise ValueError('unexpected channel/state assembly audit')
    for section,base in [('source',root/'soma'),('products',root/'unikernel/lx')]:
        for name,expected in receipt[section].items():
            if Path(name).name!=name or hashlib.sha256((base/name).read_bytes()).hexdigest()!=expected:
                raise ValueError('channel/state assembly provenance differs: '+name)
    fragment=(root/'unikernel/lx/shell_state_root.rendered').read_text()
    if not fragment.startswith('let (channel_effects, (channel_setter, ((channel, (read_fd, (write_fd, set_channel))), (closed_channel, (starts_with, (drop, (is_name, (assign_parts, (is_assign, (natural_index, (api_value_native, (io_get, (set_var, (unset_var, (make_local, assign_builtin))))))))))))))) =\n') or not fragment.endswith('  Checked.body\n'):
        raise ValueError('unexpected checked channel/state export shape')
    return fragment

def rendered(shell,fragment):
    if BEGIN not in shell and END not in shell:
        # Bootstrap only the complete original channel/state group.
        start=shell.index('let channel_effects =')
        end=shell.index('(* ---------- arithmetic:',start)
        shell=shell[:start]+BEGIN+'\n'+END+'\n\n'+shell[end:]
    if shell.count(BEGIN)!=1 or shell.count(END)!=1:
        raise ValueError('expected one complete channel/state region')
    start=shell.index(BEGIN)+len(BEGIN)
    end=shell.index(END)
    if start>=end:raise ValueError('reversed channel/state region')
    return shell[:start]+'\n'+fragment+shell[end:]

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write',action='store_true')
    args=parser.parse_args()
    path=ROOT/'unikernel/lx/shell.ml'
    before=path.read_text();after=rendered(before,audited_fragment())
    if before!=after:
        if not args.write:raise ValueError('channel/state assembly is stale; regenerate and render --write')
        descriptor,temporary=tempfile.mkstemp(prefix='.shell-state-',dir=path.parent)
        try:
            with os.fdopen(descriptor,'w',encoding='utf-8',newline='')as stream:stream.write(after)
            os.chmod(temporary,path.stat().st_mode);os.replace(temporary,path)
        finally:
            if os.path.exists(temporary):os.unlink(temporary)
    print('Shell channel/state assembly matches audited Soma output.')

if __name__=='__main__':main()
