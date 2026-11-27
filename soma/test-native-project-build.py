#!/usr/bin/env python3
"""Guest's native graph preserves the shipped unit and whole-product audit."""
import importlib.util
from pathlib import Path
import shutil
import tempfile

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('generation', ROOT / 'soma/generate-allocator.py')
generation = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generation)
compiler = generation.compiler()
expected = (ROOT / 'unikernel/lx/guest.ml').read_bytes()
module = 'guest_public_facade'
names = tuple(name + suffix for name in [*generation.DEPENDENCIES.get(module, []), module]
              for suffix in ('.soma', '.exp')) + generation.FOREIGN_SOURCES[module]
with tempfile.TemporaryDirectory(prefix='kykeon-native-project-test-') as temporary:
    root = Path(temporary)
    (root / 'soma').mkdir()
    (root / 'build').mkdir()
    output = root / 'unikernel/lx'
    output.mkdir(parents=True)
    for name in names:
        shutil.copyfile(ROOT / 'soma' / name, root / 'soma' / name)
    generation.ROOT = root
    generation.compiler = lambda: compiler
    generation.generate(output, module)
    assert (output / 'guest.ml').read_bytes() == expected, 'native graph changed Guest unit bytes'
    result = generation.artifact_origin.audit(root, [module])
    print('PASS: native Guest graph produces the byte-identical unit; whole-product provenance passes', result)
