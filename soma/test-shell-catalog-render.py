#!/usr/bin/env python3
"""Corruption/shape guards for the same-unit catalog compiler bridge."""
from pathlib import Path
import copy
import importlib.util
import json
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("renderer", ROOT / "soma/render-shell-catalog.py")
renderer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(renderer)

class RendererTests(unittest.TestCase):
    def test_actual_product_renders_idempotently_without_touching_other_regions(self):
        shell = (ROOT / "unikernel/lx/shell.ml").read_text()
        values = renderer.audited_declarations()
        self.assertEqual(renderer.rendered(shell, values), shell)
        # Distinct prefixes/suffixes and the unrelated middle region stay exact.
        for name in renderer.NAMES:
            expression = values[name].split("=\n", 1)[1]
            product = (ROOT / "unikernel/lx/shell_catalog.ml").read_text()
            self.assertIn(expression, product)
        annotated = "(* prefix sentinel *)\n" + shell + "\n(* suffix sentinel *)"
        self.assertEqual(renderer.rendered(annotated, values), annotated)

    def test_rejects_executable_or_changed_constant_syntax(self):
        for bad in ['f ()', 'List.map f ["sh"]', '"sh" :: next', '("sh" :: []) @ []',
                    '"sh" :: []; failwith "x"', '"sh" :: (let x=[] in x)',
                    '"sh" :: ("sh" :: [])', '[]', '"" :: []', '"bad\\x20name" :: []',
                    '"x y" :: []', '("sh" :: []', '"sh" :: [] extra']:
            with self.subTest(bad=bad), self.assertRaises(renderer.CatalogError):
                renderer.static_names(bad)

    def test_rejects_missing_duplicate_or_retyped_exports(self):
        product = (ROOT / "unikernel/lx/shell_catalog.ml").read_text()
        for changed in [product.replace('let builtins =', 'let renamed ='),
                        product + '\nlet builtins = "x" :: []\n',
                        product.replace('val builtins : string list', 'val builtins : other'),
                        product.replace('"sh" ::', 'identity "sh" ::', 1)]:
            with self.subTest(changed=changed[:30]), self.assertRaises(renderer.CatalogError):
                renderer.declarations(changed)

    def test_audit_authenticates_sources_products_contract_set_and_assumptions(self):
        paths = ['soma/shell_catalog.soma', 'soma/shell_catalog.exp',
                 'unikernel/lx/shell_catalog.ml', 'unikernel/lx/shell_catalog.mli',
                 'build/soma-shell_catalog.json']
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for relative in paths:
                path = root / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes((ROOT / relative).read_bytes())
            renderer.audited_declarations(root)
            for relative in paths[:-1]:
                path = root / relative
                original = path.read_bytes()
                path.write_bytes(original + b'\n(* changed *)\n')
                with self.subTest(relative=relative), self.assertRaises(renderer.CatalogError):
                    renderer.audited_declarations(root)
                path.write_bytes(original)
            path = root / paths[-1]
            original = json.loads(path.read_text())
            for key, value in [('assumptions', ['unexpected']), ('properties', {}),
                               ('source', {}), ('products', {})]:
                bad = copy.deepcopy(original)
                bad[key] = value
                path.write_text(json.dumps(bad))
                with self.subTest(key=key), self.assertRaises(renderer.CatalogError):
                    renderer.audited_declarations(root)
            path.write_text('{broken')
            with self.assertRaises(renderer.CatalogError):
                renderer.audited_declarations(root)

    def test_rejects_a_rehashed_product_with_the_wrong_names(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for relative in ['soma/shell_catalog.soma', 'soma/shell_catalog.exp',
                             'unikernel/lx/shell_catalog.ml', 'unikernel/lx/shell_catalog.mli',
                             'build/soma-shell_catalog.json']:
                path = root / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes((ROOT / relative).read_bytes())
            path = root / 'unikernel/lx/shell_catalog.ml'
            path.write_text(path.read_text().replace('"sh" ::', '"unexpected" ::', 1))
            manifest = root / 'build/soma-shell_catalog.json'
            data = json.loads(manifest.read_text())
            data['products']['shell_catalog.ml'] = renderer.digest(path.read_bytes())
            manifest.write_text(json.dumps(data))
            with self.assertRaisesRegex(renderer.CatalogError, 'disagrees'):
                renderer.audited_declarations(root)

    def test_requires_unique_ordered_regions_and_unique_public_definitions(self):
        shell = (ROOT / "unikernel/lx/shell.ml").read_text()
        values = renderer.audited_declarations()
        for name in renderer.NAMES:
            begin, end = renderer.BEGIN.format(name=name), renderer.END.format(name=name)
            for bad in [shell.replace(begin, ''), shell.replace(end, ''), shell + begin,
                        shell.replace(begin, 'TEMP').replace(end, begin).replace('TEMP', end),
                        shell + '\nlet ' + name + ' = []\n']:
                with self.subTest(name=name), self.assertRaises(renderer.CatalogError):
                    renderer.rendered(bad, values)

if __name__ == '__main__':
    unittest.main()
