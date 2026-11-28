#!/usr/bin/env python3
"""Frozen harnesses consume complete native Soma project source maps."""
from copy import deepcopy
from hashlib import sha256
import importlib.util
from pathlib import Path
import re
import tempfile
import tomllib
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('projection', ROOT / 'unikernel/lx/test/markerless_projection.py')
projection = importlib.util.module_from_spec(spec)
spec.loader.exec_module(projection)


class WholeUnitTests(unittest.TestCase):
    def test_frozen_selections_roundtrip_without_changing_sources(self):
        for name in ('kernel', 'shell'):
            path = ROOT / 'unikernel/lx' / (name + '.ml')
            before = path.read_bytes()
            receipt = tomllib.loads(Path(str(path) + '.soma-parts.toml').read_text())
            self.assertEqual(receipt['config-sha256'], sha256((ROOT / 'kykeon.build.toml').read_bytes()).hexdigest())
            self.assertEqual(receipt['unit-receipt-sha256'], sha256((path.parent / '.receipts' / (name + '.toml')).read_bytes()).hexdigest())
            view = projection.read_source(path)
            restored = re.sub(r'(?m)^\(\* (?:BEGIN|END) SOMA GENERATED [^\r\n]* \*\)\n', '', view)
            self.assertEqual(restored, before.decode())
            self.assertEqual(path.read_bytes(), before)

    def test_rejects_added_removed_reordered_or_unowned_source(self):
        for name in ('kernel', 'shell'):
            path = ROOT / 'unikernel/lx' / (name + '.ml')
            data = path.read_bytes()
            receipt = tomllib.loads(Path(str(path) + '.soma-parts.toml').read_text())
            sizes = [p['size'] for p in receipt['parts'] if 'artifact' in p]
            variants = [data[1:], data[:-1], data + b'\nlet sneaky = ()\n',
                        b'(* prefix outside ownership *)\n' + data,
                        data[sizes[0]:] + data[:sizes[0]]]
            with tempfile.TemporaryDirectory() as temporary:
                copied = Path(temporary) / path.name
                Path(str(copied) + '.soma-parts.toml').write_bytes(Path(str(path) + '.soma-parts.toml').read_bytes())
                for variant in variants:
                    copied.write_bytes(variant)
                    with self.subTest(unit=name), self.assertRaisesRegex(ValueError, 'stale native'):
                        projection.read_source(copied)

    def test_rejects_invalid_native_spans_even_with_matching_unit_hash(self):
        for name in ('kernel', 'shell'):
            path = ROOT / 'unikernel/lx' / (name + '.ml')
            receipt = tomllib.loads(Path(str(path) + '.soma-parts.toml').read_text())
            for case in ('format', 'output', 'size', 'oversize', 'boolean-size', 'hash', 'duplicate', 'missing', 'padding'):
                altered = deepcopy(receipt)
                parts = [p for p in altered['parts'] if 'artifact' in p]
                if case == 'format': altered['format'] = 2
                elif case == 'output': altered['output'] = 'another.ml'
                elif case == 'size': parts[0]['size'] = -1
                elif case == 'oversize': parts[0]['size'] = path.stat().st_size + 1
                elif case == 'boolean-size': parts[0]['size'] = True
                elif case == 'hash': parts[0]['sha256'] = '0' * 64
                elif case == 'duplicate': parts[1]['artifact'] = parts[0]['artifact']
                elif case == 'missing': altered['parts'].pop()
                else: next(p for p in altered['parts'] if 'whitespace' in p)['whitespace'] = '\v'
                with self.subTest(unit=name, case=case), patch.object(projection.tomllib, 'loads', return_value=altered):
                    with self.assertRaises(ValueError):
                        projection.read_source(path)


if __name__ == '__main__':
    unittest.main()
