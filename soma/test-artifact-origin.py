#!/usr/bin/env python3
"""Whole compiler artifacts compose; slices and Python source text cannot."""
import copy
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

spec = importlib.util.spec_from_file_location('artifact_origin', Path(__file__).with_name('artifact_origin.py'))
origin = importlib.util.module_from_spec(spec)
spec.loader.exec_module(origin)


class OriginTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.native = self.root / 'native'
        self.native.mkdir()
        self.output = self.root / 'unikernel/lx'
        self.output.mkdir(parents=True)
        (self.root / 'build').mkdir()

    def compiler(self, owner, name, data):
        path = self.native / name
        path.write_bytes(data)
        context = origin.CompilerProducts(owner, self.native)
        product = context.read(path)
        return context, product

    def publish(self, owner, products, context):
        receipt = {'products': {name: origin.digest(value) for name, value in products.items()},
                   'product_origins': origin.publication_origins(products),
                   'compiler_artifacts': context.artifacts}
        for name, value in products.items():
            (self.output / name).write_bytes(value)
        (self.root / 'build' / ('soma-' + owner + '.json')).write_text(json.dumps(receipt))
        return receipt

    def test_whole_artifacts_dependencies_and_whitespace_audit_recursively(self):
        parent, one = self.compiler('parent', 'scope.exports', b'first whole artifact\n')
        receipt = self.publish('parent', {'scope.exports': one}, parent)
        child, two = self.compiler('child', 'prog.ml', b'second whole artifact\n')
        dependency = origin.receipt_product('parent', 'scope.exports', bytes(one), receipt)
        value = b'\n' + dependency + two + b' \t\n'
        self.publish('child', {'combined.ml': value}, child)
        report = origin.audit(self.root, ['parent', 'child'])
        self.assertEqual(report['products'], 2)
        self.assertEqual(report['dependency_segments'], 1)
        self.assertEqual((self.output / 'combined.ml').read_bytes(), b'\n' + bytes(one) + bytes(two) + b' \t\n')

    def test_rejects_python_text_even_when_it_matches_a_compiler_artifact(self):
        context, data = self.compiler('unit', 'prog.ml', b'compiler artifact\n')
        for other in [b'Python source', bytes(data), b'(* Python comment *)', b'\v']:
            with self.subTest(other=other), self.assertRaises(ValueError):
                data + other
            with self.subTest(prefix=other), self.assertRaises(ValueError):
                other + data

    def test_slicing_reformatting_and_joining_lose_publication_capability(self):
        context, data = self.compiler('unit', 'prog.ml', b'compiler artifact\n')
        for modified in [data[:], data[1:], data.replace(b'artifact', b'changed'), data.decode().encode(), b''.join([data])]:
            with self.subTest(value=modified), self.assertRaises(ValueError):
                origin.publication_origins({'bad.ml': modified})

    def test_source_inputs_are_not_mistaken_for_compiler_outputs(self):
        context, data = self.compiler('unit', 'prog.ml', b'artifact')
        source = self.root / 'source.soma'
        source.write_bytes(b'Source input')
        with self.assertRaises(ValueError):
            origin.publication_origins({'bad.ml': context.read(source)})
        (self.native / 'prog.ml').write_bytes(b'changed artifact')
        with self.assertRaisesRegex(ValueError, 'changed during'):
            context.read(self.native / 'prog.ml')

    def test_embedded_compositions_keep_whole_artifact_boundaries(self):
        products = {'short': b'one', 'long': b'onetwo', 'tail': b'twoX'}
        self.assertEqual(origin.whole_composition(b'\nonetwoX\n', products), ['short', 'tail'])
        for text in [b'onetwoX extra', b'ne', b'\n\t']:
            with self.subTest(text=text), self.assertRaises(ValueError):
                origin.whole_composition(text, products)

    def test_rejects_corrupted_origin_inventory_sizes_hashes_and_artifact_spans(self):
        context, data = self.compiler('unit', 'prog.ml', b'whole artifact')
        original = self.publish('unit', {'output.ml': data}, context)
        for case in ['missing', 'size', 'hash', 'unknown_artifact', 'partial_artifact', 'kind', 'unowned_tail']:
            receipt = copy.deepcopy(original)
            part = receipt['product_origins']['output.ml'][0]
            if case == 'missing': receipt['product_origins'] = {}
            elif case == 'size': part['size'] = -1
            elif case == 'hash': part['sha256'] = '0' * 64
            elif case == 'unknown_artifact': part['artifact'] = 'missing.ml'
            elif case == 'partial_artifact': receipt['compiler_artifacts']['prog.ml']['size'] += 1
            elif case == 'kind': part['kind'] = 'python'
            else:
                part['size'] -= 1
                part['sha256'] = origin.digest(bytes(data)[:-1])
                receipt['compiler_artifacts']['prog.ml'] = {'size': part['size'], 'sha256': part['sha256']}
            (self.root / 'build/soma-unit.json').write_text(json.dumps(receipt))
            with self.subTest(case=case), self.assertRaises(ValueError):
                origin.audit(self.root, ['unit'])

    def test_rehashed_dependency_slice_and_cycles_are_rejected(self):
        parent, one = self.compiler('parent', 'prog.ml', b'whole artifact')
        parent_receipt = self.publish('parent', {'parent.ml': one}, parent)
        reference = origin.receipt_product('parent', 'parent.ml', one, parent_receipt)
        child = origin.CompilerProducts('child', self.native)
        child_receipt = self.publish('child', {'child.ml': reference}, child)
        part = child_receipt['product_origins']['child.ml'][0]
        part['size'] -= 1
        shortened = bytes(one)[:-1]
        part['sha256'] = origin.digest(shortened)
        child_receipt['products']['child.ml'] = origin.digest(shortened)
        (self.output / 'child.ml').write_bytes(shortened)
        (self.root / 'build/soma-child.json').write_text(json.dumps(child_receipt))
        with self.assertRaisesRegex(ValueError, 'not the whole product'):
            origin.audit(self.root, ['parent', 'child'])
        (self.output / 'child.ml').write_bytes(one)
        child_receipt['products']['child.ml'] = origin.digest(one)
        part.update(size=len(one), sha256=origin.digest(one))
        parent_receipt['product_origins']['parent.ml'] = [dict(part, owner='child', product='child.ml')]
        for owner, receipt in [('parent', parent_receipt), ('child', child_receipt)]:
            (self.root / 'build' / ('soma-' + owner + '.json')).write_text(json.dumps(receipt))
        with self.assertRaisesRegex(ValueError, 'cyclic'):
            origin.audit(self.root, ['parent', 'child'])


if __name__ == '__main__':
    unittest.main()
