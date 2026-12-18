from pathlib import Path
import json
import re

ROOT = Path(__file__).resolve().parents[1]


def load(relative: str):
    return json.loads((ROOT / relative).read_text(encoding="utf-8"))


def read(relative: str) -> str:
    return (ROOT / relative).read_text(encoding="utf-8")


def test_canonical_titles_cover_exactly_the_runtime_catalog():
    catalog = load("ap_world/data/quest_catalog.json")["quests"]
    titles = load("ap_world/data/canonical_quest_titles.json")

    catalog_ids = {int(quest["id"]) for quest in catalog}
    title_ids = {int(quest_id) for quest_id in titles}

    assert len(catalog_ids) == 206
    assert len(title_ids) == 206
    assert title_ids == catalog_ids


def test_canonical_titles_are_clean_unique_protocol_names():
    titles = load("ap_world/data/canonical_quest_titles.json")
    values = list(titles.values())

    assert len(values) == len(set(values)) == 206
    for title in values:
        assert isinstance(title, str)
        assert title.strip() == title
        assert title
        assert "<REF" not in title
        assert "<EMID" not in title
        assert not re.search(r"[\u3040-\u30ff\u3400-\u9fff]", title)


def test_known_canonical_title_anchors_across_content_updates():
    titles = load("ap_world/data/canonical_quest_titles.json")

    assert titles["39"] == "Repel the Guardian Arkveld"
    assert titles["136"] == "Rath-from-Above, Go!"
    assert titles["414"] == "The Entrancing Water Dancer"
    assert titles["428"] == "Arena: Chatacabra"
    assert titles["533"] == "The Sea-Born Lord"
    assert titles["584"] == "Specter of Their Sins"
    assert titles["585"] == "Event: The Dreamer's Stairway"
    assert titles["600"] == "Hunting Exercise: Tempered Rey Dau"
    assert titles["616"] == "A Royal Request"
    assert titles["623"] == "Event: Unchained Arkveld"
    assert titles["686"] == "Ghosts Pay No Heed to Tomorrow"


def test_ap_location_names_consume_only_canonical_titles():
    helpers = read("ap_world/data/quests.py")
    locations = read("ap_world/locations.py")

    assert 'pkgutil.get_data(__package__, "canonical_quest_titles.json")' in helpers
    assert 'quest["canonical_title"] = CANONICAL_QUEST_TITLES[quest_id]' in helpers
    assert 'quest["title"] = quest["canonical_title"]' in helpers
    assert 'LOCALIZED_TITLE_OVERRIDES' in helpers
    assert 'return f"Clear Quest {quest[\'id\']}: {quest[\'title\']}"' in locations


def test_numeric_location_addresses_remain_unchanged_by_renames():
    locations = read("ap_world/locations.py")
    assert "LOCATION_ID_BASE = 9_500_000" in locations
    assert "return LOCATION_ID_BASE + int(quest_id)" in locations
