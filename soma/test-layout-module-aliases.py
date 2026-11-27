#!/usr/bin/env python3
"""Actual extraction gates for complete Source-owned canonical layout aliases."""
import hashlib
import importlib.util
import os
from pathlib import Path
import tempfile

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('generation', ROOT / 'soma/generate-allocator.py')
generation = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generation)


def hashes(directory):
    return {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in directory.iterdir() if p.is_file()}


def main():
    actual_compiler = generation.compiler()
    for module, (schema, label) in generation.NATIVE_LAYOUTS.items():
        for case in ('missing', 'wrong-alias', 'schema-bytes', 'assembly-digest'):
            with tempfile.TemporaryDirectory(prefix='kykeon-layout-alias-gate-') as temporary:
                root = Path(temporary)
                source = root / 'soma'
                output = root / 'output'
                source.mkdir()
                output.mkdir()
                (root / 'build').mkdir()
                names = {name + suffix for name in [*generation.DEPENDENCIES.get(module, []), module]
                         for suffix in ('.soma', '.exp')}
                names.update(generation.FOREIGN_SOURCES.get(module, ()))
                for name in names:
                    (source / name).write_bytes((ROOT / 'soma' / name).read_bytes())
                definition = source / (module + '.soma')
                text = definition.read_text()
                if case == 'missing':
                    definition.write_text(text[:text.index('OCaml Native Public Modules')])
                    expected = 'Missing checked native storage publication'
                elif case == 'wrong-alias':
                    definition.write_text(text.replace('Module "' + label + '"', 'Module "Different"'))
                    expected = 'Checked native storage alias differs'
                else:
                    expected = ('Native schema product provenance differs' if case == 'schema-bytes'
                                else 'Source assembly output differs')
                    # Test-only shim corrupts a real compiler's artifact or its
                    # manifest after extraction; it generates no OCaml logic.
                    wrapper = root / 'compiler'
                    code = ('#!/usr/bin/env python3\nimport sys,subprocess,shlex\nfrom pathlib import Path\n'
                        + 'args=sys.argv[1:]\nrc=subprocess.call([' + repr(actual_compiler) + ']+args)\n'
                        + 'if rc==0 and args and args[0]=="extract":\n'
                        + ' native=Path(args[args.index("-o")+1])\n')
                    if case == 'schema-bytes':
                        code += (' rows=[shlex.split(l)for name in ["native_owned.manifest","native_algebraic.manifest"]if (native/name).is_file()for l in (native/name).read_text().splitlines()[1:]]\n'
                            + ' row=next(r for r in rows if r[0]==' + repr(schema) + ')\n'
                            + ' p=native/row[3];p.write_bytes(p.read_bytes()+b"(* corrupt canonical bytes *)\\n")\n')
                    else:
                        code += (' p=native/"native_assemblies.manifest"\n'
                            + ' lines=p.read_text().splitlines();row=shlex.split(lines[1]);row[4]="0"*64\n'
                            + ' p.write_text(lines[0]+"\\n"+" ".join(shlex.quote(v)for v in row)+"\\n"+"\\n".join(lines[2:])+"\\n")\n')
                    wrapper.write_text(code + 'sys.exit(rc)\n')
                    wrapper.chmod(0o755)
                product = generation.MODULES[module][0]
                for name in (product + '.ml', product + '.mli', 'uint63.ml'):
                    (output / name).write_bytes(b'previously checked product\n')
                before = hashes(output)
                generation.ROOT = root
                os.environ['SOMA'] = str(wrapper) if case in ('schema-bytes', 'assembly-digest') else actual_compiler
                try:
                    generation.generate(output, module)
                except RuntimeError as error:
                    assert expected in str(error), (module, case, error)
                else:
                    raise AssertionError((module, case, 'accepted an unchecked layout alias'))
                assert hashes(output) == before, 'publication changed previous products'
                assert not (root / ('build/soma-' + module + '.json')).exists()
                print('PASS:', module, case, 'rejected; previous products unchanged', flush=True)


if __name__ == '__main__':
    main()
