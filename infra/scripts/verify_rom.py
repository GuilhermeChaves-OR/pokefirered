#!/usr/bin/env python3
"""Validate the structural GBA header of a built Pokémon FireRed ROM.

This checks file readability, the expected title/game code/software revision,
the GBA fixed header byte, and the header complement checksum. It also records
SHA-1 and SHA-256 for traceability. It does not prove gameplay correctness.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path
from typing import Any

HEADER_SIZE = 0xC0
TITLE_START = 0xA0
TITLE_END = 0xAC
GAME_CODE_START = 0xAC
GAME_CODE_END = 0xB0
FIXED_VALUE_OFFSET = 0xB2
SOFTWARE_REVISION_OFFSET = 0xBC
CHECKSUM_OFFSET = 0xBD


class RomValidationError(ValueError):
    """Raised when a ROM fails the structural header checks."""


def validate_rom(
    rom_path: str | Path,
    expected_title: str = "POKEMON FIRE",
    expected_game_code: str = "BPRE",
    expected_revision: int = 1,
) -> dict[str, Any]:
    path = Path(rom_path)
    if not path.is_file():
        raise RomValidationError(f"ROM file does not exist: {path}")
    if not 0 <= expected_revision <= 0xFF:
        raise ValueError("expected_revision must be between 0 and 255")

    sha1 = hashlib.sha1()
    sha256 = hashlib.sha256()
    size_bytes = 0

    with path.open("rb") as stream:
        header = stream.read(HEADER_SIZE)
        if len(header) < HEADER_SIZE:
            raise RomValidationError(
                f"ROM is too small for a GBA header: {len(header)} bytes"
            )

        sha1.update(header)
        sha256.update(header)
        size_bytes += len(header)

        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            sha1.update(chunk)
            sha256.update(chunk)
            size_bytes += len(chunk)

    try:
        title = header[TITLE_START:TITLE_END].decode("ascii").rstrip("\x00 ")
        game_code = header[GAME_CODE_START:GAME_CODE_END].decode("ascii")
    except UnicodeDecodeError as exc:
        raise RomValidationError("ROM title or game code is not valid ASCII") from exc

    fixed_value = header[FIXED_VALUE_OFFSET]
    software_revision = header[SOFTWARE_REVISION_OFFSET]
    stored_checksum = header[CHECKSUM_OFFSET]
    calculated_checksum = (-(sum(header[TITLE_START:CHECKSUM_OFFSET]) + 0x19)) & 0xFF

    failures: list[str] = []
    if title != expected_title:
        failures.append(f"title mismatch: expected {expected_title!r}, got {title!r}")
    if game_code != expected_game_code:
        failures.append(
            f"game code mismatch: expected {expected_game_code!r}, got {game_code!r}"
        )
    if fixed_value != 0x96:
        failures.append(
            f"GBA fixed header byte mismatch: expected 0x96, got 0x{fixed_value:02X}"
        )
    if software_revision != expected_revision:
        failures.append(
            "software revision mismatch: "
            f"expected {expected_revision}, got {software_revision}"
        )
    if stored_checksum != calculated_checksum:
        failures.append(
            "GBA header checksum mismatch: "
            f"stored 0x{stored_checksum:02X}, calculated 0x{calculated_checksum:02X}"
        )

    if failures:
        raise RomValidationError("; ".join(failures))

    return {
        "valid": True,
        "file": path.name,
        "size_bytes": size_bytes,
        "title": title,
        "game_code": game_code,
        "software_revision": software_revision,
        "fixed_header_byte": f"0x{fixed_value:02X}",
        "header_checksum": f"0x{stored_checksum:02X}",
        "sha1": sha1.hexdigest(),
        "sha256": sha256.hexdigest(),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rom", type=Path, help="ROM file to validate")
    parser.add_argument("--expected-title", default="POKEMON FIRE")
    parser.add_argument("--expected-game-code", default="BPRE")
    parser.add_argument(
        "--expected-revision",
        type=int,
        default=1,
        help="expected GBA software revision byte at offset 0xBC (default: 1)",
    )
    parser.add_argument(
        "--json-output",
        type=Path,
        help="optional path to write the validation report as JSON",
    )
    args = parser.parse_args()

    try:
        report = validate_rom(
            args.rom,
            expected_title=args.expected_title,
            expected_game_code=args.expected_game_code,
            expected_revision=args.expected_revision,
        )
    except (OSError, RomValidationError, ValueError) as exc:
        print(f"ROM validation FAILED: {exc}", file=sys.stderr)
        return 1

    rendered = json.dumps(report, indent=2, sort_keys=True)
    print(rendered)
    if args.json_output:
        args.json_output.parent.mkdir(parents=True, exist_ok=True)
        args.json_output.write_text(rendered + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
