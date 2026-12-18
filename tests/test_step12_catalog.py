from pathlib import Path
import json

ROOT = Path(__file__).resolve().parents[1]


def read(relative: str) -> str:
    return (ROOT / relative).read_text(encoding="utf-8")


def catalog() -> dict:
    return json.loads(read("ap_world/data/quest_catalog.json"))


def test_runtime_catalog_ids_and_categories_stay_stable():
    quests = catalog()["quests"]
    ids = [int(quest["id"]) for quest in quests]

    assert len(quests) == 206
    assert len(ids) == len(set(ids)) == 206

    counts: dict[int, int] = {}
    for quest in quests:
        mission_type = int(quest["mission_type"])
        counts[mission_type] = counts.get(mission_type, 0) + 1

    assert counts == {0: 37, 2: 95, 6: 60, 7: 10, 8: 4}


def test_event_and_challenge_catalogs_are_separate():
    quests = catalog()["quests"]
    events = [q for q in quests if int(q["mission_type"]) == 6]
    challenges = [q for q in quests if int(q["mission_type"]) == 7]

    assert len(events) == 60
    assert len(challenges) == 10

    quest_helpers = read("ap_world/data/quests.py")
    locations = read("ap_world/locations.py")
    options = read("ap_world/options.py")

    assert '"event"' in quest_helpers
    assert '"challenge"' in quest_helpers
    assert "EXPECTED_PERSISTENT_EVENT_QUEST_COUNT: Final[int] = 60" in quest_helpers
    assert "EXPECTED_PERSISTENT_CHALLENGE_QUEST_COUNT: Final[int] = 10" in quest_helpers
    assert "TRANSIENT_FREE_CHALLENGES_SEEDABLE: Final[bool] = False" in quest_helpers
    assert "CHALLENGE_QUESTS" in quest_helpers
    assert "CHECKABLE_QUESTS" in locations
    assert 'quest.get("category") != "challenge"' in locations
    assert "CHALLENGE_QUESTS" not in locations
    assert "ChallengeQuestChecks" not in options
    assert "challenge_quest_checks" not in options


def test_numeric_location_addresses_do_not_depend_on_titles():
    locations = read("ap_world/locations.py")

    assert "LOCATION_ID_BASE = 9_500_000" in locations
    assert "return LOCATION_ID_BASE + int(quest_id)" in locations
    assert "quest_location_name(quest)" in locations


def test_step12_keeps_runtime_localized_and_canonical_titles_separate():
    quest_helpers = read("ap_world/data/quests.py")

    assert 'quest["runtime_title"] = runtime_title' in quest_helpers
    assert 'quest["localized_title"] = LOCALIZED_TITLE_OVERRIDES.get' in quest_helpers
    assert 'quest["canonical_title"] = CANONICAL_QUEST_TITLES[quest_id]' in quest_helpers
    assert 'quest["title"] = quest["canonical_title"]' in quest_helpers
    assert 'quest["persistent_event"] = category in PERSISTENT_EVENT_CATEGORIES' in quest_helpers
    assert 'quest["persistent_challenge"] = category in PERSISTENT_CHALLENGE_CATEGORIES' in quest_helpers
