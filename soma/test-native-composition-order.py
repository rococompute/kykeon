#!/usr/bin/env python3
"""Native recipes, not Python dict order, determine initialization order."""
import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import tomllib
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('composition_generation', ROOT / 'soma/generate-allocator.py')
generation = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generation)


class CompositionTests(unittest.TestCase):
    def exercise(self, corruption=None):
        with tempfile.TemporaryDirectory(prefix='soma-order-test-') as temporary:
            work = Path(temporary)
            native = work / 'native'
            native.mkdir()
            (work / 'main.soma').write_text('Definition main := true.\n')
            config = work / 'order_test.compose.toml'
            config.write_text('''format=1
[units.ml]
output="native/public.ml"
parts=[{owner="order_test",product="first"},{owner="order_test",product="second"}]
''')
            (native / 'first.ml').write_bytes(b'let first = ref 1\n')
            (native / 'second.ml').write_bytes(b'let second = first\n')
            context = generation.artifact_origin.CompilerProducts('order_test', native)
            first = context.read(native / 'first.ml')
            second = context.read(native / 'second.ml')
            # Deliberately reverse the Python mapping. It must not control output.
            inputs = {'second': second, 'first': first}
            if corruption == 'plain_bytes':
                inputs['first'] = bytes(first)
            elif corruption == 'changed_input':
                (native / 'first.ml').write_bytes(b'let first = ref 999\n')
            real_run = generation.subprocess.run

            def run(*args, **kwargs):
                result = real_run(*args, **kwargs)
                if corruption == 'receipt':
                    receipt = native / 'ml.composition.toml'
                    text = receipt.read_text()
                    expected = hashlib.sha256((native / 'public.ml').read_bytes()).hexdigest()
                    receipt.write_text(text.replace(expected, '0' * 64))
                elif corruption == 'unrecorded_output':
                    output = native / 'public.ml'
                    output.write_bytes(output.read_bytes() + b'let injected = ()\n')
                    receipt = native / 'ml.composition.toml'
                    data = tomllib.loads(receipt.read_text())
                    receipt.write_text(receipt.read_text().replace(data['sha256'], hashlib.sha256(output.read_bytes()).hexdigest()))
                return result

            with patch.object(generation.subprocess, 'run', run):
                value = generation.compose_products(work, native, work, 'order_test', 'ml', inputs,
                                                     ['main.soma', config.name])
            self.assertEqual(value, first + second)
            self.assertEqual([part['artifact'] for part in value.origins], ['first.ml', 'second.ml'])

    def test_native_recipe_owns_order_and_origin_edges(self):
        self.exercise()

    def test_rejects_lost_origins_changed_inputs_and_corrupt_native_results(self):
        for case in ['plain_bytes', 'changed_input', 'receipt', 'unrecorded_output']:
            with self.subTest(case=case), self.assertRaises(ValueError):
                self.exercise(case)


if __name__ == '__main__':
    unittest.main()
