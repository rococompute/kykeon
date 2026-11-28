#!/usr/bin/env python3
"""Check the real guest producer/consumer proof before native publication."""
import re
import tomllib

from native_project_test import NativeProject

with NativeProject('guest_public_runtime.ml', 'guest_public_runtime.mli',
                   'guest_public_runtime_bindings.ml',
                   'soma_record_a88b3c65bec402a40144bedd3e2bd1dbf3cfd1c61b2d2f48d9a6446036b00800.ml',
                   'soma_record_bbc13a254b1e3141a9fafb6fd28dbccd3fe4db40030a7fbdb2043a48ea6170d1.ml',
                   'guest_public_runtime_native_record_aliases.manifest') as project:
    project.run('build')
    receipt = tomllib.loads((project.native('guest_public_runtime') / 'verification.toml').read_text())
    name = 'typed_address_piece_respects_configured_window'
    expected = {'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}
    expected.update('Corelib.Numbers.Cyclic.Int63.Uint63Axioms.' + name for name in
        ['add_spec', 'sub_spec', 'ltb_spec', 'leb_spec', 'lor_spec', 'lsl_spec', 'lsr_spec',
         'eqb_correct', 'eqb_refl', 'of_to_Z'])
    expected.update('Corelib.Numbers.Cyclic.Int63.Sint63Axioms.' + name for name in ['ltb_spec', 'leb_spec'])
    assert set(receipt['used-assumptions']) == expected
    assert receipt['invariants'][0]['assumptions'] == ['Corelib.Numbers.Cyclic.Int63.PrimInt63.int']
    assert name in {row['name'] for row in receipt['invariants']}
    protected = [*(project.products / name for name in project.outputs),
                 *(project.products / '.receipts' / (target + '.toml') for target in project.targets)]
    before = {path: path.read_bytes() for path in protected}
    project.run('audit')
    assert all(path.read_bytes() == value for path, value in before.items())
    print('PASS: actual typed guest products, cross-module invariant and fresh audit', flush=True)

    proof = project.source / 'guest_public_runtime.exp'
    original_proof = proof.read_text()
    proof.write_text(original_proof.replace(name, 'unregistered_typed_address_invariant'))
    project.run('build', 'required invariant')
    assert all(path.read_bytes() == value for path, value in before.items())
    proof.write_text(original_proof)
    print('PASS: consumer cross-module invariant is required before publication', flush=True)

    source = project.source / 'guest_public_runtime.soma'
    original = source.read_text()
    # These functions have the same type. The producer's Source definition of
    # paged/step and the consumer's intended configured interval must agree,
    # rather than merely accepting either typed function in either field.
    expected = 'guest_memory.native_cow_lo := cow_low; guest_memory.native_cow_hi := cow_high'
    assert original.count(expected) == 1
    source.write_text(original.replace(expected,
        'guest_memory.native_cow_lo := cow_high; guest_memory.native_cow_hi := cow_low'))
    result = project.run('build', 'Error:')
    start = original_proof[:original_proof.index('Theorem ' + name)].count('\n') + 1
    end = original_proof[:original_proof.index('Qed.', original_proof.index('Theorem ' + name))].count('\n') + 1
    assert any(start <= int(line) <= end for line in re.findall(
        r'guest_public_runtime\.exp", line (\d+)', result.stdout + result.stderr)), result.stdout + result.stderr
    assert all(path.read_bytes() == value for path, value in before.items())
    source.write_text(original)
    print('PASS: producer/consumer theorem rejects swapped configured bounds; products/receipts unchanged', flush=True)
