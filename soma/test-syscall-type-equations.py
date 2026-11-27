#!/usr/bin/env python3
"""Real extraction must reject missing equations and untrusted ABI/products."""
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shlex
import tempfile

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('generation', ROOT / 'soma/generate-allocator.py')
generation = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generation)


def hashes(directory):
    return {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in directory.iterdir() if p.is_file()}


def main():
    actual_compiler = generation.compiler()
    for case in ('missing', 'wrong-target', 'upstream-source', 'upstream-interface', 'product-digest', 'abi-digest'):
        with tempfile.TemporaryDirectory(prefix='kykeon-type-equation-gate-') as temporary:
            root = Path(temporary)
            source = root / 'soma'
            output = root / 'output'
            source.mkdir()
            output.mkdir()
            (root / 'build').mkdir()
            module = 'kernel_syscall_dispatch'
            receipt = json.loads((ROOT / 'build/soma-kernel_syscall.json').read_text())
            names = set(receipt['source'])
            names.update(name + suffix for name in [*generation.DEPENDENCIES[module], module]
                         for suffix in ('.soma', '.exp'))
            names.update(generation.FOREIGN_SOURCES.get(module, ()))
            for name in names:
                (source / name).write_bytes((ROOT / 'soma' / name).read_bytes())
            (root / 'build/soma-kernel_syscall.json').write_text(json.dumps(receipt))
            (output / 'kernel_syscall.mli').write_bytes((ROOT / 'unikernel/lx/kernel_syscall.mli').read_bytes())
            definition = source / (module + '.soma')
            text = definition.read_text()
            if case == 'missing':
                definition.write_text('\n'.join(line for line in text.splitlines() if not line.startswith('OCaml Native Type Equation')) + '\n')
                expected = 'Missing checked native type equation'
            elif case == 'wrong-target':
                definition.write_text(text.replace('As "Kernel_syscall.syscall_kind".', 'As "Other.syscall_kind".'))
                expected = 'Unexpected checked native type equation inventory'
            elif case == 'upstream-source':
                with (source / 'kernel_syscall.soma').open('a') as stream:
                    stream.write('\n(* unauthenticated upstream Source *)\n')
                expected = 'Stale checked public type source'
            elif case == 'upstream-interface':
                with (output / 'kernel_syscall.mli').open('ab') as stream:
                    stream.write(b'(* unauthenticated interface bytes *)\n')
                expected = 'Public type provenance differs'
            else:
                expected = ('Native type equation complete products differ' if case == 'product-digest'
                            else 'Native type equation ABI identity differs')
                # Test-only wrapper corrupts metadata after actual compiler success;
                # it writes no OCaml and never touches production paths.
                wrapper = root / 'compiler'
                wrapper.write_text('#!/usr/bin/env python3\nimport sys,subprocess,shlex\nfrom pathlib import Path\n'
                    + 'args=sys.argv[1:]\nrc=subprocess.call([' + repr(actual_compiler) + ']+args)\n'
                    + 'if rc==0 and args and args[0]=="extract":\n'
                    + ' p=Path(args[args.index("-o")+1])/"native_type_equations.manifest"\n'
                    + ' lines=p.read_text().splitlines();row=shlex.split(lines[1])\n'
                    + ' row[' + str(7 if case == 'product-digest' else 9) + ']="0"*64\n'
                    + ' p.write_text(lines[0]+"\\n"+" ".join(shlex.quote(v)for v in row)+"\\n")\n'
                    + 'sys.exit(rc)\n')
                wrapper.chmod(0o755)
            for name in ('kernel_syscall_dispatch.ml', 'kernel_syscall_dispatch.mli', 'uint63.ml'):
                (output / name).write_bytes(b'previously checked product\n')
            before = hashes(output)
            generation.ROOT = root
            os.environ['SOMA'] = str(wrapper) if case in ('product-digest', 'abi-digest') else actual_compiler
            try:
                generation.generate(output, module)
            except RuntimeError as error:
                assert expected in str(error), (case, error)
            else:
                raise AssertionError(case + ' accepted an unchecked equation')
            assert hashes(output) == before, 'publication changed previous products'
            assert not (root / 'build/soma-kernel_syscall_dispatch.json').exists()
            print('PASS:', case, 'rejected before publication; previous products unchanged', flush=True)


if __name__ == '__main__':
    main()
