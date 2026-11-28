#!/usr/bin/env python3
"""Required numeric bounds and actual use of the checked production count."""
import re
import tomllib

from native_project_test import NativeProject

with NativeProject('guest_memory.ml', 'guest_memory.mli') as project:
    project.run('build')
    native = project.native('guest_memory')
    receipt = tomllib.loads((native / 'verification.toml').read_text())
    expected = {'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}
    expected.update('Corelib.Numbers.Cyclic.Int63.Uint63Axioms.' + name for name in
        ['add_spec', 'sub_spec', 'ltb_spec', 'leb_spec', 'lor_spec', 'lsl_spec', 'lsr_spec',
         'eqb_correct', 'eqb_refl', 'of_to_Z'])
    expected.update('Corelib.Numbers.Cyclic.Int63.Sint63Axioms.' + name for name in ['ltb_spec', 'leb_spec'])
    assert set(receipt['used-assumptions']) == expected
    original_bound = next(r for r in receipt['invariants'] if r['name'] == 'checked_page_piece_is_bounded')
    assert original_bound['assumptions'] == ['Corelib.Numbers.Cyclic.Int63.PrimInt63.int']
    assert 'checked_page_piece_is_bounded' in {r['name'] for r in receipt['invariants']}
    assert 'checked_piece_uses_bounded_count' in {r['name'] for r in receipt['properties']}
    assert 'checked_page_piece_accepts_span' in {r['name'] for r in receipt['properties']}
    previous = {path: path.read_bytes() for path in
                [*(project.products / output for output in project.outputs),
                 *(project.products / '.receipts' / (target + '.toml') for target in project.targets)]}
    project.run('audit')
    assert all(path.read_bytes() == value for path, value in previous.items())
    print('PASS: actual guest products, numeric invariant inventory and fresh native audit', flush=True)
    proof = project.source / 'guest_memory.exp'
    original_proof = proof.read_text()
    proof.write_text(original_proof.replace('checked_page_piece_is_bounded', 'unregistered_piece_bound'))
    project.run('build', 'required invariant')
    assert all(path.read_bytes() == value for path, value in previous.items())
    proof.write_text(original_proof)
    print('PASS: bounded page-piece invariant is required before publication', flush=True)
    source = project.source / 'guest_memory.soma'
    original = source.read_text()
    cases = [
        ('oversized count', 'Z.min (CheckedArithmetic.length range)',
         'Z.max (CheckedArithmetic.length range)', 'checked_page_piece_is_bounded'),
        ('unused checked count', '| Some (_,count) => (add position count,count)',
         '| Some (_,count) => (add position count,4096%uint63)', 'checked_piece_uses_bounded_count'),
    ]
    for label, before, after, theorem in cases:
        assert original.count(before) == 1
        source.write_text(original.replace(before, after))
        result = project.run('build', 'Error:')
        start = original_proof[:original_proof.index('Theorem ' + theorem)].count('\n') + 1
        end = original_proof[:original_proof.index('Qed.', original_proof.index('Theorem ' + theorem))].count('\n') + 1
        assert any(start <= int(line) <= end for line in re.findall(r'guest_memory\.exp", line (\d+)',
                   result.stdout + result.stderr)), result.stdout + result.stderr
        assert all(path.read_bytes() == value for path, value in previous.items())
        source.write_text(original)
        print('PASS: ' + theorem + ' rejects ' + label + '; publication/receipt unchanged', flush=True)
    # Deliberately make the numeric invariant vacuous, and provide its valid
    # trivial proof. The required completeness result must still reject this.
    start = original.index('Definition checked_page_piece position stop :=')
    end = original.index('Definition piece_window', start)
    source.write_text(original[:start] +
        'Definition checked_page_piece (position stop : PrimInt63.int) : option (Z * PrimInt63.int) := None.\n' +
        original[end:])
    theorem = 'checked_page_piece_is_bounded'
    start = original_proof.index('Proof.', original_proof.index('Theorem ' + theorem))
    end = original_proof.index('Qed.', start) + len('Qed.')
    vacuous = original_proof[:start] + 'Proof. intros position stop size encoded Read. discriminate. Qed.' + original_proof[end:]
    proof.write_text(vacuous)
    result = project.run('build', 'Error:')
    theorem = 'checked_page_piece_accepts_span'
    start = vacuous[:vacuous.index('Theorem ' + theorem)].count('\n') + 1
    end = vacuous[:vacuous.index('Qed.', vacuous.index('Theorem ' + theorem))].count('\n') + 1
    assert any(start <= int(line) <= end for line in re.findall(r'guest_memory\.exp", line (\d+)',
               result.stdout + result.stderr)), result.stdout + result.stderr
    assert all(path.read_bytes() == value for path, value in previous.items())
    print('PASS: required completeness rejects always-None helper despite a valid vacuous bound proof', flush=True)
