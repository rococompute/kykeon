"""Marker-free whole-unit publication through Soma's native assembler.

Python checks proof/origin metadata and supplies a closed input inventory.
Ordering belongs to soma-units.toml; source publication belongs to Soma.
The read-only audit independently checks whole-byte coverage.
"""
from __future__ import annotations
import argparse
import hashlib
import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
import tomllib

ROOT = Path(__file__).resolve().parents[1]


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def layout(root=ROOT):
    config = tomllib.loads((root / 'soma-units.toml').read_text())
    if set(config) != {'format', 'units'} or type(config['format']) is not int or config['format'] != 1:
        raise ValueError('unsupported whole-unit layout')
    outputs = set()
    for name, unit in config['units'].items():
        if set(unit) != {'output', 'parts'} or not unit['parts']:
            raise ValueError('invalid unit layout: ' + name)
        path = Path(unit['output'])
        if path.is_absolute() or '..' in path.parts or path.suffix not in {'.ml', '.mli'} or str(path) in outputs:
            raise ValueError('invalid/conflicting unit output: ' + name)
        outputs.add(str(path))
        seen = set()
        for part in unit['parts']:
            if set(part) == {'whitespace'}:
                if not isinstance(part['whitespace'], str) or part['whitespace'].strip(' \t\r\n'):
                    raise ValueError('source text is not allowed in a unit layout')
            elif set(part) == {'owner', 'product'}:
                if any(not isinstance(part[k], str) or Path(part[k]).name != part[k] for k in part):
                    raise ValueError('invalid whole product reference')
                if part['product'] in seen:
                    raise ValueError('duplicate whole product in unit: ' + name)
                seen.add(part['product'])
            else:
                raise ValueError('invalid whole-unit part')
    return config['units']


def authenticated(root=ROOT, units=None):
    """Check original theorem/assumption policy and recursively whole artifacts."""
    generator = load('unit_generation', root / 'soma/generate-allocator.py')
    policy = load('unit_policy', root / 'soma/audit-production.py')
    selected = layout(root)
    if units is not None:
        selected = {name: selected[name] for name in units}
    owners = {p['owner'] for u in selected.values() for p in u['parts'] if 'owner' in p}
    receipts = {}
    pending = list(owners)
    while pending:
        owner = pending.pop()
        if owner in receipts:
            continue
        if owner not in generator.MODULES:
            raise ValueError('unregistered product owner: ' + owner)
        receipt = json.loads((root / 'build' / ('soma-' + owner + '.json')).read_text())
        _, required, trusted = generator.MODULES[owner]
        invariants = generator.INVARIANT_PROPERTIES.get(owner, set())
        trusted = trusted | policy.verified_policy_trust(generator, root, owner, receipt)
        if set(receipt['properties']) != required | invariants or set(receipt['assumptions']) - trusted:
            raise ValueError('unit proof/assumption policy differs: ' + owner)
        if invariants and (receipt.get('invariant_count') != len(invariants) or
                receipt.get('invariants') != {n: receipt['properties'][n] for n in invariants}):
            raise ValueError('unit invariant inventory differs: ' + owner)
        for section, base in [('source', root / 'soma'), ('products', root / 'unikernel/lx')]:
            for filename, digest in receipt[section].items():
                path = base / filename
                if Path(filename).name != filename or path.is_symlink() or hashlib.sha256(path.read_bytes()).hexdigest() != digest:
                    raise ValueError('unit ' + section + ' hash differs: ' + filename)
        receipts[owner] = receipt
        pending.extend(p['owner'] for pieces in receipt['product_origins'].values()
                       for p in pieces if p['kind'] == 'receipt')
    generator.artifact_origin.audit(root, receipts)
    for unit in selected.values():
        for p in unit['parts']:
            if 'product' in p and p['product'] not in receipts[p['owner']]['products']:
                raise ValueError('product does not belong to declared owner: ' + p['product'])
    return selected, receipts


def materialize(root, unit):
    # Independent audit reconstruction, using complete authenticated products.
    return b''.join(p['whitespace'].encode() if 'whitespace' in p else
                    (root / 'unikernel/lx' / p['product']).read_bytes() for p in unit['parts'])


def checked(root=ROOT):
    units, _ = authenticated(root)
    for name, unit in units.items():
        check_unit(root, name, unit, (root / unit['output']).read_bytes())
    return units


def check_unit(root, name, unit, data):
    if data != materialize(root, unit):
        raise ValueError('complete unit differs from ordered whole products: ' + name)


def checked_fragments(text, fragments):
    """Legacy read-only shape checks; never edit or introduce region markers."""
    if isinstance(fragments, str):
        fragments = [fragments]
    elif isinstance(fragments, dict):
        fragments = fragments.values()
    end = 0
    for fragment in fragments:
        if not fragment or text.count(fragment) != 1:
            raise ValueError('expected one complete authenticated fragment')
        start = text.index(fragment)
        if start < end:
            raise ValueError('authenticated fragment order differs')
        end = start + len(fragment)
    return text


def main(defaults):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write', action='store_true')
    parser.add_argument('--part', choices=['shell', 'image'])
    args = parser.parse_args()
    names = (['shell' if args.part == 'shell' else 'kernel'] if args.part else defaults)
    units, receipts = authenticated(ROOT, names)
    generator = load('unit_writer', ROOT / 'soma/generate-allocator.py')
    # Metadata only: Python neither constructs nor publishes OCaml bytes.
    sources = {}
    for owner, receipt in receipts.items():
        for section, directory in [('source', 'soma'), ('products', 'unikernel/lx')]:
            for name, digest in receipt[section].items():
                sources[directory + '/' + name] = digest
        path = 'build/soma-' + owner + '.json'
        sources[path] = hashlib.sha256((ROOT / path).read_bytes()).hexdigest()
    lines = ['format = 1', 'config-sha256 = ' + json.dumps(hashlib.sha256((ROOT / 'soma-units.toml').read_bytes()).hexdigest()), '[sources]']
    lines.extend(json.dumps(path) + ' = ' + json.dumps(digest) for path, digest in sorted(sources.items()))
    products = {}
    for unit in units.values():
        for p in unit['parts']:
            if 'product' not in p:
                continue
            name, owner = p['product'], p['owner']
            value = {'owner': owner, 'path': 'unikernel/lx/' + name,
                     'sha256': receipts[owner]['products'][name]}
            if name in products and products[name] != value:
                raise ValueError('shared product ownership differs: ' + name)
            products[name] = value
    for name, product in products.items():
        lines.append('[products.' + json.dumps(name) + ']')
        lines.extend(key + ' = ' + json.dumps(value) for key, value in product.items())
    with tempfile.NamedTemporaryFile(mode='w', dir=ROOT / 'build', prefix='soma-units-', suffix='.toml', delete=False) as stream:
        manifest = Path(stream.name)
        stream.write('\n'.join(lines) + '\n')
    try:
        command = [generator.compiler(), 'project', 'assemble', '--config', str(ROOT / 'soma-units.toml'), '--inventory', str(manifest)]
        for name in units:
            command += ['--unit', name]
        if not args.write:
            command += ['--check']
        subprocess.run(command, check=True)
    finally:
        manifest.unlink()


if __name__ == '__main__':
    main(['kernel', 'shell'])
