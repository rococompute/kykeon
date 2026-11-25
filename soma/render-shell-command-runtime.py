#!/usr/bin/env python3
"""Render the complete checked command-runtime assembly in Shell's original unit.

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
BEGIN='(* BEGIN SOMA GENERATED SHELL COMMAND RUNTIME ASSEMBLY *)'
END='(* END SOMA GENERATED SHELL COMMAND RUNTIME ASSEMBLY *)'

def audited_fragment(root=ROOT):
    receipt=json.loads((root/'build/soma-shell_command_runtime_root.json').read_text())
    if receipt['properties'] or set(receipt['assumptions'])-{'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}:
        raise ValueError('unexpected command-runtime assembly audit')
    for section,base in [('source',root/'soma'),('products',root/'unikernel/lx')]:
        for name,expected in receipt[section].items():
            if Path(name).name!=name or hashlib.sha256((base/name).read_bytes()).hexdigest()!=expected:
                raise ValueError('command-runtime assembly provenance differs: '+name)
    fragment=(root/'unikernel/lx/shell_command_runtime_root.rendered').read_text()
    if not fragment.startswith('let (consumable, (runtime_input_empty, (runtime_external_native, (runtime_exit_view, (runtime_scope_native, (script_exit, (subshell, (runtime_top_native, (jj_for_git, (grok_wrapper, (lex, (command_name_native, (command_context_native, (clock_texts, (unset_builtin, (trap_builtin, (shift_builtin, (sleep_clock_effects, (lines_literals, (lines_text_effects, (fixed_tools, (source_command, (export_command, (set_command, (environment_command, (printenv_command, directory_command)))))))))))))))))))))))))) =\n') or not fragment.endswith('  Checked.body\n'):
        raise ValueError('unexpected checked command-runtime export shape')
    return fragment

def rendered(shell,fragment):
    if BEGIN not in shell and END not in shell:
        # Bootstrap only the complete original command-runtime group.
        start=shell.index('(* stdin sources that `read` consumes')
        end=shell.index('(* BEGIN SOMA GENERATED SHELL COMMAND DISPATCH *)',start)
        original=shell[start:end]
        parser=original[original.index('let parse_tokens toks ='):original.index('let command_name_native =')]
        helpers=original[original.index('let lookup_effects io out lookup ='):original.index('let source_command,')]
        shell=shell[:start]+BEGIN+'\n'+END+'\n\n'+parser+helpers+shell[end:]
    if shell.count(BEGIN)!=1 or shell.count(END)!=1:
        raise ValueError('expected one complete command-runtime region')
    start=shell.index(BEGIN)+len(BEGIN)
    end=shell.index(END)
    if start>=end:raise ValueError('reversed command-runtime region')
    return shell[:start]+'\n'+fragment+shell[end:]

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write',action='store_true')
    args=parser.parse_args()
    path=ROOT/'unikernel/lx/shell.ml'
    before=path.read_text();after=rendered(before,audited_fragment())
    if before!=after:
        if not args.write:raise ValueError('command-runtime assembly is stale; regenerate and render --write')
        descriptor,temporary=tempfile.mkstemp(prefix='.shell-command-runtime-',dir=path.parent)
        try:
            with os.fdopen(descriptor,'w',encoding='utf-8',newline='')as stream:stream.write(after)
            os.chmod(temporary,path.stat().st_mode);os.replace(temporary,path)
        finally:
            if os.path.exists(temporary):os.unlink(temporary)
    print('Shell command-runtime assembly matches audited Soma output.')

if __name__=='__main__':main()
