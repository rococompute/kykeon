#!/usr/bin/env python3
"""The independent auditor must reject missing/stale or enlarged proof dependencies."""
from copy import deepcopy
import importlib.util
import json
from pathlib import Path
import tempfile

ROOT = Path(__file__).resolve().parents[1]

def load(name, file):
    spec = importlib.util.spec_from_file_location(name, file)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def main():
    generator = load('generation', ROOT / 'soma/generate-allocator.py')
    auditor = load('production_audit', ROOT / 'soma/audit-production.py')
    for module, policy in generator.RECORD_VIEW_POLICIES.items():
        parent = json.loads((ROOT / ('build/soma-' + policy + '.json')).read_text())
        child = json.loads((ROOT / ('build/soma-' + module + '.json')).read_text())
        with tempfile.TemporaryDirectory(prefix='kykeon-policy-audit-') as directory:
            root = Path(directory)
            (root / 'build').mkdir()
            file = root / ('build/soma-' + policy + '.json')
            file.write_text(json.dumps(parent))
            assert auditor.verified_policy_trust(generator, root, module, child) == set(parent['assumptions'])
            for case in ('missing', 'proof', 'interface', 'source', 'parent-proof', 'parent-assumptions'):
                changed_child, changed_parent = deepcopy(child), deepcopy(parent)
                dependency = changed_child['verified_policy_dependencies'][policy]
                if case == 'missing':
                    del changed_child['verified_policy_dependencies']
                elif case == 'proof':
                    key = next(iter(dependency['properties']))
                    dependency['properties'][key]['witness'] = '0' * 64
                elif case == 'interface':
                    dependency['interface'] = '0' * 64
                elif case == 'source':
                    key = next(iter(dependency['source']))
                    dependency['source'][key] = '0' * 64
                elif case == 'parent-proof':
                    key = next(iter(changed_parent['properties']))
                    del changed_parent['properties'][key]
                    dependency['properties'] = changed_parent['properties']
                else:
                    changed_parent['assumptions'].append('Unapproved.new_law')
                    dependency['assumptions'] = changed_parent['assumptions']
                file.write_text(json.dumps(changed_parent))
                try:
                    auditor.verified_policy_trust(generator, root, module, changed_child)
                except ValueError as error:
                    assert 'verified policy dependency audit differs' in str(error)
                else:
                    raise AssertionError((module, case, 'accepted invalid dependency snapshot'))
                print('PASS:', module, case, 'rejected by the independent auditor')
            # Unrelated producers cannot acquire any allowance through an extra snapshot.
            try:
                auditor.verified_policy_trust(generator, root, 'kernel_public_ret_root', child)
            except ValueError as error:
                assert 'unexpected verified policy dependency' in str(error)
            else:
                raise AssertionError('unregistered dependency allowance accepted')


if __name__ == '__main__':
    main()
