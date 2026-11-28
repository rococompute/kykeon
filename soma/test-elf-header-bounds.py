#!/usr/bin/env python3
"""Check actual ELF-row proofs while preserving every runtime artifact."""
import re
import shutil
import subprocess
import tomllib

from native_project_test import NativeProject, ROOT

with NativeProject('elf_header.ml', 'elf_header.mli') as project:
    project.baseline()
    receipt = tomllib.loads((project.native('elf_header') / 'verification.toml').read_text())
    required = {'actual_table_row_reads_are_in_bounds', 'table_index_advances_without_wrap'}
    assert {row['name'] for row in receipt['invariants']} == required
    expected = {'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}
    expected.update('Corelib.Numbers.Cyclic.Int63.Uint63Axioms.' + name
                    for name in ['add_spec', 'mul_spec', 'sub_spec', 'ltb_spec', 'eqb_correct'])
    assert set(receipt['used-assumptions']) == expected, receipt
    inventories = {row['name']: set(row['assumptions']) for row in receipt['invariants']}
    assert inventories['actual_table_row_reads_are_in_bounds'] == expected
    assert inventories['table_index_advances_without_wrap'] == expected - {
        'Corelib.Numbers.Cyclic.Int63.Uint63Axioms.mul_spec',
        'Corelib.Numbers.Cyclic.Int63.Uint63Axioms.eqb_correct'}
    print('PASS: producer ELF read-tree bounds, nonwrapping index and exact existing laws; runtime bytes unchanged',
          flush=True)

    proof = project.source / 'elf_header.exp'
    original_proof = proof.read_text()
    for invariant in sorted(required):
        proof.write_text(original_proof.replace(invariant, 'unregistered_' + invariant))
        project.run('build', 'required invariant')
        project.assert_unchanged()
        proof.write_text(original_proof)
        print('PASS: mandatory ' + invariant + ' cannot be omitted', flush=True)

    source = project.source / 'elf_header.soma'
    original = source.read_text()
    law = 'Corelib.Numbers.Cyclic.Int63.Uint63Axioms.mul_spec; '
    assert original.count(law) == 1
    source.write_text(original.replace(law, ''))
    project.run('build', 'Uint63Axioms.mul_spec')
    project.assert_unchanged()
    source.write_text(original)
    print('PASS: omitted multiplication law fails before publication', flush=True)

    def rejects(file, original_text, before, after, theorem):
        assert original_text.count(before) == 1, before
        file.write_text(original_text.replace(before, after))
        result = project.run('build', 'Error:')
        begin = original_proof.index(theorem)
        end = original_proof.index('Qed.', begin)
        first = original_proof[:begin].count('\n') + 1
        last = original_proof[:end].count('\n') + 1
        detail = result.stdout + result.stderr
        assert not re.search(r'interrupt|timed out|timeout', detail, re.I), detail
        assert any(first <= int(line) <= last for line in
                   re.findall(r'elf_header\.exp", line (\d+)', detail)), detail
        project.assert_unchanged()
        file.write_text(original_text)

    for before, after, theorem in [
        ('(add offset 40%uint63)', '(add offset 48%uint63)',
         'Theorem actual_table_row_reads_are_in_bounds'),
        ('(add index 1%uint63)', '(add index 2%uint63)',
         'Theorem actual_table_row_reads_are_in_bounds'),
        ('Definition mul := PrimInt63.mul.', 'Definition mul := PrimInt63.add.',
         'Lemma header_row_cursor_bounds'),
    ]:
        rejects(source, original, before, after, theorem)
        print('PASS: new proof rejects changed ' + before + ' after earlier proofs pass', flush=True)
    rejects(proof, original_proof, '48 <= NativeWord.signed (meta_stride meta)',
            '32 <= NativeWord.signed (meta_stride meta)', 'Lemma header_row_cursor_bounds')
    print('PASS: insufficient minimum row stride cannot establish read bounds', flush=True)

    runtime = project.root / 'runtime'
    runtime.mkdir()
    extracted = project.native('elf_header')
    for name in ['soma_nat.ml', 'soma_effect.ml', 'soma_handles.ml', 'uint63.ml',
                 'soma_word64.ml', 'float64.ml', 'prog.ml', 'prog.mli']:
        shutil.copyfile(extracted / name, runtime / name)
    shutil.copyfile(ROOT / 'unikernel/lx/test/elf_header_bounds.ml', runtime / 'check.ml')
    for backend in ['ocamlopt', 'ocamlc']:
        result = subprocess.run(['opam', 'exec', '--switch=kykeon', '--', 'ocamlfind', backend,
            '-w', '-a', '-package', 'lwt', '-linkpkg', 'soma_nat.ml', 'soma_effect.ml',
            'soma_handles.ml', 'uint63.ml', 'soma_word64.ml', 'float64.ml', 'prog.mli',
            'prog.ml', 'check.ml', '-o', 'check-' + backend], cwd=runtime, capture_output=True, text=True)
        assert result.returncode == 0, result.stdout + result.stderr
        subprocess.run([str(runtime / ('check-' + backend))], cwd=runtime, check=True)
