#!/usr/bin/env python3
"""Source workspace paths through actual native products, proofs and consumers."""
import subprocess
import tomllib
import re

from native_project_test import NativeProject, ROOT

with NativeProject('workspace_protocol.ml', 'workspace_protocol.mli', 'workspace_protocol_bindings.ml') as project:
    project.run('build')
    native = project.native('workspace_protocol')
    receipt = tomllib.loads((native / 'verification.toml').read_text())
    assert 'source_workspace_path_is_clean' in {r['name'] for r in receipt['invariants']}
    assert {'source_workspace_parts_total', 'source_workspace_parts_every_execution'} <= {
        r['name'] for r in receipt['properties']}
    assert receipt['used-assumptions'] == ['Corelib.Numbers.Cyclic.Int63.PrimInt63.int']
    binding = (project.products / 'workspace_protocol_bindings.ml').read_text()
    assert 'String.split_on_char' not in binding and 'String.contains' not in binding
    subprocess.run(['opam', 'exec', '--switch=kykeon', '--', 'bash',
                    str(ROOT / 'soma/test-workspace-source-paths.sh'),
                    str(project.products), str(native)], check=True)
    previous = {path: path.read_bytes() for path in
                [*(project.products / output for output in project.outputs),
                 *(project.products / '.receipts' / (target + '.toml') for target in project.targets)]}
    project.run('audit')
    assert all(path.read_bytes() == value for path, value in previous.items())
    print('PASS: actual native graph build/audit and concrete Source path proof inventory', flush=True)
    proof = project.source / 'workspace_protocol.exp'
    original_proof = proof.read_text()
    proof.write_text(original_proof.replace('source_workspace_path_is_clean', 'unregistered_source_path_invariant'))
    project.run('build', 'required invariant')
    assert all(path.read_bytes() == value for path, value in previous.items())
    print('PASS: concrete Source path invariant is required; prior products/receipts unchanged', flush=True)
    proof.write_text(original_proof)
    source = project.source / 'workspace_protocol.soma'
    original = source.read_text()
    source.write_text(original.replace('| Some pieces => Native.Return pieces',
                                       '| Some pieces => Native.Return (List.rev pieces)'))
    failure = project.run('build', 'Error:')
    detail = failure.stdout + failure.stderr
    start = original_proof[:original_proof.index('Theorem source_workspace_parts_total')].count('\n') + 1
    end = original_proof[:original_proof.index('Qed.', original_proof.index('Theorem source_workspace_parts_total'))].count('\n') + 1
    assert any(start <= int(line) <= end for line in re.findall(r'workspace_protocol\.exp", line (\d+)', detail)), detail
    assert all(path.read_bytes() == value for path, value in previous.items())
    print('PASS: total-entry proof rejects reversing the actual runtime path result', flush=True)
    source.write_text(original.replace('TextScan.contains path nul || existsb invalid_component pieces',
                                       'existsb invalid_component pieces'))
    project.run('build', 'Error:')
    assert all(path.read_bytes() == value for path, value in previous.items())
    print('PASS: Source clean-path proof rejects removing the actual NUL guard', flush=True)
