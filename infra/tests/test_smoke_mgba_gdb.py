from __future__ import annotations

import os
import subprocess
from pathlib import Path

SCRIPT = (
    Path(__file__).resolve().parents[1]
    / "scripts"
    / "smoke-mgba-gdb.sh"
)

REGISTER_OUTPUT = (
    "r0             0x0\n"
    "pc             0x08000000\n"
    "cpsr           0x1f\n"
)

SYMBOL_OUTPUT = (
    'Symbol "CalculateBaseDamage" is a function at address 0x08012345.\n'
    'Symbol "gBattleMoveDamage" is static storage at address 0x02037000.\n'
    'Symbol "gBattleMons" is static storage at address 0x02037010.\n'
    'Symbol "gBattleScripting" is static storage at address 0x02038000.\n'
)


def write_executable(path: Path, content: str) -> Path:
    path.write_text(content, encoding="utf-8")
    path.chmod(0o755)
    return path


def run_smoke(
    tmp_path: Path,
    *,
    mgba_body: str,
    gdb_body: str,
    with_elf: bool = True,
) -> subprocess.CompletedProcess[str]:
    rom = tmp_path / "test.gba"
    rom.write_bytes(b"test rom")
    args = [str(SCRIPT), str(rom)]
    if with_elf:
        elf = tmp_path / "test.elf"
        elf.write_bytes(b"test elf")
        args.append(str(elf))

    mgba = write_executable(tmp_path / "mock-mgba", mgba_body)
    gdb = write_executable(tmp_path / "mock-gdb", gdb_body)

    env = os.environ.copy()
    env.update(
        {
            "MGBA_BIN": str(mgba),
            "GDB_BIN": str(gdb),
            "MGBA_STARTUP_TIMEOUT": "3",
            "MGBA_SKIP_GDB_PORT_CHECK": "1",
        }
    )

    return subprocess.run(
        args,
        check=False,
        capture_output=True,
        text=True,
        env=env,
        timeout=10,
    )


def test_smoke_script_connects_and_resolves_all_battle_symbols(tmp_path: Path) -> None:
    result = run_smoke(
        tmp_path,
        mgba_body="#!/bin/sh\nexec sleep 30\n",
        gdb_body=(
            "#!/bin/sh\n"
            f"printf '%s' '{REGISTER_OUTPUT}'\n"
            f"printf '%s' '{SYMBOL_OUTPUT}'\n"
        ),
    )

    assert result.returncode == 0, result.stdout + result.stderr
    assert "PASS: mGBA loaded the ROM" in result.stdout
    assert "PASS: GDB returned ARM register state" in result.stdout
    assert "PASS: GDB resolved all required battle debug symbols" in result.stdout


def test_smoke_script_fails_when_one_battle_symbol_is_missing(tmp_path: Path) -> None:
    partial_symbols = SYMBOL_OUTPUT.replace(
        'Symbol "gBattleScripting" is static storage at address 0x02038000.\n',
        "",
    )
    result = run_smoke(
        tmp_path,
        mgba_body="#!/bin/sh\nexec sleep 30\n",
        gdb_body=(
            "#!/bin/sh\n"
            f"printf '%s' '{REGISTER_OUTPUT}'\n"
            f"printf '%s' '{partial_symbols}'\n"
        ),
    )

    assert result.returncode == 1
    assert "required debug symbol: gBattleScripting" in result.stderr


def test_smoke_script_supports_register_only_mode(tmp_path: Path) -> None:
    result = run_smoke(
        tmp_path,
        with_elf=False,
        mgba_body="#!/bin/sh\nexec sleep 30\n",
        gdb_body=(
            "#!/bin/sh\n"
            f"printf '%s' '{REGISTER_OUTPUT}'\n"
        ),
    )

    assert result.returncode == 0, result.stdout + result.stderr
    assert "PASS: GDB returned ARM register state" in result.stdout
    assert "resolved all required battle debug symbols" not in result.stdout


def test_smoke_script_rejects_missing_emulator(tmp_path: Path) -> None:
    rom = tmp_path / "test.gba"
    rom.write_bytes(b"test rom")
    env = os.environ.copy()
    env["MGBA_BIN"] = str(tmp_path / "does-not-exist")
    env["GDB_BIN"] = "/bin/true"

    result = subprocess.run(
        [str(SCRIPT), str(rom)],
        check=False,
        capture_output=True,
        text=True,
        env=env,
        timeout=5,
    )

    assert result.returncode == 1
    assert "mGBA executable not found" in result.stderr


def test_smoke_script_rejects_missing_elf(tmp_path: Path) -> None:
    rom = tmp_path / "test.gba"
    rom.write_bytes(b"test rom")
    env = os.environ.copy()
    env["MGBA_BIN"] = "/bin/true"
    env["GDB_BIN"] = "/bin/true"

    result = subprocess.run(
        [str(SCRIPT), str(rom), str(tmp_path / "missing.elf")],
        check=False,
        capture_output=True,
        text=True,
        env=env,
        timeout=5,
    )

    assert result.returncode == 1
    assert "ELF with debug symbols not found" in result.stderr


def test_smoke_script_rejects_missing_rom(tmp_path: Path) -> None:
    env = os.environ.copy()
    env["MGBA_BIN"] = "/bin/true"
    env["GDB_BIN"] = "/bin/true"

    result = subprocess.run(
        [str(SCRIPT), str(tmp_path / "missing.gba")],
        check=False,
        capture_output=True,
        text=True,
        env=env,
        timeout=5,
    )

    assert result.returncode == 1
    assert "ROM not found" in result.stderr
