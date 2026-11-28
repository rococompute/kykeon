#!/usr/bin/env python3
"""Numeric futex obligations at the actual producer and Native executor."""
import re
import shutil
import subprocess
import tomllib

from native_project_test import NativeProject, ROOT


with NativeProject('kernel_lifecycle.ml', 'kernel_lifecycle.mli') as project:
    project.baseline()
    receipt = tomllib.loads((project.native('kernel_lifecycle') / 'verification.toml').read_text())
    required = {'futex_scan_history_bounds_requested_wakes',
                'actual_futex_scan_bounds_requested_wakes',
                'actual_futex_scan_prefix_bounds_requested_wakes',
                'actual_futex_wake_loop_is_total',
                'actual_futex_wake_entry_is_total'}
    assert required <= {row['name'] for row in receipt['invariants']}
    expected = {'Corelib.Numbers.Cyclic.Int63.PrimInt63.int',
                'Corelib.Numbers.Cyclic.Int63.Sint63Axioms.leb_spec'}
    expected.update('Corelib.Numbers.Cyclic.Int63.Uint63Axioms.' + name
                    for name in ['add_spec', 'sub_spec', 'ltb_spec'])
    assert set(receipt['used-assumptions']) == expected, receipt['used-assumptions']
    for row in receipt['invariants']:
        assert set(row['assumptions']) == (expected if row['name'] in required else
                                          {'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}), row
    print('PASS: required producer futex numeric contracts, exact existing laws, fresh audit and unchanged runtime',
          flush=True)

    proof = project.source / 'kernel_lifecycle.exp'
    original_proof = proof.read_text()
    for invariant in sorted(required):
        proof.write_text(original_proof.replace(invariant, 'unregistered_' + invariant))
        project.run('build', 'required invariant')
        project.assert_unchanged()
        proof.write_text(original_proof)
        print('PASS: mandatory ' + invariant + ' cannot be omitted before publication', flush=True)

    source = project.source / 'kernel_lifecycle.soma'
    original = source.read_text()
    law = 'Corelib.Numbers.Cyclic.Int63.Uint63Axioms.add_spec; '
    assert original.count(law) == 1
    source.write_text(original.replace(law, ''))
    project.run('build', 'Uint63Axioms.add_spec')
    project.assert_unchanged()
    source.write_text(original)
    print('PASS: omitting a needed primitive law fails before publication', flush=True)

    policy = project.source / 'kernel_policy.soma'
    original_policy = policy.read_text()
    begin = original_proof.index('Lemma futex_increment_below_signed_limit')
    end = original_proof.index('Qed.', begin)
    first = original_proof[:begin].count('\n') + 1
    last = original_proof[:end].count('\n') + 1
    for name, before, after in [
        ('backward machine increments', 'Definition add := PrimInt63.add.',
         'Definition add := PrimInt63.sub.'),
        ('unsigned limit comparison', 'Definition le := PrimInt63.lesb.',
         'Definition le := PrimInt63.leb.'),
    ]:
        assert original_policy.count(before) == 1
        policy.write_text(original_policy.replace(before, after))
        result = project.run('build', 'Error:')
        detail = result.stdout + result.stderr
        assert any(first <= int(line) <= last for line in
                   re.findall(r'kernel_lifecycle\.exp", line (\d+)', detail)), detail
        project.assert_unchanged()
        policy.write_text(original_policy)
        print('PASS: new numeric obligation rejects ' + name + ' after earlier proofs pass',
              flush=True)

    before = '| Lifecycle_done value => Native.Return (Native.Finish value)'
    after = '| Lifecycle_done value => Native.Return (Native.Continue (Lifecycle_done value))'
    assert original.count(before) == 1
    source.write_text(original.replace(before, after))
    result = project.run('build', 'Error:')
    begin = original_proof.index('Lemma futex_done_loop_is_total')
    end = original_proof.index('Qed.', begin)
    first = original_proof[:begin].count('\n') + 1
    last = original_proof[:end].count('\n') + 1
    assert any(first <= int(line) <= last for line in
               re.findall(r'kernel_lifecycle\.exp", line (\d+)', result.stdout + result.stderr)), result.stdout + result.stderr
    project.assert_unchanged()
    source.write_text(original)
    print('PASS: actual spinning Native done-step fails the new total-correctness proof after trace/numeric proofs pass',
          flush=True)

    before = '(fun unit_step => Native.Loop (execution_step ops unit_step) initial)'
    after = '(fun unit_step => Native.Loop (fun state => Native.Return (Native.Continue state)) initial)'
    assert original.count(before) == 1
    source.write_text(original.replace(before, after))
    result = project.run('build', 'Error:')
    begin = original_proof.index('Theorem actual_futex_wake_entry_is_total')
    end = original_proof.index('Qed.', begin)
    first = original_proof[:begin].count('\n') + 1
    last = original_proof[:end].count('\n') + 1
    assert any(first <= int(line) <= last for line in
               re.findall(r'kernel_lifecycle\.exp", line (\d+)', result.stdout + result.stderr)), result.stdout + result.stderr
    project.assert_unchanged()
    source.write_text(original)
    print('PASS: spinning actual Export driver fails the entry proof after trace, numeric and loop proofs pass',
          flush=True)

    runtime = project.root / 'runtime'
    runtime.mkdir()
    extracted = project.native('kernel_lifecycle')
    for name in ['soma_nat.ml', 'soma_effect.ml', 'soma_handles.ml', 'uint63.ml',
                 'soma_word64.ml', 'float64.ml', 'prog.ml', 'prog.mli']:
        shutil.copyfile(extracted / name, runtime / name)
    shutil.copyfile(ROOT / 'unikernel/lx/test/futex_wake_bounds.ml', runtime / 'check.ml')
    for backend in ['ocamlopt', 'ocamlc']:
        args = ['opam', 'exec', '--switch=kykeon', '--', 'ocamlfind', backend,
                '-w', '-a', '-package', 'lwt', '-linkpkg',
                'soma_nat.ml', 'soma_effect.ml', 'soma_handles.ml', 'uint63.ml',
                'soma_word64.ml', 'float64.ml', 'prog.mli', 'prog.ml', 'check.ml',
                '-o', 'check-' + backend]
        result = subprocess.run(args, cwd=runtime, capture_output=True, text=True)
        assert result.returncode == 0, result.stdout + result.stderr
        subprocess.run([str(runtime / ('check-' + backend))], check=True, cwd=runtime)
