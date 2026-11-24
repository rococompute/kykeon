"""Typed fixtures for the focused production syscall families."""
import re


def route_fields(signature, providers, action_type, overrides):
    declaration = re.search(r"routes = \{(.*?)\}\nval __soma_brand_routes", signature, re.DOTALL)
    if declaration is None:
        raise RuntimeError("Missing checked syscall routes")
    actions = re.findall(r"^val action_(\w+)\s*:(.*?)(?=^val |^type |\Z)",
                         providers, re.MULTILINE | re.DOTALL)
    selected = {
        "plan_" + name: (
            "Soma_effect.export (Soma_effect.call_callback "
            "(Kernel_syscall_providers.action_" + name + ", ()))"
        )
        for name, typ in actions if re.search(r"\b" + action_type + r"\b", typ)
    }
    if not selected:
        raise RuntimeError("Missing generated syscall family: " + action_type)
    selected.update(overrides)
    fields = []
    for field in declaration[1].split(";"):
        name, typ = (part.strip() for part in field.strip().split(":", 1))
        fallback = "(fun _ -> assert false)" if "->" in typ else "()"
        fields.append(f"    {name} = {selected.get(name, fallback)};")
    return "\n".join(fields)
