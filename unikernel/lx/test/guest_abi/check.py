"""Compare the exact Guest FFI contract to the frozen OCaml declarations."""
import sys as _projection_sys
from pathlib import Path as _ProjectionPath
_projection_sys.path.insert(0, str(_ProjectionPath(__file__).resolve().parents[1]))
import markerless_projection

import re
import sys
from pathlib import Path


def strip_wrapper(text):
    while text.startswith("(") and text.endswith(")"):
        level = 0
        for index, char in enumerate(text):
            level += (char == "(") - (char == ")")
            if level == 0:
                break
        if index != len(text) - 1:
            break
        text = text[1:-1]
    return text


def signature(text):
    text = re.sub(r"\b(?:Uint63\.t|ctx)\b", "int", text)
    text = "".join(text.split())
    level = 0
    parts = []
    start = 0
    for index, char in enumerate(text):
        level += (char == "(") - (char == ")")
        if level == 0 and text.startswith("->", index):
            parts.append(strip_wrapper(text[start:index]))
            start = index + 2
    parts.append(strip_wrapper(text[start:]))
    return tuple(parts)


def declarations(contents):
    pattern = (
        r'^\s*external (\w+)\s*:\s*([^=]+?)\s*=\s*"([^"]+)"'
        r'(?:\s+"([^"]+)")?(\s*\[@@noalloc\])?$'
    )
    return {
        name: (signature(ty), byte, native, bool(noalloc))
        for name, ty, byte, native, noalloc in re.findall(pattern, contents, re.M)
    }


arguments=sys.argv[1:]
publication=None
if "--publication" in arguments:
 index=arguments.index("--publication")
 publication=Path(arguments[index+1])
 arguments=arguments[:index]+arguments[index+2:]
original, implementation, interface, guest, frozen, *inferred = [markerless_projection.read_source(Path(path)) for path in arguments]
expected = declarations(original)
assert len(expected) == 27
for name, text in (("implementation", implementation), ("interface", interface)):
    actual = declarations(text)
    assert actual == expected, (name, sorted(
        key for key in actual.keys() | expected.keys() if actual.get(key) != expected.get(key)
    ))
    assert "module Guest_abi_native" in text, name
for text in inferred:
    assert declarations(text) == expected, "inferred Guest primitive interface changed"
assert "include Guest_abi_bindings.Guest_abi_native\n" in guest
assert "include Guest_layout.Layout\n" in guest
if publication is None:
    assert "Guest_public_runtime.commands" in guest
else:
    module=publication.stem[:1].upper()+publication.stem[1:]
    assert "include "+module+"\n" in guest
    assert "Guest_public_runtime.commands" in markerless_projection.read_source(publication)
expected_adapters = original[original.index("module Policy"):]
assert frozen[frozen.index("module Policy"):] == expected_adapters
print("PASS: all 27 Guest external declarations, both symbol slots, noalloc attributes and the exact frozen storage adapters")
