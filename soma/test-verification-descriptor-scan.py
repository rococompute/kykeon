#!/usr/bin/env python3
"""The production native graph requires the actual descriptor proof and invariant."""
import tomllib

from native_project_test import NativeProject


output = 'build-info/descriptor-scan.verification.toml'
with NativeProject(output) as project:
    config = tomllib.loads(project.project.read_text())['build']
    assert 'descriptor_scan_proof' in config['module-list']['runtime_modules']['needs']
    assert 'descriptor_scan_proof' not in config['module-list']['runtime_modules']['units']
    project.run('build')
    receipt_path = project.products / output
    receipt = tomllib.loads(receipt_path.read_text())
    assert [row['name'] for row in receipt['invariants']] == ['scan_free_boundary_is_preserved']
    assert receipt['used-assumptions'] == ['Corelib.Numbers.Cyclic.Int63.PrimInt63.int']
    required = {row['name'] for row in receipt['properties']}
    assert required == {'scan_busy_prefix_advances', 'scan_has_first_free_execution',
                        'allocate_fd_has_first_free_execution'}, required
    inputs = {row['file'] for row in receipt['project-imports']}
    assert {'kernel_descriptor.soma', 'kernel_policy.soma'} <= inputs, inputs
    final = project.products / '.receipts/descriptor_scan_proof.toml'
    previous = {receipt_path: receipt_path.read_bytes(), final: final.read_bytes()}
    project.run('audit')
    assert all(path.read_bytes() == value for path, value in previous.items())
    print('PASS: required production native graph proof, dependency receipt and unchanged fresh audit', flush=True)
    proof = project.source / 'verification_descriptor_scan.exp'
    proof.write_text(proof.read_text().replace('scan_free_boundary_is_preserved',
                                             'unregistered_scan_invariant'))
    result = project.run('build', 'required invariant')
    assert 'scan_free_boundary_is_preserved' in result.stdout + result.stderr
    assert all(path.read_bytes() == value for path, value in previous.items())
    print('PASS: native gate rejects the validly renamed required invariant; prior proof products/receipts unchanged', flush=True)
