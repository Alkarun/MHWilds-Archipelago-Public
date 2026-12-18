"""Verified Monster Hunter Wilds quest catalog helpers.

Raw IDs/mechanical metadata come from ``quest_catalog.json``, dumped from the
running game with REFramework.  Archipelago-facing quest names come from the
separate, Mission-ID keyed ``canonical_quest_titles.json`` so they are stable
regardless of the game's current display language.

Step 12 keeps three title concepts separate:
- ``runtime_title``: whatever text the current Wilds installation returned;
- ``localized_title``: recovered/localized diagnostic text where runtime REF or
  streamed Japanese text needed an override;
- ``canonical_title`` / ``title``: deterministic English AP protocol name.

Mission type 6 is the normal Event Quest catalog represented by this APWorld.
Mission type 7 is a distinct Challenge Quest family with predetermined gear and
time-ranking rules. Free Challenge quests are schedule-driven/rotating and are
intentionally outside the seedable catalog.
"""
from __future__ import annotations

import json
import pkgutil
from typing import Final


MISSION_TYPE_CATEGORY: Final[dict[int, str]] = {
    0: "main",
    2: "free",
    6: "event",
    7: "challenge",
    8: "arena",
}

# Exact counts from the verified 2026-09-10 runtime dump.
EXPECTED_CATEGORY_COUNTS: Final[dict[str, int]] = {
    "main": 37,
    "free": 95,
    "event": 60,
    "challenge": 10,
    "arena": 4,
}

# Keep normal Event, fixed-loadout Challenge, and rotating Free Challenge
# concepts separate. The current runtime catalog contains 60 type-6 Event
# quests and 10 type-7 Challenge quests. Free Challenge quests are not static
# seed locations because their availability follows the live schedule.
PERSISTENT_EVENT_CATEGORIES: Final[tuple[str, ...]] = ("event",)
EXPECTED_PERSISTENT_EVENT_QUEST_COUNT: Final[int] = 60
PERSISTENT_CHALLENGE_CATEGORIES: Final[tuple[str, ...]] = ("challenge",)
EXPECTED_PERSISTENT_CHALLENGE_QUEST_COUNT: Final[int] = 10
TRANSIENT_ROTATING_EVENTS_SEEDABLE: Final[bool] = False
TRANSIENT_FREE_CHALLENGES_SEEDABLE: Final[bool] = False

# Diagnostic/localized recovery only. These strings are never used as AP
# location identity after Step 12B.
FREE_LOCALIZED_TITLE_OVERRIDES: Final[dict[int, str]] = {
    136: "Rath-des-cieux, en avant !",
    137: "Rage du léviathan",
    138: "Gage de qualité de la Forge",
    139: "Aberrante atrocité",
    140: "Sécuriser le Vallon meurtri",
    144: "Délicieux débris",
    145: "Ce que nous protégeons",
    146: "L'expérience de Werner",
    147: "Capacité d'adaptation",
    148: "Sentinelle",
    149: "Le grand méchant loot",
    150: "Conflit incessant",
    151: "Abomination de fourrure, très mauvais poil",
    152: "Fauteurs de troubles",
    153: "Écho dans les Falaises",
    154: "Lutte pour la survie",
    616: "Une demande royale",
}

EVENT_LOCALIZED_TITLE_OVERRIDES: Final[dict[int, str]] = {
    418: "Rodéo des sables",
    419: "Chemicus Nocturnus",
    420: "Cacophonie Kut-Ku",
    421: "Flamme nocturne du désert",
    424: "Une langue bien pendue",
    425: "Tarentelle sous la pluie",
    426: "Tyrans des sables",
    450: "Un éclair silencieux",
    451: "Le chant du Quematrice",
    452: "Libéré, déchaîné",
    453: "Les filles de Carabosse",
    454: "Ce n'est pas très efficace...",
    459: "Mélancolie et cruauté",
    460: "Le roi d'un ciel lointain",
    496: "Jamais deux sans trois",
    497: "Ambiance toxique",
    498: "Une odeur de roussi",
    532: "Kut-Ku, grand maître de la forêt",
    535: "Des racines profondes",
    537: "Un enfer dévoilé",
    538: "Bonne pioche assurée",
    539: "Un air effrayant",
    540: "Panique à Wyveria",
    541: "Lames étincelantes dans le désert",
    542: "Ça jette un froid",
    543: "Une étrange énigme",
    544: "Toutes griffes dehors",
    546: "Maudite soit la flamme sombre",
    548: "La Furie de vivre",
    549: "Chorale de Congalala",
    550: "Un brasier au cœur de Wyveria",
    551: "Récolte chez les Hirabami",
    552: "Cela ne m'affecte pas...",
    553: "Des griffes sans maître",
    554: "Le Protocole Planetikos (sadique)",
    556: "Cœur de Judecca",
    558: "Solitude libératrice",
    560: "La neige a des dents",
    561: "Jeu de patience",
    562: "La Princesse et les Grenouilles",
    563: "Éblouissement éreintant",
    564: "Plus sombre qu'il n'y paraît",
    565: "Ciel et mer sans fin",
    571: "Néoptérons néons",
    572: "Sur ordre médical",
    580: "Le monarque mélodieux",
    584: "Spectre des péchés",
    586: "Berserker ultime",
    587: "La merveille blanche",
    588: "Le roi des singes",
    589: "Plainte des voisins",
    590: "Brute sanguinaire",
    591: "Mission spéciale : éliminer le Gogmazios",
    609: "Souverain du désert",
    610: "Convocation d'un autre monde",
    611: "Engeance des sombres recoins",
    612: "Le glas du froid oriental",
    613: "L'espoir des anciens",
    618: "Éclair de génie",
    619: "Le rêve de tous les chasseurs",
}

LOCALIZED_TITLE_OVERRIDES: Final[dict[int, str]] = {
    **FREE_LOCALIZED_TITLE_OVERRIDES,
    **EVENT_LOCALIZED_TITLE_OVERRIDES,
}

_RAW = pkgutil.get_data(__package__, "quest_catalog.json")
if _RAW is None:
    raise RuntimeError("quest_catalog.json missing from Monster Hunter Wilds APWorld package")
_CATALOG = json.loads(_RAW.decode("utf-8"))

_CANONICAL_RAW = pkgutil.get_data(__package__, "canonical_quest_titles.json")
if _CANONICAL_RAW is None:
    raise RuntimeError("canonical_quest_titles.json missing from Monster Hunter Wilds APWorld package")
CANONICAL_QUEST_TITLES: Final[dict[int, str]] = {
    int(quest_id): str(title)
    for quest_id, title in json.loads(_CANONICAL_RAW.decode("utf-8")).items()
}

_catalog_ids = {int(raw["id"]) for raw in _CATALOG["quests"]}
_canonical_ids = set(CANONICAL_QUEST_TITLES)
if _canonical_ids != _catalog_ids:
    missing = sorted(_catalog_ids - _canonical_ids)
    extra = sorted(_canonical_ids - _catalog_ids)
    raise RuntimeError(
        f"Canonical quest title coverage mismatch: missing={missing}, extra={extra}"
    )

if len(set(CANONICAL_QUEST_TITLES.values())) != len(CANONICAL_QUEST_TITLES):
    raise RuntimeError("Canonical quest titles must be globally unique")


def _normalize(raw: dict) -> dict:
    quest = dict(raw)
    quest_id = int(quest["id"])
    category = MISSION_TYPE_CATEGORY.get(quest.get("mission_type"), "unknown")
    runtime_title = quest.get("title")

    quest["id"] = quest_id
    quest["category"] = category
    quest["runtime_title"] = runtime_title
    quest["localized_title"] = LOCALIZED_TITLE_OVERRIDES.get(quest_id, runtime_title)
    quest["localized_title_overridden"] = quest_id in LOCALIZED_TITLE_OVERRIDES
    quest["canonical_title"] = CANONICAL_QUEST_TITLES[quest_id]
    quest["title"] = quest["canonical_title"]
    quest["persistent_event"] = category in PERSISTENT_EVENT_CATEGORIES
    quest["persistent_challenge"] = category in PERSISTENT_CHALLENGE_CATEGORIES
    return quest


QUESTS: tuple[dict, ...] = tuple(_normalize(raw) for raw in _CATALOG["quests"])
QUESTS_BY_ID: Final[dict[int, dict]] = {quest["id"]: quest for quest in QUESTS}

MAIN_QUESTS: tuple[dict, ...] = tuple(q for q in QUESTS if q["category"] == "main")
FREE_QUESTS: tuple[dict, ...] = tuple(q for q in QUESTS if q["category"] == "free")
EVENT_QUESTS: tuple[dict, ...] = tuple(q for q in QUESTS if q["category"] == "event")
CHALLENGE_QUESTS: tuple[dict, ...] = tuple(
    q for q in QUESTS if q["category"] == "challenge"
)
ARENA_QUESTS: tuple[dict, ...] = tuple(q for q in QUESTS if q["category"] == "arena")

QUESTS_BY_CATEGORY: Final[dict[str, tuple[dict, ...]]] = {
    "main": MAIN_QUESTS,
    "free": FREE_QUESTS,
    "event": EVENT_QUESTS,
    "challenge": CHALLENGE_QUESTS,
    "arena": ARENA_QUESTS,
}

for _category, _expected in EXPECTED_CATEGORY_COUNTS.items():
    _actual = len(QUESTS_BY_CATEGORY[_category])
    if _actual != _expected:
        raise RuntimeError(
            f"Quest catalog category {_category!r}: expected {_expected}, got {_actual}"
        )

if len(EVENT_QUESTS) != EXPECTED_PERSISTENT_EVENT_QUEST_COUNT:
    raise RuntimeError(
        "Persistent event catalog: expected "
        f"{EXPECTED_PERSISTENT_EVENT_QUEST_COUNT}, got {len(EVENT_QUESTS)}"
    )

if len(CHALLENGE_QUESTS) != EXPECTED_PERSISTENT_CHALLENGE_QUEST_COUNT:
    raise RuntimeError(
        "Persistent challenge catalog: expected "
        f"{EXPECTED_PERSISTENT_CHALLENGE_QUEST_COUNT}, got {len(CHALLENGE_QUESTS)}"
    )

# Anchors across base game and later updates.
assert QUESTS_BY_ID[80]["title"] == "Every Rose..."
assert QUESTS_BY_ID[414]["title"] == "The Entrancing Water Dancer"
assert QUESTS_BY_ID[584]["title"] == "Specter of Their Sins"
assert QUESTS_BY_ID[616]["title"] == "A Royal Request"
assert QUESTS_BY_ID[686]["title"] == "Ghosts Pay No Heed to Tomorrow"
