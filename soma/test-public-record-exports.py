#!/usr/bin/env python3
"""Actual extraction rejects missing field publications before changing products."""
import hashlib
import importlib.util
import json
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
    for module in ('mem_public', 'stubs_public'):
        schema, owner, _, _, exports, _ = generation.PUBLIC_RECORD_VIEWS[module]
        for case in ('missing', 'missing-field', 'upstream-interface', 'assembly-digest'):
            with tempfile.TemporaryDirectory(prefix='kykeon-public-record-gate-') as temporary:
                root = Path(temporary)
                source = root / 'soma'
                output = root / 'output'
                source.mkdir()
                output.mkdir()
                (root / 'build').mkdir()
                receipt = json.loads((ROOT / ('build/soma-' + schema + '.json')).read_text())
                names = set(receipt['source'])
                names.update(name + suffix for name in [*generation.DEPENDENCIES.get(module, []), module]
                             for suffix in ('.soma', '.exp'))
                names.update(generation.FOREIGN_SOURCES.get(module, ()))
                for name in names:
                    (source / name).write_bytes((ROOT / 'soma' / name).read_bytes())
                (root / ('build/soma-' + schema + '.json')).write_text(json.dumps(receipt))
                (output / (owner.lower() + '.mli')).write_bytes((ROOT / 'unikernel/lx' / (owner.lower() + '.mli')).read_bytes())
                definition = source / (module + '.soma')
                text = definition.read_text()
                if case == 'missing':
                    start = text.index('OCaml Native Public Record')
                    end = text.index('].', start) + 2
                    definition.write_text(text[:start] + text[end:])
                    expected = 'Missing checked public record assembly'
                elif case == 'missing-field':
                    first = exports.split()[0].decode()
                    definition.write_text(text.replace('Field "' + first + '" := api_' + first + ';', ''))
                    expected = 'Checked public record exports differ'
                elif case == 'upstream-interface':
                    with (output / (owner.lower() + '.mli')).open('ab') as stream:
                        stream.write(b'(* unauthenticated interface *)\n')
                    expected = 'Public type provenance differs'
                else:
                    expected = 'Source assembly output differs'
                    # This test-only shim changes authenticated metadata after
                    # the real compiler succeeds. It emits no OCaml.
                    wrapper = root / 'compiler'
                    wrapper.write_text('#!/usr/bin/env python3\nimport sys,subprocess,shlex\nfrom pathlib import Path\n'
                        + 'args=sys.argv[1:]\nrc=subprocess.call([' + repr(actual_compiler) + ']+args)\n'
                        + 'if rc==0 and args and args[0]=="extract":\n'
                        + ' p=Path(args[args.index("-o")+1])/"native_assemblies.manifest"\n'
                        + ' lines=p.read_text().splitlines();row=shlex.split(lines[1]);row[4]="0"*64\n'
                        + ' p.write_text(lines[0]+"\\n"+" ".join(shlex.quote(v)for v in row)+"\\n"+"\\n".join(lines[2:])+"\\n")\n'
                        + 'sys.exit(rc)\n')
                    wrapper.chmod(0o755)
                for name in (generation.MODULES[module][0] + '.ml', generation.MODULES[module][0] + '.mli', 'uint63.ml'):
                    (output / name).write_bytes(b'previously checked product\n')
                before = hashes(output)
                generation.ROOT = root
                os.environ['SOMA'] = str(wrapper) if case == 'assembly-digest' else actual_compiler
                try:
                    generation.generate(output, module)
                except RuntimeError as error:
                    assert expected in str(error), (module, case, error)
                else:
                    raise AssertionError((module, case, 'accepted an unchecked public API'))
                assert hashes(output) == before, 'publication changed previous products'
                assert not (root / ('build/soma-' + module + '.json')).exists()
                print('PASS:', module, case, 'rejected; previous products unchanged', flush=True)


if __name__ == '__main__':
    main()
