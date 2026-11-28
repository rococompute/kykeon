#!/usr/bin/env python3
"""Required producer proofs for actual Guest windows, callbacks and Native loop."""
import re
import tomllib

from native_project_test import NativeProject

with NativeProject('guest_memory.ml', 'guest_memory.mli') as project:
    project.run('build')
    receipt = tomllib.loads((project.native('guest_memory') / 'verification.toml').read_text())
    required = {'piece_window_is_forward_and_bounded', 'active_piece_callback_span_is_bounded',
                'bounded_pieces_program_is_total'}
    assert {row['name'] for row in receipt['invariants']} == required | {'checked_page_piece_is_bounded'}
    expected = {'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}
    expected.update('Corelib.Numbers.Cyclic.Int63.Uint63Axioms.' + name for name in
        ['add_spec', 'sub_spec', 'ltb_spec', 'leb_spec', 'lor_spec', 'lsl_spec', 'lsr_spec',
         'eqb_correct', 'eqb_refl', 'of_to_Z'])
    expected.update('Corelib.Numbers.Cyclic.Int63.Sint63Axioms.' + name for name in ['ltb_spec', 'leb_spec'])
    assert set(receipt['used-assumptions']) == expected, receipt['used-assumptions']
    protected = [*(project.products / output for output in project.outputs),
                 *(project.products / '.receipts' / (target + '.toml') for target in project.targets)]
    before = {path: path.read_bytes() for path in protected}
    project.run('audit')
    assert all(path.read_bytes() == value for path, value in before.items())
    print('PASS: producer piece/step/Native-loop contracts, explicit primitive laws and fresh native audit', flush=True)

    proof = project.source / 'guest_memory.exp'
    original_proof = proof.read_text()
    for invariant in sorted(required):
        proof.write_text(original_proof.replace(invariant, 'unregistered_' + invariant))
        project.run('build', 'required invariant')
        assert all(path.read_bytes() == value for path, value in before.items())
        proof.write_text(original_proof)
        print('PASS: required ' + invariant + ' cannot be omitted before publication', flush=True)

    policy = project.source / 'guest_memory.soma'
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
        ('spinning scalar driver', '| phase => Native.Return (Native.Continue (traversal_step native phase))',
         '| phase => Native.Return (Native.Continue phase)'),
    ]
    for label, old, new in mutations:
        assert original.count(old) == 1, old
        source.write_text(original.replace(old, new))
        result = project.run('build', 'Error:')
        # Prior required proofs must check: failure must be in the new numeric
        # or total-correctness obligations, rather than an earlier trace pin.
        marker = '(** Conditional total correctness' if label == 'spinning scalar driver' else '(** Machine-word refinement'
        start = original_proof[:original_proof.index(marker)].count('\n') + 1
        assert any(int(line) >= start for line in re.findall(r'guest_memory\.exp", line (\d+)', result.stdout + result.stderr)), result.stdout + result.stderr
        assert all(path.read_bytes() == value for path, value in before.items())
        source.write_text(original)
        print('PASS: producer invariant rejects ' + label + '; outputs/receipts unchanged', flush=True)
