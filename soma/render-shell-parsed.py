#!/usr/bin/env python3
"""Render the complete checked parsed interpreter in Shell's original unit.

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
BEGIN='(* BEGIN SOMA GENERATED SHELL PARSED INTERPRETER *)'
END='(* END SOMA GENERATED SHELL PARSED INTERPRETER *)'

def audited_fragment(root=ROOT):
    receipt=json.loads((root/'build/soma-shell_parsed.json').read_text())
    if receipt['properties'] or set(receipt['assumptions'])-{'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}:
        raise ValueError('unexpected parsed interpreter audit')
    for section,base in [('source',root/'soma'),('products',root/'unikernel/lx')]:
        for name,expected in receipt[section].items():
            if Path(name).name!=name or hashlib.sha256((base/name).read_bytes()).hexdigest()!=expected:
                raise ValueError('parsed interpreter provenance differs: '+name)
    fragment=(root/'unikernel/lx/shell_parsed.rendered').read_text()
    if not fragment.startswith('let run_parsed =\n') or not fragment.endswith('  Checked.body\n'):
        raise ValueError('unexpected checked dispatcher export shape')
    return fragment

def rendered(shell,fragment):
    if BEGIN not in shell and END not in shell:
        # Bootstrap only the existing complete function, ending at its next section.
        start=shell.index('let run_parsed command run_script io ')
        end=shell.index('let script_body ',start)
        shell=shell[:start]+BEGIN+'\n'+END+'\n\n'+shell[end:]
    if shell.count(BEGIN)!=1 or shell.count(END)!=1:
        raise ValueError('expected one complete dispatcher region')
    start=shell.index(BEGIN)+len(BEGIN)
    end=shell.index(END)
    if start>=end:raise ValueError('reversed dispatcher region')
    return shell[:start]+'\n'+fragment+shell[end:]

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write',action='store_true')
    args=parser.parse_args()
    path=ROOT/'unikernel/lx/shell.ml'
    before=path.read_text();after=rendered(before,audited_fragment())
    if before!=after:
        if not args.write:raise ValueError('parsed interpreter is stale; regenerate and render --write')
        descriptor,temporary=tempfile.mkstemp(prefix='.shell-parsed-',dir=path.parent)
        try:
            with os.fdopen(descriptor,'w',encoding='utf-8',newline='')as stream:stream.write(after)
            os.chmod(temporary,path.stat().st_mode);os.replace(temporary,path)
        finally:
            if os.path.exists(temporary):os.unlink(temporary)
    print('Shell parsed interpreter matches audited Soma output.')

if __name__=='__main__':main()
