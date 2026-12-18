from __future__ import annotations

from typing import Final

# One source of truth for quest difficulty -> required equipment rarity.
# Wilds displays R1..R8 while the REFramework client converts the game's
# internal RARE0..RARE7 representation before applying its runtime hard gates.
QUEST_LEVEL_TO_REQUIRED_RARITY: Final[dict[int, int]] = {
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

LOW_RANK_MAX_RARITY: Final[int] = 4
HIGH_RANK_MAX_RARITY: Final[int] = 8
STARTING_RARITY: Final[int] = 1


def required_rarity_for_level(level: int) -> int:
    """Return the logical rarity requirement for a quest level."""

    if level <= 2:
        return 1
    if level >= 9:
        return 8
    return level - 1


def equipment_cap_for_goal(goal_value: int) -> int:
    """Return the maximum equipment rarity generated for one slot.

    Low Rank always exposes progression through R4. R3/R4 are optional power,
    not extra requirements for the Low Rank goal. High Rank reaches R8.
    """

    if int(goal_value) == 0:
        return LOW_RANK_MAX_RARITY
    return HIGH_RANK_MAX_RARITY


def required_rarity_for_quest(quest: dict, equipment_cap: int) -> int:
    """Return the AP logic requirement for a quest.

    Challenge and Arena quests stay logic-R1 because Wilds imposes preset gear.
    The requirement is also clamped to the slot equipment cap. Low Rank level-3
    quests therefore require R2 even though the seed may provide R3/R4 as
    optional additional power rather than mandatory progression.
    """

    if quest.get("category") in {"challenge", "arena"}:
        return 1
    level = quest.get("level")
    if not isinstance(level, int):
        return 1
    return min(required_rarity_for_level(level), int(equipment_cap))


def required_rarity_for_randomized_quest(
    logical_quest: dict,
    runtime_quest: dict,
    equipment_cap: int,
) -> int:
    """Return the conservative logic requirement for a randomized location.

    The Archipelago location remains the logical/original Mission ID, but the
    player may have to clear a donor/runtime quest.  Use the harder of the two
    rarity assumptions so enabling the optional randomizer cannot make a
    progression location logically easier than either quest involved.
    """

    return max(
        required_rarity_for_quest(logical_quest, equipment_cap),
        required_rarity_for_quest(runtime_quest, equipment_cap),
    )


def progressive_copies_for_cap(maximum_rarity: int) -> int:
    """Copies of one progressive rarity item needed from R1 to the cap."""

    maximum = int(maximum_rarity)
    if maximum < STARTING_RARITY or maximum > HIGH_RANK_MAX_RARITY:
        raise ValueError(f"Unsupported equipment rarity cap: R{maximum}")
    return maximum - STARTING_RARITY
