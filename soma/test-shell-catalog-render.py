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

def audited_paths():
    receipt = json.loads((ROOT / 'build/soma-shell_catalog.json').read_text())
    products = ['shell_catalog.ml', 'shell_catalog.mli',
                'shell_catalog_native_literal_declarations.manifest', 'shell_catalog_native_abi.manifest']
    products += [name for name in receipt['products'] if '.declaration' in name]
    return ['soma/shell_catalog.soma', 'soma/shell_catalog.exp'] + [
        'unikernel/lx/' + name for name in products] + ['build/soma-shell_catalog.json']

def copy_audit(root):
    for relative in audited_paths():
        path = root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes((ROOT / relative).read_bytes())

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
            self.assertIn(values[name], product)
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
        paths = audited_paths()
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
            copy_audit(root)
            path = root / 'unikernel/lx/shell_catalog.ml'
            path.write_text(path.read_text().replace('"sh" ::', '"unexpected" ::', 1))
            manifest = root / 'build/soma-shell_catalog.json'
            data = json.loads(manifest.read_text())
            data['products']['shell_catalog.ml'] = renderer.digest(path.read_bytes())
            manifest.write_text(json.dumps(data))
            with self.assertRaisesRegex(renderer.CatalogError, 'disagrees'):
                renderer.audited_declarations(root)

    def test_rejects_rehashed_declaration_corruption(self):
        for case in ['value', 'extra_code', 'name', 'signature', 'input', 'identity', 'contract', 'filename', 'inventory', 'malformed']:
            with self.subTest(case=case), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                copy_audit(root)
                receipt_path = root / 'build/soma-shell_catalog.json'
                receipt = json.loads(receipt_path.read_text())
                metadata = root / 'unikernel/lx/shell_catalog_native_literal_declarations.manifest'
                lines = metadata.read_text().splitlines()
                rows = [renderer.shlex.split(line) for line in lines[1:]]
                row = rows[0]
                if case in ['value', 'extra_code', 'name', 'signature']:
                    suffix, index = ('-interface', 7) if case == 'signature' else ('', 6)
                    path = root / 'unikernel/lx' / (row[5] + suffix)
                    text = path.read_text()
                    if case == 'value': text = text.replace('"sh" ::', '"unexpected" ::', 1)
                    elif case == 'extra_code': text += 'let sneaky = failwith "side effect"\n'
                    elif case == 'name': text = text.replace('let builtins =', 'let renamed =')
                    else: text = text.replace('string list', 'bool list')
                    path.write_text(text)
                    row[index] = renderer.digest(path.read_bytes())
                    receipt['products'][path.name] = row[index]
                elif case == 'input': row[8] = '0' * 64
                elif case == 'identity': row[10] = '0' * 64
                elif case == 'contract': row[11] = '0' * 64
                elif case == 'filename': row[5] = '../escape.declaration'
                elif case == 'inventory': rows.reverse()
                metadata.write_text(lines[0] + '\n' + '\n'.join(' '.join(renderer.shlex.quote(value) for value in item) for item in rows) + '\n')
                if case == 'malformed': metadata.write_text('soma-native-literal-declarations-v1\n"unclosed\n')
                receipt['products'][metadata.name] = renderer.digest(metadata.read_bytes())
                receipt_path.write_text(json.dumps(receipt))
                with self.assertRaises(renderer.CatalogError):
                    renderer.audited_declarations(root)

    def test_requires_complete_ordered_artifacts_and_unique_public_definitions(self):
        shell = (ROOT / "unikernel/lx/shell.ml").read_text()
        values = renderer.audited_declarations()
        for name in renderer.NAMES:
            declaration = values[name]
            for bad in [shell.replace(declaration, '', 1), shell + declaration,
                        shell.replace(declaration, declaration[:-2], 1),
                        shell + '\nlet ' + name + ' = []\n']:
                with self.subTest(name=name), self.assertRaises(renderer.CatalogError):
                    renderer.rendered(bad, values)
        first, second = (values[name] for name in renderer.NAMES)
        changed = shell.replace(first, 'SWAP_CATALOG').replace(second, first).replace('SWAP_CATALOG', second)
        with self.assertRaises(renderer.CatalogError):
            renderer.rendered(changed, values)

if __name__ == '__main__':
    unittest.main()
