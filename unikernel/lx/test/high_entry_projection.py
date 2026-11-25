"""Project checked high-memory entry names into independent instrumented models.
The concrete production root is exercised by kernel_memory_root_test.
"""
import re

def entries(source, bindings):
    if "let ensure_hvm p =" in source:
        start = source.index("let ensure_hvm p =")
        return source[start:source.index("(* Decide where process", start)]
    assert "Kernel_memory_root.providers" in source
    def entry(name):
        marker = "(* native kernel_memory_root_primitives." + name + " *)"
        if bindings.count(marker) != 1:
            raise RuntimeError("missing unique generated high-memory binding: " + name)
        block = bindings.split(marker, 1)[1].split("\n\n", 1)[0]
        match = re.search(r"=\s*fun a0 -> ([A-Za-z_][A-Za-z0-9_.]*)\s*$", block)
        if match is None:
            raise RuntimeError("unrecognized generated high-memory binding: " + name)
        return match.group(1)
    return ("let ensure_hvm = " + entry("ensure") + " high_init_effects\n"
            "let make_cow_child ~parent child = " + entry("make_child") + " high_init_effects parent child\n")
