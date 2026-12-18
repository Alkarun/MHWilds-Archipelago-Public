from __future__ import annotations

import importlib.util
import json
import random
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]


def _load_module(name: str, relative_path: str):
    spec = importlib.util.spec_from_file_location(name, ROOT / relative_path)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


quest_randomizer = _load_module(
    "mhwilds_quest_randomizer",
    "ap_world/quest_randomizer.py",
)
progression_rules = _load_module(
    "mhwilds_progression_rules_step14",
    "ap_world/progression_rules.py",
)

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
        "id": int(quest["id"]),
        "category": _CATEGORY_BY_MISSION_TYPE.get(quest.get("mission_type"), "unknown"),
    }
    for quest in _catalog["quests"]
)
QUESTS_BY_ID = {quest["id"]: quest for quest in QUESTS}
FREE_QUESTS = tuple(q for q in QUESTS if q["category"] == "free")
EVENT_QUESTS = tuple(q for q in QUESTS if q["category"] == "event")
CHALLENGE_QUESTS = tuple(q for q in QUESTS if q["category"] == "challenge")


def _enabled_free_quests(*, low_rank: bool) -> tuple[dict, ...]:
    if not low_rank:
        return FREE_QUESTS
    return tuple(
        quest
        for quest in FREE_QUESTS
        if isinstance(quest.get("level"), int) and quest["level"] <= 3
    )


def test_randomizer_disabled_produces_no_mapping():
    mapping = quest_randomizer.build_mapping(
        FREE_QUESTS,
        QUESTS,
        random.Random(1),
        enabled=False,
    )
    assert mapping == {}


@pytest.mark.parametrize("low_rank", [True, False])
def test_mapping_is_deterministic_for_same_seed(low_rank: bool):
    logical = _enabled_free_quests(low_rank=low_rank)
    first = quest_randomizer.build_mapping(
        logical,
        QUESTS,
        random.Random(20260916),
        enabled=True,
    )
    second = quest_randomizer.build_mapping(
        logical,
        QUESTS,
        random.Random(20260916),
        enabled=True,
    )
    assert first == second


def test_randomizer_is_unbounded_by_level_and_phase_but_same_stage():
    assert quest_randomizer.DIFFICULTY_DELTA is None

    original = {"id": 1, "category": "free", "level": 1, "stage": 7}
    high_rank = {"id": 2, "category": "free", "level": 9, "stage": 7}
    other_stage = {"id": 3, "category": "free", "level": 10, "stage": 8}

    candidates = quest_randomizer.candidate_donors(
        original,
        (original, high_rank, other_stage),
    )
    assert candidates == (high_rank,)


def test_cross_map_mode_allows_other_stage_free_donors():
    original = {"id": 1, "category": "free", "level": 2, "stage": 3}
    same_stage = {"id": 2, "category": "free", "level": 8, "stage": 3}
    other_stage = {"id": 3, "category": "free", "level": 8, "stage": 9}

    candidates = quest_randomizer.candidate_donors(
        original,
        (original, same_stage, other_stage),
        same_stage_required=False,
    )
    assert candidates == (same_stage, other_stage)


def test_event_randomizer_uses_only_normal_event_donors():
    original = {"id": 10, "category": "event", "level": 5, "stage": 1}
    event = {"id": 11, "category": "event", "level": 9, "stage": 1}
    challenge = {"id": 12, "category": "challenge", "level": 9, "stage": 1}
    free = {"id": 13, "category": "free", "level": 5, "stage": 1}

    candidates = quest_randomizer.candidate_donors(
        original,
        (original, event, challenge, free),
        include_events=True,
    )
    assert candidates == (event,)


def test_full_catalog_event_mapping_is_seed_owned_when_enabled():
    mapping = quest_randomizer.build_mapping(
        FREE_QUESTS + EVENT_QUESTS,
        QUESTS,
        random.Random(20260922),
        enabled=True,
        include_events=True,
    )
    event_origins = [
        quest_id
        for quest_id in mapping
        if QUESTS_BY_ID[quest_id]["category"] == "event"
    ]
    assert event_origins
    assert quest_randomizer.validate_mapping(
        mapping,
        QUESTS_BY_ID,
        include_events=True,
    ) == ()


@pytest.mark.parametrize("seed", range(25))
def test_generated_mapping_respects_step16_safety_contract(seed: int):
    mapping = quest_randomizer.build_mapping(
        FREE_QUESTS,
        QUESTS,
        random.Random(seed),
        enabled=True,
    )

    assert mapping
    assert quest_randomizer.validate_mapping(mapping, QUESTS_BY_ID) == ()

    for logical_id, runtime_id in mapping.items():
        logical = QUESTS_BY_ID[logical_id]
        runtime = QUESTS_BY_ID[runtime_id]

        assert logical["category"] == "free"
        assert runtime["category"] == "free"
        assert logical["category"] not in {"main", "event", "challenge", "arena"}
        assert logical["stage"] == runtime["stage"]


def test_low_rank_origin_can_receive_high_rank_donor_on_same_stage():
    original = {"id": 1, "category": "free", "level": 2, "stage": 3}
    donor = {"id": 2, "category": "free", "level": 9, "stage": 3}
    assert quest_randomizer.candidate_donors(original, (original, donor)) == (donor,)

def test_non_free_quests_are_never_randomized_even_if_passed_as_origins():
    mapping = quest_randomizer.build_mapping(
        QUESTS,
        QUESTS,
        random.Random(7),
        enabled=True,
    )
    assert mapping
    assert all(QUESTS_BY_ID[quest_id]["category"] == "free" for quest_id in mapping)


def test_challenge_quests_are_never_randomized_even_with_events_enabled():
    mapping = quest_randomizer.build_mapping(
        FREE_QUESTS + EVENT_QUESTS + CHALLENGE_QUESTS,
        QUESTS,
        random.Random(20260922),
        enabled=True,
        include_events=True,
        same_stage_required=False,
    )
    assert mapping
    assert all(QUESTS_BY_ID[qid]["category"] != "challenge" for qid in mapping)
    assert all(QUESTS_BY_ID[donor]["category"] != "challenge" for donor in mapping.values())


def test_same_stage_contract_uses_identity_fallback_when_no_safe_donor_exists():
    original = {"id": 1, "category": "free", "level": 3, "stage": 99}
    other_stage = {"id": 2, "category": "free", "level": 3, "stage": 98}
    candidates = quest_randomizer.candidate_donors(original, (original, other_stage))
    assert candidates == (original,)


@pytest.mark.parametrize("seed", range(20))
def test_randomized_logic_is_never_easier_than_original(seed: int):
    mapping = quest_randomizer.build_mapping(
        FREE_QUESTS,
        QUESTS,
        random.Random(seed),
        enabled=True,
    )

    for logical_id, runtime_id in mapping.items():
        logical = QUESTS_BY_ID[logical_id]
        runtime = QUESTS_BY_ID[runtime_id]
        original_required = progression_rules.required_rarity_for_quest(logical, 8)
        donor_required = progression_rules.required_rarity_for_quest(runtime, 8)
        effective = progression_rules.required_rarity_for_randomized_quest(
            logical,
            runtime,
            8,
        )
        assert effective == max(original_required, donor_required)
        assert effective >= original_required
        assert effective >= donor_required


def test_step14_manifest_and_slot_data_contract_are_versioned():
    manifest = json.loads(
        (ROOT / "ap_world" / "archipelago.json").read_text(encoding="utf-8")
    )
    assert manifest["world_version"] == "0.0.24"

    world_source = (ROOT / "ap_world" / "world.py").read_text(encoding="utf-8")
    options_source = (ROOT / "ap_world" / "options.py").read_text(encoding="utf-8")

    assert '"protocol_version": 14' in world_source
    assert '"quest_randomizer"' in world_source
    assert '"mapping"' in world_source
    assert '"entries"' in world_source
    assert '"logical_stage"' in world_source
    assert '"runtime_stage"' in world_source
    assert '"same_stage_required": randomizer_same_stage' in world_source
    assert '"same_phase_required": False' in world_source
    assert '"difficulty_unbounded": True' in world_source
    assert '"runtime_apply": randomizer_enabled' in world_source
    assert "randomizer_enabled = bool(self.options.quest_randomizer.value)" in world_source
    assert "quest_randomizer: QuestRandomizer" in options_source
    assert "quest_randomizer_events" not in options_source
    assert "quest_randomizer_cross_map" not in options_source


def test_unified_randomizer_enables_events_and_cross_map():
    options_source = (ROOT / "ap_world" / "options.py").read_text(encoding="utf-8")
    world_source = (ROOT / "ap_world" / "world.py").read_text(encoding="utf-8")

    assert "quest_randomizer: QuestRandomizer" in options_source
    assert "QuestRandomizerEvents" not in options_source
    assert "QuestRandomizerCrossMap" not in options_source
    assert "include_events = randomizer_enabled" in world_source
    assert "same_stage_required = False" in world_source
    assert '"events_enabled"' not in world_source
    assert '"cross_map"' not in world_source


def test_runtime_apply_is_tied_to_explicit_randomizer_option():
    world_source = (ROOT / "ap_world" / "world.py").read_text(encoding="utf-8")
    assert '"enabled": randomizer_enabled' in world_source
    assert '"runtime_apply": randomizer_enabled' in world_source
    assert '"same_stage_required": randomizer_same_stage' in world_source
    assert '"events_enabled"' not in world_source
    assert '"cross_map"' not in world_source


def test_stable_location_identity_formula_is_unchanged():
    locations_source = (ROOT / "ap_world" / "locations.py").read_text(encoding="utf-8")
    assert "LOCATION_ID_BASE = 9_500_000" in locations_source
    assert "return LOCATION_ID_BASE + int(quest_id)" in locations_source