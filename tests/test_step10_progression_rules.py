from __future__ import annotations

import importlib.util
import json
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]

_spec = importlib.util.spec_from_file_location(
    "mhwilds_progression_rules",
    ROOT / "ap_world" / "progression_rules.py",
)
assert _spec is not None and _spec.loader is not None
progression_rules = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(progression_rules)

_catalog = json.loads(
    (ROOT / "ap_world" / "data" / "quest_catalog.json").read_text(encoding="utf-8")
)
_CATEGORY_BY_MISSION_TYPE = {
    0: "main",
    2: "free",
    6: "event",
    7: "challenge",
    8: "arena",
}
QUESTS = tuple(
    {
        **quest,
        "category": _CATEGORY_BY_MISSION_TYPE.get(quest.get("mission_type"), "unknown"),
    }
    for quest in _catalog["quests"]
)


def test_quest_level_rarity_curve():
    expected = {
        1: 1,
        2: 1,
        3: 2,
        4: 3,
        5: 4,
        6: 5,
        7: 6,
        8: 7,
        9: 8,
        10: 8,
    }
    assert progression_rules.QUEST_LEVEL_TO_REQUIRED_RARITY == expected
    for level, rarity in expected.items():
        assert progression_rules.required_rarity_for_level(level) == rarity


def test_equipment_caps_are_fixed_by_goal():
    assert progression_rules.equipment_cap_for_goal(0) == 4
    assert progression_rules.equipment_cap_for_goal(1) == 8


def test_low_rank_level_three_logic_stays_r2_despite_r4_cap():
    quest = {"category": "main", "level": 3}
    assert progression_rules.required_rarity_for_quest(quest, 2) == 2
    assert progression_rules.required_rarity_for_quest(quest, 3) == 2
    assert progression_rules.required_rarity_for_quest(quest, 4) == 2


def test_challenge_and_arena_are_exempt_from_personal_equipment_progression_logic():
    challenge = {"category": "challenge", "level": 10}
    arena = {"category": "arena", "level": 10}
    assert progression_rules.required_rarity_for_quest(challenge, 8) == 1
    assert progression_rules.required_rarity_for_quest(arena, 8) == 1


def test_unknown_or_missing_quest_level_is_safe_r1():
    assert progression_rules.required_rarity_for_quest({"category": "free"}, 8) == 1
    assert progression_rules.required_rarity_for_quest({"category": "free", "level": None}, 8) == 1


def test_progressive_copy_counts_cover_every_supported_cap():
    assert progression_rules.progressive_copies_for_cap(1) == 0
    assert progression_rules.progressive_copies_for_cap(2) == 1
    assert progression_rules.progressive_copies_for_cap(3) == 2
    assert progression_rules.progressive_copies_for_cap(4) == 3
    assert progression_rules.progressive_copies_for_cap(8) == 7


@pytest.mark.parametrize("cap", [0, 9, 99])
def test_invalid_equipment_caps_are_rejected(cap: int):
    with pytest.raises(ValueError):
        progression_rules.progressive_copies_for_cap(cap)


def _standard_quest_pool(low_rank: bool) -> tuple[dict, ...]:
    quests = tuple(q for q in QUESTS if q["category"] in {"main", "free"})
    if low_rank:
        quests = tuple(q for q in quests if isinstance(q.get("level"), int) and q["level"] <= 3)
    return quests


def _assert_progression_capacity(quests: tuple[dict, ...], cap: int) -> None:
    """Necessary no-self-lock check independent of Archipelago's random fill.

    To unlock rarity Rn the seed must have room to place both weapon and armor
    progressive copies for all previous tiers in locations accessible before
    Rn. This does not replace full multi-seed sphere generation, but catches the
    structural deadlock where a required progressive item has nowhere legal to
    appear before its own gate.
    """

    for target_rarity in range(2, cap + 1):
        accessible_before_target = sum(
            progression_rules.required_rarity_for_quest(q, cap) < target_rarity
            for q in quests
        )
        progressive_items_needed = 2 * (target_rarity - 1)
        assert accessible_before_target >= progressive_items_needed, (
            target_rarity,
            accessible_before_target,
            progressive_items_needed,
        )


def test_low_rank_pool_has_capacity_through_r4():
    _assert_progression_capacity(_standard_quest_pool(low_rank=True), 4)


def test_high_rank_standard_pool_has_capacity_through_r8():
    _assert_progression_capacity(_standard_quest_pool(low_rank=False), 8)
