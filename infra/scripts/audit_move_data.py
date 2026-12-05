#!/usr/bin/env python3
"""Audit explicit physical/special/status categories in battle move data."""
from __future__ import annotations

import argparse
import json
import re
import sys
from collections import Counter
from pathlib import Path
from typing import Any

ENTRY_RE = re.compile(
    r"^\s*\[(MOVE_[A-Z0-9_]+)\]\s*=\s*\{(.*?)^\s*\},",
    re.MULTILINE | re.DOTALL,
)
CATEGORY_RE = re.compile(r"^\s*\.category\s*=\s*(\w+)\s*,", re.MULTILINE)
POWER_RE = re.compile(r"^\s*\.power\s*=\s*(\d+)\s*,", re.MULTILINE)
TYPE_RE = re.compile(r"^\s*\.type\s*=\s*(\w+)\s*,", re.MULTILINE)

VALID_CATEGORIES = {
    "MOVE_CATEGORY_PHYSICAL",
    "MOVE_CATEGORY_SPECIAL",
    "MOVE_CATEGORY_STATUS",
}

EXPECTED_MOVE_DATA = {
    "MOVE_TACKLE": {
        "category": "MOVE_CATEGORY_PHYSICAL",
        "power": 40,
        "type": "TYPE_NORMAL",
    }
}


def audit_move_data(source: str) -> dict[str, Any]:
    entries: dict[str, dict[str, Any]] = {}
    counts: Counter[str] = Counter()
    errors: list[str] = []

    for match in ENTRY_RE.finditer(source):
        move_name, body = match.groups()
        if move_name in entries:
            errors.append(f"duplicate move entry: {move_name}")
            continue

        categories = CATEGORY_RE.findall(body)
        powers = POWER_RE.findall(body)
        types = TYPE_RE.findall(body)

        if len(categories) != 1:
            errors.append(
                f"{move_name}: expected exactly one .category field, found {len(categories)}"
            )
            continue
        category = categories[0]
        if category not in VALID_CATEGORIES:
            errors.append(f"{move_name}: invalid category {category}")

        entry: dict[str, Any] = {"category": category}
        if len(powers) == 1:
            entry["power"] = int(powers[0])
        if len(types) == 1:
            entry["type"] = types[0]
        entries[move_name] = entry
        counts[category] += 1

    if not entries:
        errors.append("no move entries found")

    for move_name, expected in EXPECTED_MOVE_DATA.items():
        actual = entries.get(move_name)
        if actual is None:
            errors.append(f"required move entry missing: {move_name}")
            continue
        for field, expected_value in expected.items():
            if actual.get(field) != expected_value:
                errors.append(
                    f"{move_name}: expected {field}={expected_value!r}, "
                    f"got {actual.get(field)!r}"
                )

    return {
        "valid": not errors,
        "total_moves": len(entries),
        "category_counts": dict(sorted(counts.items())),
        "errors": errors,
        "moves": entries,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "source",
        nargs="?",
        type=Path,
        default=Path("src/data/battle_moves.h"),
        help="battle move data source (default: src/data/battle_moves.h)",
    )
    parser.add_argument("--json-output", type=Path)
    args = parser.parse_args()

    try:
        report = audit_move_data(args.source.read_text(encoding="utf-8"))
    except OSError as exc:
        print(f"Move-data audit FAILED: {exc}", file=sys.stderr)
        return 1

    # Omit per-move details from normal CLI output; the full report remains
    # available to tests and can be written as JSON when requested.
    printable = {key: value for key, value in report.items() if key != "moves"}
    rendered = json.dumps(printable, indent=2, sort_keys=True)
    print(rendered)
    if args.json_output:
        args.json_output.parent.mkdir(parents=True, exist_ok=True)
        args.json_output.write_text(
            json.dumps(report, indent=2, sort_keys=True) + "\n",
            encoding="utf-8",
        )
    return 0 if report["valid"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
