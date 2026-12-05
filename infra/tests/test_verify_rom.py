from __future__ import annotations

import sys
from pathlib import Path

import pytest

SCRIPT_DIR = Path(__file__).resolve().parents[1] / "scripts"
sys.path.insert(0, str(SCRIPT_DIR))

from verify_rom import RomValidationError, validate_rom  # noqa: E402


def make_valid_rom(
    path: Path,
    *,
    title: bytes = b"POKEMON FIRE",
    game_code: bytes = b"BPRE",
    revision: int = 1,
) -> Path:
    header = bytearray(0xC0)
    header[0xA0:0xAC] = title
    header[0xAC:0xB0] = game_code
    header[0xB2] = 0x96
    header[0xBC] = revision
    header[0xBD] = (-(sum(header[0xA0:0xBD]) + 0x19)) & 0xFF
    path.write_bytes(header + bytes([0xFF]) * 256)
    return path


def test_accepts_valid_firered_rev1_header(tmp_path: Path) -> None:
    rom = make_valid_rom(tmp_path / "pokefirered_rev1.gba")
    report = validate_rom(rom)

    assert report["valid"] is True
    assert report["title"] == "POKEMON FIRE"
    assert report["game_code"] == "BPRE"
    assert report["software_revision"] == 1
    assert report["size_bytes"] == 0xC0 + 256
    assert len(report["sha1"]) == 40
    assert len(report["sha256"]) == 64


def test_rejects_truncated_rom(tmp_path: Path) -> None:
    rom = tmp_path / "truncated.gba"
    rom.write_bytes(b"not-a-full-header")

    with pytest.raises(RomValidationError, match="too small"):
        validate_rom(rom)


def test_rejects_wrong_game_code(tmp_path: Path) -> None:
    rom = make_valid_rom(tmp_path / "wrong-code.gba", game_code=b"BPGE")

    with pytest.raises(RomValidationError, match="game code mismatch"):
        validate_rom(rom)


def test_rejects_wrong_title(tmp_path: Path) -> None:
    rom = make_valid_rom(tmp_path / "wrong-title.gba", title=b"POKEMON LEAF")

    with pytest.raises(RomValidationError, match="title mismatch"):
        validate_rom(rom)


def test_rejects_bad_fixed_header_byte(tmp_path: Path) -> None:
    rom = make_valid_rom(tmp_path / "bad-fixed-byte.gba")
    data = bytearray(rom.read_bytes())
    data[0xB2] = 0x00
    data[0xBD] = (-(sum(data[0xA0:0xBD]) + 0x19)) & 0xFF
    rom.write_bytes(data)

    with pytest.raises(RomValidationError, match="fixed header byte"):
        validate_rom(rom)


def test_rejects_wrong_software_revision(tmp_path: Path) -> None:
    rom = make_valid_rom(tmp_path / "wrong-revision.gba", revision=0)

    with pytest.raises(RomValidationError, match="software revision mismatch"):
        validate_rom(rom)


def test_rejects_bad_header_checksum(tmp_path: Path) -> None:
    rom = make_valid_rom(tmp_path / "bad-checksum.gba")
    data = bytearray(rom.read_bytes())
    data[0xBD] ^= 0xFF
    rom.write_bytes(data)

    with pytest.raises(RomValidationError, match="checksum mismatch"):
        validate_rom(rom)
