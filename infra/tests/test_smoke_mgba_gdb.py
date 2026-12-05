from __future__ import annotations

import os
import subprocess
from pathlib import Path

SCRIPT = (
    Path(__file__).resolve().parents[1]
    / "scripts"
    / "smoke-mgba-gdb.sh"
)


def write_executable(path: Path, content: str) -> Path:
    path.write_text(content, encoding="utf-8")
    path.chmod(0o755)
    return path


def run_smoke(tmp_path: Path, *, mgba_body: str, gdb_body: str) -> subprocess.CompletedProcess[str]:
    rom = tmp_path / "test.gba"
    rom.write_bytes(b"test rom")
    mgba = write_executable(tmp_path / "mock-mgba", mgba_body)
    gdb = write_executable(tmp_path / "mock-gdb", gdb_body)

    env = os.environ.copy()
    env.update(
        {
            "MGBA_BIN": str(mgba),
            "GDB_BIN": str(gdb),
            "MGBA_STARTUP_TIMEOUT": "3",
        }
    )

    return subprocess.run(
        [str(SCRIPT), str(rom)],
        check=False,
        capture_output=True,
        text=True,
        env=env,
        timeout=10,
    )


def test_smoke_script_connects_and_reads_arm_registers(tmp_path: Path) -> None:
    result = run_smoke(
        tmp_path,
        mgba_body="#!/bin/sh\nexec sleep 30\n",
        gdb_body=(
            "#!/bin/sh\n"
            "printf 'r0             0x0\\npc             0x08000000\\ncpsr           0x1f\\n'\n"
        ),
    )

    assert result.returncode == 0, result.stdout + result.stderr
    assert "PASS: mGBA loaded the ROM" in result.stdout
    assert "PASS: GDB returned ARM register state" in result.stdout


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
