#!/usr/bin/env python3

# This script will combine two yaml files. It will merge the two yaml and prefer the values in arg2 unless --prefer-package is used
# arg1 = package yaml (the seed file from a kasm install package)
# arg2 = engineering yaml (the file that the engineers configure with extra options)
# arg3 = the output file of the combined
# arg4 = --prefer-package, use the value in the package yaml over the engineers (Optional)

# Lets the script load on Python 3.9, where the "list | None" annotation below fails
from __future__ import annotations

import argparse
import re
import sys
import uuid
import yaml

# Keys listed here will always use package's value, even when engineering also defines them.
# Command-line --prefer-package keys are merged with this list at runtime.
PREFER_PACKAGE_KEYS: list[str] = [
    "alembic_version"
]

def _literal_str_representer(dumper, data):
    if '\n' in data:
        return dumper.represent_scalar('tag:yaml.org,2002:str', data, style='|')
    return dumper.represent_scalar('tag:yaml.org,2002:str', data)

yaml.add_representer(str, _literal_str_representer)
yaml.add_representer(
    type(None),
    lambda dumper, _: dumper.represent_scalar('tag:yaml.org,2002:null', 'null'),
)

def deep_merge(
    package: dict,
    eng: dict,
    prefer_package: set,
    overridden: list,
    kept: list,
    path: str = "",
    package_wins: bool = False,
) -> dict:
    merged = dict(package)
    for key, eng_value in eng.items():
        full_path = f"{path}.{key}" if path else key

        if key not in package:
            merged[key] = eng_value
            continue

        pkg_value = package[key]
        subtree_package_wins = package_wins or key in prefer_package

        if isinstance(pkg_value, dict) and isinstance(eng_value, dict):
            merged[key] = deep_merge(
                pkg_value, eng_value, prefer_package, overridden, kept,
                full_path, subtree_package_wins,
            )
        elif isinstance(pkg_value, list) and isinstance(eng_value, list):
            merged[key] = merge_lists(
                pkg_value, eng_value, prefer_package, overridden, kept,
                full_path, subtree_package_wins,
            )
        elif pkg_value == eng_value:
            merged[key] = pkg_value
        else:
            placeholder = _is_uuid_placeholder(pkg_value) or _is_uuid_placeholder(eng_value)
            if subtree_package_wins:
                merged[key] = pkg_value
                if not placeholder:
                    kept.append(full_path)
            else:
                merged[key] = eng_value
                if not placeholder:
                    overridden.append(full_path)

    return merged

def _is_uuid_placeholder(value) -> bool:
    return isinstance(value, str) and value.startswith("${uuid:")

def detect_identity_key(package: list, eng: list) -> list | None:
    rows = package + eng
    if not rows or not all(isinstance(r, dict) for r in rows):
        return None

    def unique(key: list) -> bool:
        def ids(lst):
            return [tuple(r.get(f) for f in key) for r in lst]
        return len(set(ids(package))) == len(package) and len(set(ids(eng))) == len(eng)

    if not all("name" in r for r in rows):
        # Rows without a name column (zones, users, memberships, permissions) identify by
        # a shared *_id column that is unique within each list, placeholders included: an
        # engineering row that reuses the package's exact ${uuid:...} token (zones reuse
        # ${uuid:zone_id:1}) replaces that package row instead of being appended beside it.
        # Rows whose tokens differ, which is every other case, are appended as before.
        common = set.intersection(*(set(r) for r in rows))
        id_keys = sorted(f for f in common if f.endswith("_id") and unique([f]))
        return [id_keys[0]] if id_keys else None

    if unique(["name"]):
        return ["name"]

    common = set.intersection(*(set(r) for r in rows)) - {"name"}
    candidates = [
        f for f in common
        if not all(_is_uuid_placeholder(r.get(f)) for r in rows)
    ]
    candidates.sort(key=lambda f: (not (f.endswith("_id") or f.endswith("_name")), f))

    key = ["name"]
    for field in candidates:
        key.append(field)
        if unique(key):
            return key
    return None

def merge_lists(
    package: list,
    eng: list,
    prefer_package: set,
    overridden: list,
    kept: list,
    path: str = "",
    package_wins: bool = False,
) -> list:
    key = detect_identity_key(package, eng)

    if key is not None:
        def identity(row: dict) -> tuple:
            return tuple(row.get(f) for f in key)

        merged = list(package)
        index = {identity(row): i for i, row in enumerate(merged)}
        for row in eng:
            ident = identity(row)
            if ident in index:
                row_path = f"{path}[{','.join(f'{f}={row.get(f)}' for f in key)}]"
                merged[index[ident]] = deep_merge(
                    merged[index[ident]], row, prefer_package, overridden, kept,
                    row_path, package_wins,
                )
            else:
                index[ident] = len(merged)
                merged.append(row)
        return merged

    merged = list(package)
    for row in eng:
        if row not in merged:
            merged.append(row)
    return merged

def merge_yaml_files(package_path: str, eng_path: str, prefer_package: list[str]) -> dict:
    with open(package_path) as f:
        data1 = yaml.safe_load(f) or {}
    with open(eng_path) as f:
        data2 = yaml.safe_load(f) or {}

    overridden: list[str] = []
    kept: list[str] = []
    merged = deep_merge(data1, data2, set(prefer_package), overridden, kept)

    if overridden:
        print(f"Overriding from '{package_path}' with '{eng_path}': {sorted(overridden)}", file=sys.stderr)
    if kept:
        print(f"Keeping '{package_path}' values for: {sorted(kept)}", file=sys.stderr)

    return merged

def swap_uuids(content: str) -> str:
    pattern = r"\$\{uuid[^}]*\}"
    tokens = sorted({m.group(0) for m in re.finditer(pattern, content)})
    uuids: dict[str, str] = {}
    for token in tokens:
        # One UUID per placeholder, however the YAML emitter wrapped it: a token folded
        # across lines must resolve to the same id as its single-line spelling.
        key = re.sub(r"\s+", " ", token)
        new_uuid = uuids.setdefault(key, str(uuid.uuid4()))
        print(f"Replacing UUID placeholder: ({key}) with ({new_uuid})", file=sys.stderr)
        content = content.replace(token, new_uuid)
    return content


def main():
    parser = argparse.ArgumentParser(description="Merge two YAML files, second file wins by default.")
    parser.add_argument("package", help="Base YAML file")
    parser.add_argument("eng", help="Override YAML file")
    parser.add_argument("output", nargs="?", help="Output file (default: stdout)")
    parser.add_argument(
        "--prefer-package",
        nargs="+",
        metavar="KEY",
        default=[],
        help="Keys where package's value takes precedence over engineering's",
    )
    args = parser.parse_args()

    prefer_keys = list(dict.fromkeys(PREFER_PACKAGE_KEYS + args.prefer_package))
    merged = merge_yaml_files(args.package, args.eng, prefer_keys)

    # width=inf: never fold long scalars. PyYAML's default 80 columns split placeholders such as
    # ${uuid:aws_config_id:Eu-Central-1 Docker Agent Autoscale Config} across two lines,
    # and the folded copy was swapped for a different UUID than the unfolded one (FK violation on import).
    yaml_output = yaml.dump(merged, default_flow_style=False, allow_unicode=True, sort_keys=True, width=float("inf"))
    yaml_output = swap_uuids(yaml_output)

    if args.output:
        with open(args.output, "w") as f:
            f.write(yaml_output)
        print(f"Merged output written to '{args.output}'", file=sys.stderr)
    else:
        sys.stdout.write(yaml_output)


if __name__ == "__main__":
    main()