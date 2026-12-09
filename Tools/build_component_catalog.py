#!/usr/bin/env python3
"""Builds Resources/JamfComponents/jamf-blueprint-components.json from Jamf's Blueprints OpenAPI spec.

Usage: python3 Tools/build_component_catalog.py path/to/blueprints_api.json

The catalog describes every native blueprint component's configuration (keys, types, required keys,
enums, defaults, ranges, limits and descriptions) so the app can offer and check additions without
hard-coding rules. Output is deterministic: running it twice on the same spec gives the same file.
"""
import json
import sys
from pathlib import Path

MAX_DEPTH = 9


def flatten(parts):
    leaves = []
    for part in parts:
        if part.get("type") == "oneOf":
            leaves += flatten(list(part.get("variants", {}).values()))
        else:
            leaves.append(part)
    return leaves


def union(out, parts):
    leaves = flatten(parts)
    merged = {}
    for leaf in leaves:
        for prop in leaf.get("properties", []):
            if prop["key"] in merged:
                a = merged[prop["key"]]
                if "enum" in a or "enum" in prop:
                    a["enum"] = sorted(set(a.get("enum", [])) | set(prop.get("enum", [])), key=str)
                for k in ("minimum", "maximum", "minLength", "maxLength", "pattern"):
                    if a.get(k) != prop.get(k):
                        a.pop(k, None)
            else:
                merged[prop["key"]] = {k: v for k, v in prop.items() if k != "required"}
    required = set.intersection(*[{p["key"] for p in leaf.get("properties", []) if p.get("required")} for leaf in leaves]) if leaves else set()
    out["type"] = "object"
    out.pop("discriminator", None)
    out["properties"] = [({**merged[k], "required": True} if k in required else merged[k]) for k in sorted(merged)]
    return out


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    spec = json.loads(Path(sys.argv[1]).read_text())
    schemas = spec["components"]["schemas"]

    def resolve(node):
        while isinstance(node, dict) and "$ref" in node:
            node = schemas[node["$ref"].rsplit("/", 1)[1]]
        return node

    def first_paragraph(text):
        text = (text or "").strip()
        return text.split("\n\n", 1)[0].strip() if text else None

    def build(raw, key, required, stack, depth):
        ref = raw.get("$ref") if isinstance(raw, dict) else None
        if ref and ref in stack:
            return {"key": key, "type": "object", "recursive": True, **({"required": True} if required else {})}
        node = resolve(raw)
        stack = stack | {ref} if ref else stack
        if "allOf" in node:
            merged = {}
            for part in node["allOf"]:
                merged.update(resolve(part))
            merged.update({k: v for k, v in node.items() if k != "allOf"})
            node = merged
        out = {"key": key}
        if required:
            out["required"] = True
        desc = first_paragraph(node.get("description"))
        if desc:
            out["description"] = desc
        props = node.get("properties")
        # { Included (write only), Value } wrapper used by most native settings.
        if isinstance(props, dict) and "Value" in props and "Included" in props:
            inner = build(props["Value"], key, required, stack, depth + 1)
            inner["wrapped"] = True
            if desc and "description" not in inner:
                inner["description"] = desc
            return inner
        if "oneOf" in node:
            out["type"] = "oneOf"
            disc = node.get("discriminator") or {}
            name = disc.get("propertyName")
            targets = dict(disc.get("mapping") or {})
            built = {}
            if targets:
                for value, target in sorted(targets.items()):
                    built[value] = build({"$ref": target}, value, False, stack, depth + 1) if depth < MAX_DEPTH else {"key": value, "type": "object"}
            else:
                # No discriminator: use a property every variant fixes to a different single value.
                parts = [build(v, "variant", False, stack, depth + 1) for v in node["oneOf"]]
                common = None
                if all(p.get("type") == "object" for p in parts):
                    for cand in sorted({c["key"] for p in parts for c in p.get("properties", [])}):
                        found = [next((c for c in p.get("properties", []) if c["key"] == cand and len(c.get("enum", [])) == 1), None) for p in parts]
                        values = [str(f["enum"][0]) for f in found if f]
                        if all(found) and len(set(values)) == len(values):
                            common = cand
                            for part, value in zip(parts, values):
                                built[value] = {**part, "key": value}
                            break
                if common is None:
                    # Variants cannot be told apart by one value (for example nested choices), so describe
                    # the union of their settings and require only what every variant requires.
                    return union(out, parts)
                name = common
            out["discriminator"] = name
            out["variants"] = built
            return out
        t = node.get("type") or ("object" if props else "string")
        out["type"] = "number" if t == "number" else t
        for src, dst in (("enum", "enum"), ("default", "default"), ("example", "example"), ("minimum", "minimum"),
                         ("maximum", "maximum"), ("minLength", "minLength"), ("maxLength", "maxLength"),
                         ("pattern", "pattern"), ("minItems", "minItems"), ("maxItems", "maxItems"),
                         ("format", "format")):
            if src in node:
                out[dst] = node[src]
        if node.get("nullable"):
            out["nullable"] = True
        if t == "object" and depth < MAX_DEPTH:
            req = set(node.get("required", []))
            children = []
            for name in sorted(props or {}):
                if props[name].get("writeOnly") if isinstance(props[name], dict) else False:
                    continue
                children.append(build(props[name], name, name in req, stack, depth + 1))
            if children:
                out["properties"] = children
            extra = node.get("additionalProperties")
            if isinstance(extra, dict):
                out["additionalProperties"] = build(extra, "*", False, stack, depth + 1)
        elif t == "array" and "items" in node and depth < MAX_DEPTH:
            out["items"] = build(node["items"], "item", False, stack, depth + 1)
        return out

    component = schemas["Component"]
    mapping = component["discriminator"]["mapping"]
    components = {}
    for identifier, target in sorted(mapping.items()):
        comp = schemas[target.rsplit("/", 1)[1]]
        config_ref = comp["properties"]["configuration"]
        config = build(config_ref, "configuration", True, frozenset(), 0)
        config["key"] = "configuration"
        entry = {"identifier": identifier, "configuration": config}
        if identifier == "com.jamf.ddm-configuration-profile":
            entry["freeform"] = "profile"
        elif identifier == "com.jamf.ddm.custom-declarations":
            entry["freeform"] = "declarations"
        components[identifier] = entry

    create = schemas["CreateBlueprintRequest"]["properties"]
    step = schemas["BlueprintStep"]["properties"]
    limits = {
        "nameMin": create["name"].get("minLength"), "nameMax": create["name"].get("maxLength"),
        "descriptionMax": create["description"].get("maxLength"), "stepsMax": create["steps"].get("maxItems"),
        "componentsMin": step["components"].get("minItems"), "componentsMax": step["components"].get("maxItems"),
        "stepNameMax": step["name"].get("maxLength"), "predicateMax": step["activationPredicate"].get("maxLength"),
    }
    unsupported = ["com.apple.font", "com.apple.webClip.managed"]
    catalog = {
        "formatVersion": 1,
        "source": "Jamf Platform Blueprints API (OpenAPI)",
        "apiVersion": spec.get("info", {}).get("version"),
        "limits": limits,
        "unsupportedPayloadTypes": unsupported,
        "components": components,
    }
    out = Path(__file__).resolve().parent.parent / "Resources/JamfComponents/jamf-blueprint-components.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(catalog, indent=1, sort_keys=True) + "\n")
    print(f"wrote {out} ({len(components)} components)")


main()
