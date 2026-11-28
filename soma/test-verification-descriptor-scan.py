#!/usr/bin/env python3
"""The production native graph requires the actual descriptor proof and invariant."""
import tomllib

from native_project_test import NativeProject, ROOT


output = 'build-info/descriptor-scan.verification.toml'
with NativeProject(output, 'kernel_descriptor.ml', 'kernel_descriptor.mli') as project:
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
                        'allocate_fd_has_first_free_execution', 'scan_total_correctness',
                        'allocate_fd_total_correctness', 'allocate_fd_every_execution',
                        'allocate_fd_cannot_diverge'}, required
    inputs = {row['file'] for row in receipt['project-imports']}
    assert {'kernel_descriptor.soma', 'kernel_policy.soma'} <= inputs, inputs
    final = project.products / '.receipts/descriptor_scan_proof.toml'
    previous = {receipt_path: receipt_path.read_bytes(), final: final.read_bytes()}
    for name in ['kernel_descriptor.ml', 'kernel_descriptor.mli']:
        product = project.products / name
        assert product.read_bytes() == (ROOT / 'unikernel/lx' / name).read_bytes(), name
        previous[product] = product.read_bytes()
    descriptor_receipt = tomllib.loads((project.native('kernel_descriptor') / 'verification.toml').read_text())
    assert [row['name'] for row in descriptor_receipt['invariants']] == ['descriptor_scan_preserves_free_boundary']
    project.run('audit')
    assert all(path.read_bytes() == value for path, value in previous.items())
    print('PASS: required production native graph proof, dependency receipt and unchanged fresh audit', flush=True)
    proof = project.source / 'verification_descriptor_scan.exp'
    original = proof.read_text()
    proof.write_text(original.replace('scan_free_boundary_is_preserved',
                                             'unregistered_scan_invariant'))
    result = project.run('build', 'required invariant')
    assert 'scan_free_boundary_is_preserved' in result.stdout + result.stderr
    assert all(path.read_bytes() == value for path, value in previous.items())
    print('PASS: native gate rejects the validly renamed required invariant; prior proof products/receipts unchanged', flush=True)
    proof.write_text(original.replace('allocate_fd_total_correctness',
                                     'unregistered_total_correctness'))
    result = project.run('build', 'required property')
    assert 'allocate_fd_total_correctness' in result.stdout + result.stderr
    assert all(path.read_bytes() == value for path, value in previous.items())
    print('PASS: native gate requires the universal total-correctness proof; prior products/receipts unchanged', flush=True)
    proof.write_text(original)
    descriptor = project.source / 'kernel_descriptor.exp'
    descriptor.write_text(descriptor.read_text().replace('descriptor_scan_preserves_free_boundary',
                                                        'unregistered_descriptor_invariant'))
    result = project.run('build', 'required invariant')
    assert 'descriptor_scan_preserves_free_boundary' in result.stdout + result.stderr
    assert all(path.read_bytes() == value for path, value in previous.items())
    print('PASS: production descriptor invariant is required; runtime ML/Mli stay unchanged', flush=True)
