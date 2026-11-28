#!/usr/bin/env python3
"""Proof-only native client of actual Guest window/step, including nonpaged spans."""
import os
from pathlib import Path
import re
import tomllib

from native_project_test import NativeProject

os.environ.setdefault('KYKEON_BUILD_CONFIG', str(Path(__file__).resolve().parents[1] /
    'kykeon-guest-verification.build.toml'))

with NativeProject('guest-pieces.verification.toml') as project:
    project.run('build')
    receipt = tomllib.loads((project.products / project.outputs[0]).read_text())
    required = {'piece_window_is_forward_and_bounded', 'active_piece_callback_span_is_bounded'}
    assert {row['name'] for row in receipt['invariants']} == required
    expected = {'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}
    expected.update('Corelib.Numbers.Cyclic.Int63.Uint63Axioms.' + name for name in
        ['add_spec', 'sub_spec', 'ltb_spec', 'leb_spec', 'lor_spec', 'lsl_spec', 'lsr_spec',
         'eqb_correct', 'eqb_refl', 'of_to_Z'])
    expected.update('Corelib.Numbers.Cyclic.Int63.Sint63Axioms.' + name for name in ['ltb_spec', 'leb_spec'])
    assert set(receipt['used-assumptions']) == expected, receipt['used-assumptions']
    protected = [project.products / project.outputs[0],
                 *(project.products / '.receipts' / (target + '.toml') for target in project.targets)]
    before = {path: path.read_bytes() for path in protected}
    project.run('audit')
    assert all(path.read_bytes() == value for path, value in before.items())
    print('PASS: actual Guest piece/step numeric contracts, explicit primitive laws and fresh native audit', flush=True)

    proof = project.source / 'verification_guest_pieces.exp'
    original_proof = proof.read_text()
    for invariant in sorted(required):
        proof.write_text(original_proof.replace(invariant, 'unregistered_' + invariant))
        project.run('build', 'required invariant')
        assert all(path.read_bytes() == value for path, value in before.items())
        proof.write_text(original_proof)
        print('PASS: required ' + invariant + ' cannot be omitted before publication', flush=True)

    policy = project.source / 'verification_guest_pieces.soma'
    original_policy = policy.read_text()
    law = 'Corelib.Numbers.Cyclic.Int63.Sint63Axioms.ltb_spec'
    assert original_policy.count(law + '; ') == 1
    policy.write_text(original_policy.replace(law + '; ', ''))
    project.run('build', 'Sint63Axioms.ltb_spec')
    assert all(path.read_bytes() == value for path, value in before.items())
    policy.write_text(original_policy)
    print('PASS: omitting the signed comparison law is rejected before publication', flush=True)

    source = project.source / 'guest_memory.soma'
    original = source.read_text()
    mutations = [
        ('nonpaged zero count', '(ending,sub ending position).', '(ending,zero).'),
        ('nonforward boundary', 'then candidate else before.', 'then address else before.'),
        ('backward native advancement', 'Definition add:=PrimInt63.add.', 'Definition add:=PrimInt63.sub.'),
    ]
    for label, old, new in mutations:
        assert original.count(old) == 1, old
        source.write_text(original.replace(old, new))
        result = project.run('build', 'Error:')
        # The producer's old required proofs must check: the failure must be
        # inside this new client of the real implementation, not a trace pin.
        assert re.search(r'verification_guest_pieces\.exp", line \d+', result.stdout + result.stderr), result.stdout + result.stderr
        assert all(path.read_bytes() == value for path, value in before.items())
        source.write_text(original)
        print('PASS: new numeric client rejects ' + label + '; outputs/receipts unchanged', flush=True)
