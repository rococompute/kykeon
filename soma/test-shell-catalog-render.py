#!/usr/bin/env python3
"""Read-only regression tests for compiler-owned catalog declarations.

Publication belongs to Soma's native graph. These tests parse observations
without rendering or modifying production OCaml.
"""
from pathlib import Path
import copy
import hashlib
import json
import re
import shlex
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
NAMES = ("builtins", "shell_builtins")
TOKEN = re.compile(r'\s*(?:("[A-Za-z0-9_.:\[\]-]+")|(::)|(\[\])|([()]))')

class CatalogError(ValueError):
    pass

def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()

def static_names(expression: str) -> list[str]:
    """Accept only the extractor's cons/string/nil constant-expression grammar."""
    tokens = []
    position = 0
    while position < len(expression):
        if not expression[position:].strip():
            break
        match = TOKEN.match(expression, position)
        if match is None:
            raise CatalogError("unexpected token in extracted static list")
        tokens.append(next(value for value in match.groups() if value is not None))
        position = match.end()
    index = 0
    def take() -> str:
        nonlocal index
        if index == len(tokens):
            raise CatalogError("truncated extracted static list")
        value = tokens[index]
        index += 1
        return value
    def parse() -> list[str]:
        token = take()
        if token == "[]":
            return []
        if token == "(":
            values = parse()
            if take() != ")":
                raise CatalogError("unbalanced extracted static list")
            return values
        if not token.startswith('"') or take() != "::":
            raise CatalogError("expected literal string cons in extracted static list")
        return [token[1:-1]] + parse()
    values = parse()
    if index != len(tokens) or not values or len(set(values)) != len(values):
        raise CatalogError("nonconstant, empty or duplicate extracted catalog")
    return values

def source_names(source: str, name: str) -> list[str]:
    """Read the direct Source list, keeping it the sole catalog authority."""
    pattern = re.compile(r'^Definition ' + name + r':=\[(.*?)\]\.$', re.M | re.S)
    matches = list(pattern.finditer(source))
    if len(matches) != 1:
        raise CatalogError("unexpected Source constant definition: " + name)
    body = matches[0].group(1)
    literal = r'"[A-Za-z0-9_.:\[\]-]+"'
    if re.fullmatch(r'\s*' + literal + r'(?:\s*;\s*' + literal + r')*\s*', body) is None:
        raise CatalogError("unexpected Source catalog expression: " + name)
    values = re.findall(r'"([^"\\]+)"', body)
    if len(set(values)) != len(values):
        raise CatalogError("duplicate Source catalog name: " + name)
    return values

def declarations(product: str) -> dict[str, list[str]]:
    """Read-only validation of the complete compiler program's catalog values."""
    result = {}
    for name in NAMES:
        pattern = re.compile(r'^\(\*\* val ' + name + r' : string list \*\*\)\n\nlet ' + name + r' =\n(?P<expression>.*?)(?=\n\n\(\*\* val |\Z)', re.M | re.S)
        matches = list(pattern.finditer(product))
        if len(matches) != 1 or len(re.findall(r'^let ' + name + r'\b', product, re.M)) != 1:
            raise CatalogError("unexpected exported declaration shape: " + name)
        match = matches[0]
        result[name] = static_names(match.group("expression"))
    return result

def audited_declarations(root: Path = ROOT) -> dict[str, str]:
    try:
        manifest = json.loads((root / "build/soma-shell_catalog.json").read_text())
        source_paths = [root / "soma/shell_catalog.soma", root / "soma/shell_catalog.exp"]
        expected_sources = {path.name: digest(path.read_bytes()) for path in source_paths}
        if manifest["source"] != expected_sources or manifest["assumptions"] != []:
            raise CatalogError("catalog Source/contracts or assumptions do not match extraction audit")
        properties = set(re.findall(r'^Theorem ([A-Za-z_][A-Za-z0-9_]*)\b', source_paths[1].read_text(), re.M))
        if not properties or set(manifest["properties"]) != properties:
            raise CatalogError("catalog contracts do not match extraction audit")
        for name in ("shell_catalog.ml", "shell_catalog.mli"):
            data = (root / "unikernel/lx" / name).read_bytes()
            if digest(data) != manifest["products"][name]:
                raise CatalogError("catalog compiler product does not match extraction audit: " + name)
        actual = declarations((root / "unikernel/lx/shell_catalog.ml").read_text())
        for name in NAMES:
            if actual[name] != source_names(source_paths[0].read_text(), name):
                raise CatalogError("extracted catalog disagrees with its direct Source definition: " + name)
        path = root / "unikernel/lx/shell_catalog_native_literal_declarations.manifest"
        if digest(path.read_bytes()) != manifest["products"][path.name]:
            raise CatalogError("catalog declaration manifest differs from extraction audit")
        lines = path.read_text().splitlines()
        if lines[0] != "soma-native-literal-declarations-v1":
            raise CatalogError("unknown catalog declaration manifest")
        rows = [shlex.split(line) for line in lines[1:]]
        if [(row[3], row[4]) for row in rows] != [("shell_catalog." + name, name) for name in NAMES]:
            raise CatalogError("catalog declaration inventory differs")
        abi_path = root / "unikernel/lx/shell_catalog_native_abi.manifest"
        if digest(abi_path.read_bytes()) != manifest["products"][abi_path.name]:
            raise CatalogError("catalog ABI differs from extraction audit")
        abi = [shlex.split(line) for line in abi_path.read_text().splitlines()[1:]]
        values = {}
        for owner, source, source_hash, symbol, name, filename, product_hash, signature_hash, ml, mli, identity_hash, contract in rows:
            if manifest['literal_declarations'][symbol] != {'owner': owner, 'contract': contract, 'name': name, 'artifact': filename}:
                raise CatalogError("catalog declaration checked owner contract differs")
            if (owner, source, source_hash) != ("shell_catalog.main", "shell_catalog.soma", expected_sources["shell_catalog.soma"]):
                raise CatalogError("catalog declaration Source differs")
            if not re.fullmatch(r"soma_literal_[0-9a-f]{64}\.declaration", filename):
                raise CatalogError("invalid catalog declaration filename")
            identity = "\n".join(("native-literal-declaration-v1", "shell_catalog", symbol))
            if digest(identity.encode()) != identity_hash or not any(row[:3] == [owner, "shell_catalog", source_hash] and row[3].replace("\\n", "\n") == identity for row in abi):
                raise CatalogError("catalog declaration ABI identity differs")
            if (manifest["products"]["shell_catalog.ml"], manifest["products"]["shell_catalog.mli"]) != (ml, mli):
                raise CatalogError("catalog declaration compiler input differs")
            for suffix, expected in (("", product_hash), ("-interface", signature_hash)):
                data = (root / "unikernel/lx" / (filename + suffix)).read_bytes()
                if digest(data) != expected or expected != manifest["products"][filename + suffix]:
                    raise CatalogError("catalog declaration artifact differs")
            declaration = (root / "unikernel/lx" / filename).read_text()
            match = re.fullmatch(r"let " + name + r" =\n(?P<expression>.*)\n", declaration, re.S)
            signature = (root / "unikernel/lx" / (filename + "-interface")).read_text()
            if match is None or re.fullmatch(r"val " + name + r" : string list\n", signature) is None:
                raise CatalogError("catalog declaration shape differs")
            if static_names(match.group("expression")) != actual[name] or actual[name] != source_names(source_paths[0].read_text(), name):
                raise CatalogError("extracted catalog disagrees with its direct Source definition: " + name)
            values[name] = declaration
        return values
    except CatalogError:
        raise
    except (OSError, KeyError, TypeError, ValueError, IndexError) as error:
        raise CatalogError("missing or malformed catalog extraction audit: " + str(error)) from error

def rendered(shell, values):
    try:
        end = 0
        for fragment in values.values():
            start = shell.find(fragment)
            if not fragment or shell.count(fragment) != 1 or start < end:
                raise ValueError('changed, repeated or reordered catalog declaration')
            end = start + len(fragment)
        for name in NAMES:
            if len(re.findall(r'^let ' + name + r'\b', shell, re.M)) != 1:
                raise ValueError('duplicate public catalog definition: ' + name)
        return shell
    except ValueError as error:
        raise CatalogError(str(error)) from error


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
        values = audited_declarations()
        self.assertEqual(rendered(shell, values), shell)
        # Distinct prefixes/suffixes and the unrelated middle region stay exact.
        for name in NAMES:
            expression = values[name].split("=\n", 1)[1]
            product = (ROOT / "unikernel/lx/shell_catalog.ml").read_text()
            self.assertIn(expression, product)
            self.assertIn(values[name], product)
        annotated = "(* prefix sentinel *)\n" + shell + "\n(* suffix sentinel *)"
        self.assertEqual(rendered(annotated, values), annotated)

    def test_rejects_executable_or_changed_constant_syntax(self):
        for bad in ['f ()', 'List.map f ["sh"]', '"sh" :: next', '("sh" :: []) @ []',
                    '"sh" :: []; failwith "x"', '"sh" :: (let x=[] in x)',
                    '"sh" :: ("sh" :: [])', '[]', '"" :: []', '"bad\\x20name" :: []',
                    '"x y" :: []', '("sh" :: []', '"sh" :: [] extra']:
            with self.subTest(bad=bad), self.assertRaises(CatalogError):
                static_names(bad)

    def test_rejects_missing_duplicate_or_retyped_exports(self):
        product = (ROOT / "unikernel/lx/shell_catalog.ml").read_text()
        for changed in [product.replace('let builtins =', 'let renamed ='),
                        product + '\nlet builtins = "x" :: []\n',
                        product.replace('val builtins : string list', 'val builtins : other'),
                        product.replace('"sh" ::', 'identity "sh" ::', 1)]:
            with self.subTest(changed=changed[:30]), self.assertRaises(CatalogError):
                declarations(changed)

    def test_audit_authenticates_sources_products_contract_set_and_assumptions(self):
        paths = audited_paths()
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for relative in paths:
                path = root / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes((ROOT / relative).read_bytes())
            audited_declarations(root)
            for relative in paths[:-1]:
                path = root / relative
                original = path.read_bytes()
                path.write_bytes(original + b'\n(* changed *)\n')
                with self.subTest(relative=relative), self.assertRaises(CatalogError):
                    audited_declarations(root)
                path.write_bytes(original)
            path = root / paths[-1]
            original = json.loads(path.read_text())
            for key, value in [('assumptions', ['unexpected']), ('properties', {}),
                               ('source', {}), ('products', {})]:
                bad = copy.deepcopy(original)
                bad[key] = value
                path.write_text(json.dumps(bad))
                with self.subTest(key=key), self.assertRaises(CatalogError):
                    audited_declarations(root)
            path.write_text('{broken')
            with self.assertRaises(CatalogError):
                audited_declarations(root)

    def test_rejects_a_rehashed_product_with_the_wrong_names(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            copy_audit(root)
            path = root / 'unikernel/lx/shell_catalog.ml'
            path.write_text(path.read_text().replace('"sh" ::', '"unexpected" ::', 1))
            manifest = root / 'build/soma-shell_catalog.json'
            data = json.loads(manifest.read_text())
            data['products']['shell_catalog.ml'] = digest(path.read_bytes())
            manifest.write_text(json.dumps(data))
            with self.assertRaisesRegex(CatalogError, 'disagrees'):
                audited_declarations(root)

    def test_rejects_rehashed_declaration_corruption(self):
        for case in ['value', 'extra_code', 'name', 'signature', 'input', 'identity', 'contract', 'filename', 'inventory', 'malformed']:
            with self.subTest(case=case), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                copy_audit(root)
                receipt_path = root / 'build/soma-shell_catalog.json'
                receipt = json.loads(receipt_path.read_text())
                metadata = root / 'unikernel/lx/shell_catalog_native_literal_declarations.manifest'
                lines = metadata.read_text().splitlines()
                rows = [shlex.split(line) for line in lines[1:]]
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
                    row[index] = digest(path.read_bytes())
                    receipt['products'][path.name] = row[index]
                elif case == 'input': row[8] = '0' * 64
                elif case == 'identity': row[10] = '0' * 64
                elif case == 'contract': row[11] = '0' * 64
                elif case == 'filename': row[5] = '../escape.declaration'
                elif case == 'inventory': rows.reverse()
                metadata.write_text(lines[0] + '\n' + '\n'.join(' '.join(shlex.quote(value) for value in item) for item in rows) + '\n')
                if case == 'malformed': metadata.write_text('soma-native-literal-declarations-v1\n"unclosed\n')
                receipt['products'][metadata.name] = digest(metadata.read_bytes())
                receipt_path.write_text(json.dumps(receipt))
                with self.assertRaises(CatalogError):
                    audited_declarations(root)

    def test_requires_complete_ordered_artifacts_and_unique_public_definitions(self):
        shell = (ROOT / "unikernel/lx/shell.ml").read_text()
        values = audited_declarations()
        for name in NAMES:
            declaration = values[name]
            for bad in [shell.replace(declaration, '', 1), shell + declaration,
                        shell.replace(declaration, declaration[:-2], 1),
                        shell + '\nlet ' + name + ' = []\n']:
                with self.subTest(name=name), self.assertRaises(CatalogError):
                    rendered(bad, values)
        first, second = (values[name] for name in NAMES)
        changed = shell.replace(first, 'SWAP_CATALOG').replace(second, first).replace('SWAP_CATALOG', second)
        with self.assertRaises(CatalogError):
            rendered(changed, values)

if __name__ == '__main__':
    unittest.main()
