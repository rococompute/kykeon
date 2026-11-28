#!/usr/bin/env python3
"""Concrete boot egress Source, its real caller and native gate regression."""
import os
import subprocess
import tomllib

from native_project_test import NativeProject, ROOT

os.environ['KYKEON_BUILD_CONFIG'] = str(ROOT / 'kykeon-image.build.toml')
with NativeProject('boot_outer_services.ml') as project:
    project.run('build')
    published = project.products / 'boot_outer_services.ml'
    code = published.read_text()
    assert 'Ipaddr.V4.' not in code and 'Lx.Boot_policy.egress_policy_with' not in code
    assert 'Ipaddr.Parse_error' in code
    assert 'String.split_on_char' not in code
    native = project.root / 'egress-native'
    subprocess.run([project.compiler, 'extract', 'boot_egress.soma', '-no-soma-prelude',
                    '-o', str(native)], cwd=project.source, check=True,
                   stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    receipt = tomllib.loads((native / 'verification.toml').read_text())
    bindings = (native / 'soma_bindings.ml').read_text()
    assert 'String.contains' not in bindings and 'String.split_on_char' not in bindings
    assert 'Ipaddr.V4.' not in bindings
    assert receipt['used-assumptions'] == ['Corelib.Numbers.Cyclic.Int63.PrimInt63.int']
    assert receipt['property-count'] == 4 and receipt['invariant-count'] == 2
    subprocess.run(['opam', 'exec', '--switch=kykeon', '--', 'bash',
                    str(ROOT / 'soma/test-egress-source.sh'), str(native)], check=True)
    previous = {path: path.read_bytes() for path in
                [published, project.products / '.receipts' / (project.targets[0] + '.toml')]}
    project.run('audit')
    assert all(path.read_bytes() == value for path, value in previous.items())
    print('PASS: actual boot caller uses Source IP decisions; native build/audit and required proofs', flush=True)
    proof = project.source / 'boot_egress.exp'
    original_proof = proof.read_text()
    proof.write_text(original_proof.replace('restricted_egress_has_geometric_rule', 'unregistered_geometric_rule'))
    project.run('build', 'required invariant')
    assert all(path.read_bytes() == value for path, value in previous.items())
    proof.write_text(original_proof)
    print('PASS: imported geometric invariant is required by the production caller', flush=True)
    source = project.source / 'boot_egress.soma'
    original = source.read_text()
    mutations = [
        ('CIDR bypass', 'IPv4.contains (fst entry) parsed && port_matches (snd entry) port',
         'port_matches (snd entry) port'),
        ('port bypass', 'Some number => PrimInt63.eqb number port end', 'Some number => true end'),
        ('malformed address', '| IPv4.Failed _ => false', '| IPv4.Failed _ => true'),
    ]
    for label, before, after in mutations:
        assert original.count(before) == 1
        source.write_text(original.replace(before, after))
        project.run('build', 'Error:')
        assert all(path.read_bytes() == value for path, value in previous.items())
        source.write_text(original)
        print('PASS: proof rejects ' + label + '; prior publication/receipt survives', flush=True)
