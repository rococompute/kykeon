"""Typed fixtures for the focused production syscall families."""
import re


def route_fields(signature, source, driver, action_module, overrides):
    start = source.index("let syscall_routes =")
    stop = source.index("let syscall =", start)
    assembly = source[start:stop]
    declaration = re.search(r"routes = \{(.*?)\}\nval __soma_brand_routes", signature, re.DOTALL)
    if declaration is None:
        raise RuntimeError("Missing checked syscall routes")
    actions = dict(re.findall(r"^    (plan_\w+|\w+_run) = (.*?);$", assembly, re.MULTILINE | re.DOTALL))
    selected = {name: value for name, value in actions.items()
                if name == driver or value.startswith(action_module + ".")}
    if driver not in selected or len(selected) < 2:
        raise RuntimeError("Missing generated syscall family: " + driver)
    selected.update(overrides)
    fields = []
    for field in declaration[1].split(";"):
        name, typ = (part.strip() for part in field.strip().split(":", 1))
        fallback = "(fun _ -> assert false)" if "->" in typ else "()"
        fields.append(f"    {name} = {selected.get(name, fallback)};")
    return "\n".join(fields)
