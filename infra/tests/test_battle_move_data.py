from __future__ import annotations

from pathlib import Path
import sys

SCRIPT_DIR = Path(__file__).resolve().parents[1] / "scripts"
sys.path.insert(0, str(SCRIPT_DIR))

from audit_move_data import audit_move_data  # noqa: E402


def test_repository_move_table_has_explicit_valid_categories() -> None:
    repo_root = Path(__file__).resolve().parents[2]
    source = (repo_root / "src/data/battle_moves.h").read_text(encoding="utf-8")
    report = audit_move_data(source)

    assert report["valid"], report["errors"]
    assert report["total_moves"] == 355
    assert sum(report["category_counts"].values()) == 355
    assert set(report["category_counts"]) == {
        "MOVE_CATEGORY_PHYSICAL",
        "MOVE_CATEGORY_SPECIAL",
        "MOVE_CATEGORY_STATUS",
    }


def test_tackle_matches_expected_physical_move_data() -> None:
    source = """
    [MOVE_TACKLE] =
    {
        .effect = EFFECT_HIT,
        .power = 40,
        .type = TYPE_NORMAL,
        .category = MOVE_CATEGORY_PHYSICAL,
    },
    """
    report = audit_move_data(source)

    assert report["valid"], report["errors"]
    assert report["moves"]["MOVE_TACKLE"] == {
        "category": "MOVE_CATEGORY_PHYSICAL",
        "power": 40,
        "type": "TYPE_NORMAL",
    }


def test_audit_rejects_missing_move_category() -> None:
    source = """
    [MOVE_TEST] =
    {
        .power = 40,
        .type = TYPE_NORMAL,
    },
    """
    report = audit_move_data(source)

    assert not report["valid"]
    assert any("exactly one .category" in error for error in report["errors"])


def test_audit_rejects_multiple_move_categories() -> None:
    source = """
    [MOVE_TEST] =
    {
        .power = 40,
        .type = TYPE_NORMAL,
        .category = MOVE_CATEGORY_PHYSICAL,
        .category = MOVE_CATEGORY_SPECIAL,
    },
    """
    report = audit_move_data(source)

    assert not report["valid"]
    assert any("exactly one .category" in error for error in report["errors"])


def test_audit_rejects_invalid_category() -> None:
    source = """
    [MOVE_TEST] =
    {
        .power = 40,
        .type = TYPE_NORMAL,
        .category = MOVE_CATEGORY_UNKNOWN,
    },
    """
    report = audit_move_data(source)

    assert not report["valid"]
    assert any("invalid category" in error for error in report["errors"])
