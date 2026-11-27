#!/usr/bin/env python3
"""Complete-unit ownership replaces obsolete source-comment boundaries."""
from pathlib import Path
import hashlib
import re
import tempfile
import unittest
import unit_layout

ROOT = Path(__file__).resolve().parents[1]


class WholeUnitTests(unittest.TestCase):
    def test_complete_units_and_order(self):
        units = unit_layout.checked(ROOT)
        for name, unit in units.items():
            data = (ROOT / unit['output']).read_bytes()
            self.assertNotIn(b'BEGIN SOMA GENERATED', data)
            self.assertNotIn(b'END SOMA GENERATED', data)
            pieces = [p for p in unit['parts'] if 'product' in p]
            first = (ROOT / 'unikernel/lx' / pieces[0]['product']).read_bytes()
            second = (ROOT / 'unikernel/lx' / pieces[1]['product']).read_bytes()
            changed = data.replace(first, b'SWAP_ARTIFACT', 1).replace(second, first, 1).replace(b'SWAP_ARTIFACT', second, 1)
            variants = [data[1:], data[:-1], data + b'\nlet sneaky = ()\n',
                        b'(* prefix outside ownership *)\n' + data,
                        data.replace(first, b'', 1), data + first, changed]
            for bad in variants:
                with self.subTest(unit=name), self.assertRaises(ValueError):
                    unit_layout.check_unit(ROOT, name, unit, bad)

    def test_layout_rejects_text_partial_references_duplicates_and_conflicts(self):
        source = (ROOT / 'soma-units.toml').read_text()
        mutations = [source.replace('format = 1', 'format = 2'),
                     source.replace('whitespace = "\\n\\n"', 'whitespace = "let injected = ()"', 1),
                     source.replace('kernel_log_source_root.rendered', '../escape.rendered', 1),
                     source.replace('unikernel/lx/shell.ml', 'unikernel/lx/kernel.ml'),
                     source.replace('{ owner = "kernel_logger_root", product = "kernel_logger_root.rendered" }',
                                    '{ owner = "kernel_log_source_root", product = "kernel_log_source_root.rendered" }')]
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            for text in mutations:
                (root / 'soma-units.toml').write_text(text)
                with self.assertRaises(ValueError):
                    unit_layout.layout(root)

    def test_validation_leaves_production_unchanged(self):
        paths = [ROOT / 'unikernel/lx' / (name + '.ml') for name in ['kernel', 'shell']]
        before = [hashlib.sha256(p.read_bytes()).hexdigest() for p in paths]
        unit_layout.checked(ROOT)
        self.assertEqual(before, [hashlib.sha256(p.read_bytes()).hexdigest() for p in paths])

    def test_frozen_harness_uses_authenticated_native_spans(self):
        projection = unit_layout.load('markerless_test_projection', ROOT / 'unikernel/lx/test/markerless_projection.py')
        for name in ['kernel', 'shell']:
            path = ROOT / 'unikernel/lx' / (name + '.ml')
            view = projection.read_source(path)
            restored = re.sub(r'(?m)^\(\* (?:BEGIN|END) SOMA GENERATED [^\r\n]* \*\)\n', '', view)
            self.assertEqual(restored, path.read_text())
            with tempfile.TemporaryDirectory() as temporary:
                copied = Path(temporary) / path.name
                copied.write_bytes(path.read_bytes() + b'\n')
                Path(str(copied) + '.soma-parts.toml').write_bytes(Path(str(path) + '.soma-parts.toml').read_bytes())
                with self.assertRaisesRegex(ValueError, 'stale native'):
                    projection.read_source(copied)


if __name__ == '__main__':
    unittest.main()
