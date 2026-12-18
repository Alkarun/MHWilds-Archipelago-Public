from __future__ import annotations

from BaseClasses import Location

from .data.quests import (
    ARENA_QUESTS,
    EVENT_QUESTS,
    FREE_QUESTS,
    MAIN_QUESTS,
    QUESTS,
)

LOCATION_ID_BASE = 9_500_000
LOW_RANK_MAX_QUEST_LEVEL = 3


class MHWildsLocation(Location):
    game = "Monster Hunter Wilds"


def quest_location_name(quest: dict) -> str:
    """Return the canonical Archipelago quest location name.

    ``quest['title']`` is the Step 12 canonical English title keyed by stable
    Wilds Mission ID. The Mission ID is also kept in the visible name, while the
    numeric Archipelago address remains ``9_500_000 + Mission ID``.
    """

    return f"Clear Quest {quest['id']}: {quest['title']}"


def quest_location_id(quest_id: int) -> int:
    # Step 8 deliberately breaks the three prototype IDs before public release
    # so every quest has a deterministic/stable address from its Wilds ID.
    return LOCATION_ID_BASE + int(quest_id)


# Challenge quests (mission type 7) remain in the runtime quest catalog for
# classification/fixed-loadout handling, but they are deliberately never AP
# locations. This excludes both persistent and schedule-driven Challenges from
# checks while leaving the vanilla activities playable.
CHECKABLE_QUESTS: tuple[dict, ...] = tuple(
    quest for quest in QUESTS if quest.get("category") != "challenge"
)

# Archipelago's DataPackage advertises only quests that can ever be checks.
# Per-seed options decide which subset is instantiated in create_regions().
LOCATION_NAME_TO_ID: dict[str, int] = {
    quest_location_name(quest): quest_location_id(quest["id"])
    for quest in CHECKABLE_QUESTS
}

QUEST_ID_TO_LOCATION_NAME: dict[int, str] = {
    int(quest["id"]): quest_location_name(quest)
    for quest in CHECKABLE_QUESTS
}


def _within_goal_rank(quest: dict, options) -> bool:
    """Return whether a quest belongs to the selected Low/High Rank run.

    The verified runtime catalog uses quest level 1-3 for the Low Rank portion
    of the game. Guardian Zoh Shia (ID 51), the Low Rank goal, is level 3. High
    Rank continues from level 4 onward.
    """

    if int(options.goal.value) != 0:  # High Rank goal includes the full catalog.
        return True

    level = quest.get("level")
    return isinstance(level, int) and level <= LOW_RANK_MAX_QUEST_LEVEL


def enabled_quests(options) -> tuple[dict, ...]:
    """Return the quest locations enabled for one generated slot.

    Main/story checks are mandatory inside the selected Low/High Rank run.
    Free, normal Event and Arena checks are independently optional.
    Challenge quests are never Archipelago locations, regardless of whether
    Wilds exposes them permanently or through the live event schedule.
    """

    selected: list[dict] = [
        quest for quest in MAIN_QUESTS
        if _within_goal_rank(quest, options)
    ]

    if bool(options.free_quest_checks.value):
        selected.extend(
            quest for quest in FREE_QUESTS
            if _within_goal_rank(quest, options)
        )

    if bool(options.event_quest_checks.value):
        selected.extend(
            quest for quest in EVENT_QUESTS
            if _within_goal_rank(quest, options)
        )

    if bool(options.arena_quest_checks.value):
        selected.extend(
            quest for quest in ARENA_QUESTS
            if _within_goal_rank(quest, options)
        )

    selected.sort(key=lambda quest: int(quest["id"]))
    return tuple(selected)


# Sanity checks: IDs and names must both be globally unique.
assert all(quest.get("category") != "challenge" for quest in CHECKABLE_QUESTS)
assert len(LOCATION_NAME_TO_ID) == len(CHECKABLE_QUESTS)
assert len(set(LOCATION_NAME_TO_ID.values())) == len(CHECKABLE_QUESTS)
