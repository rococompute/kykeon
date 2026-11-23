#!/usr/bin/env python3
"""Render checked static catalog expressions into their original Shell unit.

These two tracked regions are compiler output, not a second policy authority.
A separate imported module changes native literal pools; runtime reconstruction
changes static list cells.  Copy the extracted expressions verbatim instead.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import tempfile

ROOT = Path(__file__).resolve().parents[1]
NAMES = ("builtins", "shell_builtins")
BEGIN = "(* BEGIN SOMA GENERATED SHELL CATALOG: {name} *)"
END = "(* END SOMA GENERATED SHELL CATALOG: {name} *)"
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

def declarations(product: str) -> dict[str, str]:
    result = {}
    for name in NAMES:
        pattern = re.compile(r'^\(\*\* val ' + name + r' : string list \*\*\)\n\nlet ' + name + r' =\n(?P<expression>.*?)(?=\n\n\(\*\* val |\Z)', re.M | re.S)
        matches = list(pattern.finditer(product))
        if len(matches) != 1 or len(re.findall(r'^let ' + name + r'\b', product, re.M)) != 1:
            raise CatalogError("unexpected exported declaration shape: " + name)
        match = matches[0]
        expression = match.group("expression").rstrip()
        static_names(expression)
        result[name] = "let " + name + " =\n" + expression + "\n"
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
        values = declarations((root / "unikernel/lx/shell_catalog.ml").read_text())
        for name, declaration in values.items():
            if static_names(declaration.split("=\n", 1)[1]) != source_names(source_paths[0].read_text(), name):
                raise CatalogError("extracted catalog disagrees with its direct Source definition: " + name)
        return values
    except (OSError, KeyError, TypeError, json.JSONDecodeError) as error:
        raise CatalogError("missing or malformed catalog extraction audit: " + str(error)) from error

def rendered(shell: str, values: dict[str, str]) -> str:
    for name in NAMES:
        begin, end = BEGIN.format(name=name), END.format(name=name)
        if shell.count(begin) != 1 or shell.count(end) != 1:
            raise CatalogError("expected exactly one generated region for " + name)
        first = shell.index(begin) + len(begin)
        last = shell.index(end)
        if first >= last:
            raise CatalogError("reversed generated region for " + name)
        shell = shell[:first] + "\n" + values[name] + shell[last:]
    # Public definitions must live only in the authenticated generated regions.
    for name in NAMES:
        if len(re.findall(r'^let ' + name + r'\b', shell, re.M)) != 1:
            raise CatalogError("duplicate public catalog definition: " + name)
    return shell

def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true", help="render the audited initializers; default only checks")
    args = parser.parse_args()
    path = ROOT / "unikernel/lx/shell.ml"
    try:
        before = path.read_bytes().decode("utf-8")
        after = rendered(before, audited_declarations())
        if before != after:
            if not args.write:
                raise CatalogError("Shell catalog regions are stale; regenerate then render with --write")
            # Preserve every byte outside the two regions and publish atomically.
            descriptor, temporary = tempfile.mkstemp(prefix=".shell-catalog-", dir=path.parent)
            try:
                with os.fdopen(descriptor, "w", encoding="utf-8", newline="") as output:
                    output.write(after)
                os.chmod(temporary, path.stat().st_mode)
                os.replace(temporary, path)
            finally:
                if os.path.exists(temporary):
                    os.unlink(temporary)
        print("Shell catalogs match audited static Soma initializer expressions.")
        return 0
    except (CatalogError, OSError) as error:
        parser.exit(1, "shell catalog: " + str(error) + "\n")

if __name__ == "__main__":
    raise SystemExit(main())
