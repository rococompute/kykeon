#!/usr/bin/env python3
"""Render only existing regions; never bootstrap legacy OCaml or new markers."""
import ast
import hashlib
import importlib.util
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]


def load(path):
    spec = importlib.util.spec_from_file_location(path.stem.replace('-', '_'), path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def main():
    root_files = [ROOT / 'unikernel/lx/shell.ml', ROOT / 'unikernel/lx/kernel.ml']
    before = {p: hashlib.sha256(p.read_bytes()).hexdigest() for p in root_files}
    renderers = regions = rejected = 0
    for path in sorted((ROOT / 'soma').glob('render-*.py')):
        tree = ast.parse(path.read_text())
        function = next((n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name == 'rendered'), None)
        if function is None:
            continue
        # These functions insert whole authenticated artifacts. Historical
        # missing-marker migration branches and inline OCaml are forbidden.
        for node in ast.walk(function):
            if isinstance(node, ast.If) and isinstance(node.test, ast.BoolOp):
                comparisons = node.test.values
                if len(comparisons) == 2 and all(isinstance(c, ast.Compare) and len(c.ops) == 1 and isinstance(c.ops[0], ast.NotIn) for c in comparisons):
                    raise AssertionError('legacy bootstrap branch: ' + path.name)
            if isinstance(node, ast.Constant) and isinstance(node.value, str):
                assert not re.search(r'(?m)^\s*(?:let|type|module|include|exception|open)\s', node.value), ('inline OCaml in renderer', path.name, node.lineno)
        module = load(path)
        renderers += 1
        if path.name == 'render-public-storage-types.py':
            artifacts = module.audited_fragments()
            cases = [(ROOT / relative, {begin: end}, lambda text, part=part: module.rendered(part, text, artifacts[part]))
                     for part, (_, relative, begin, end) in module.PARTS.items()]
        else:
            relative = 'unikernel/lx/kernel.ml' if path.name.startswith('render-kernel-') else 'unikernel/lx/shell.ml'
            if hasattr(module, 'audited_fragment'):
                artifact = module.audited_fragment()
            elif hasattr(module, 'audited_fragments'):
                artifact = module.audited_fragments()
            else:
                artifact = module.audited_declarations()
            if hasattr(module, 'PAIRS'):
                pairs = module.PAIRS
            elif hasattr(module, 'BEGIN'):
                if isinstance(module.BEGIN, str) and '{name}' in module.BEGIN:
                    pairs = {module.BEGIN.format(name=name): module.END.format(name=name) for name in module.NAMES}
                else:
                    pairs = {module.BEGIN: module.END}
            else:
                raise AssertionError('unknown renderer boundary: ' + path.name)
            cases = [(ROOT / relative, pairs, lambda text: module.rendered(text, artifact))]
        for target, pairs, render in cases:
            current = target.read_text()
            assert render(current) == current, ('changed current production unit', path.name)
            sentinel = '(* prefix boundary sentinel *)\n' + current + '\n \t\n'
            assert render(sentinel) == sentinel, ('changed bytes outside regions', path.name)
            if path.name == 'render-shell-entry.py':
                try:
                    render(current + '\n(* suffix boundary sentinel *)')
                except ValueError:
                    rejected += 1
                else:
                    raise AssertionError('script entry stopped enforcing the final ordered group')
            else:
                sentinel += '(* suffix boundary sentinel *)'
                assert render(sentinel) == sentinel, ('changed suffix outside regions', path.name)
            for begin, end in pairs.items():
                regions += 1
                variants = [current.replace(begin, ''), current.replace(end, ''),
                            current.replace(begin, '').replace(end, ''), current + begin, current + end,
                            current.replace(begin, 'REGION_SENTINEL').replace(end, begin).replace('REGION_SENTINEL', end)]
                for changed in variants:
                    try:
                        render(changed)
                    except ValueError:
                        rejected += 1
                    else:
                        raise AssertionError(('accepted missing/duplicate/reversed region', path.name, begin))
    assert renderers == 31 and regions > renderers, (renderers, regions)
    assert before == {p: hashlib.sha256(p.read_bytes()).hexdigest() for p in root_files}
    print(f'PASS: {renderers} renderers, {regions} existing regions byte-identical; {rejected} missing/duplicate/reversed cases rejected; no bootstrap or inline OCaml in rendering functions')


if __name__ == '__main__':
    main()
