from __future__ import annotations

from BaseClasses import Item, ItemClassification

from . import progression_rules
from .data.quests import QUESTS

ITEM_ID_BASE = 9_500_000


class MHWildsItem(Item):
    game = "Monster Hunter Wilds"


VICTORY = "Victory"
PROGRESSIVE_WEAPON_RARITY = "Progressive Weapon Rarity"
PROGRESSIVE_ARMOR_RARITY = "Progressive Armor Rarity"

ZENNY_PACK = "Zenny Pack"
POTIONS_PACK = "Potions Pack"
TRAP_PACK = "Trap Pack"
SPHERE_PLUS_PACK = "Sphere+ Pack"
BUFF_PACK = "Buff Pack"
HEAVY_SPHERE_PACK = "Heavy Sphere Pack"
MEAL_VOUCHER_PACK = "Meal Voucher Pack"
HUNTER_POINTS_PACK = "Hunter Points Pack"
FREE_QUEST_PERMIT = "Free Quest Permit"
EVENT_QUEST_PERMIT = "Event Quest Permit"
PROGRESSIVE_FREE_QUEST_PERMIT = "Progressive Free Quest Permit"
PROGRESSIVE_EVENT_QUEST_PERMIT = "Progressive Event Quest Permit"

ROCKSTEADY_MANTLE = "Rocksteady Mantle"
MENDING_MANTLE = "Mending Mantle"
EVASION_MANTLE = "Evasion Mantle"
CORRUPTED_MANTLE = "Corrupted Mantle"

MANTLE_ITEM_ORDER = (
    ROCKSTEADY_MANTLE,
    MENDING_MANTLE,
    EVASION_MANTLE,
    CORRUPTED_MANTLE,
)

PERMIT_MAX_QUEST_RANK = 10
PERMIT_QUEST_CATEGORIES = frozenset({"free", "event"})


def permit_family_for_category(category: str) -> str | None:
    if category == "free":
        return "Free Quest"
    if category == "event":
        return "Event Quest"
    return None


def progressive_rank_permit_requirement(quest: dict) -> tuple[str, int] | None:
    family = permit_family_for_category(str(quest.get("category")))
    level = quest.get("level")
    if family is None or not isinstance(level, int) or not 1 <= level <= PERMIT_MAX_QUEST_RANK:
        return None
    name = (
        PROGRESSIVE_FREE_QUEST_PERMIT
        if family == "Free Quest"
        else PROGRESSIVE_EVENT_QUEST_PERMIT
    )
    return name, level


def quest_permit_name(quest: dict) -> str | None:
    family = permit_family_for_category(str(quest.get("category")))
    if family is None:
        return None
    return f"{family} Q{int(quest['id'])} Permit"

STARTING_WEAPON_RARITY = progression_rules.STARTING_RARITY
STARTING_ARMOR_RARITY = progression_rules.STARTING_RARITY
HIGH_RANK_MAX_RARITY = progression_rules.HIGH_RANK_MAX_RARITY

# +1/+2 and +3 are historical prototype IDs. Keep them unused so old logs
# remain understandable; new Step 11 fillers start at +6.
ITEM_NAME_TO_ID: dict[str, int] = {
    VICTORY: ITEM_ID_BASE,
    PROGRESSIVE_WEAPON_RARITY: ITEM_ID_BASE + 4,
    PROGRESSIVE_ARMOR_RARITY: ITEM_ID_BASE + 5,
    ZENNY_PACK: ITEM_ID_BASE + 6,
    POTIONS_PACK: ITEM_ID_BASE + 7,
    TRAP_PACK: ITEM_ID_BASE + 8,
    SPHERE_PLUS_PACK: ITEM_ID_BASE + 9,
    BUFF_PACK: ITEM_ID_BASE + 10,
    HEAVY_SPHERE_PACK: ITEM_ID_BASE + 11,
    MEAL_VOUCHER_PACK: ITEM_ID_BASE + 12,
    HUNTER_POINTS_PACK: ITEM_ID_BASE + 13,
    FREE_QUEST_PERMIT: ITEM_ID_BASE + 14,
    EVENT_QUEST_PERMIT: ITEM_ID_BASE + 15,
    PROGRESSIVE_FREE_QUEST_PERMIT: ITEM_ID_BASE + 16,
    PROGRESSIVE_EVENT_QUEST_PERMIT: ITEM_ID_BASE + 17,
    ROCKSTEADY_MANTLE: ITEM_ID_BASE + 18,
    MENDING_MANTLE: ITEM_ID_BASE + 19,
    EVASION_MANTLE: ITEM_ID_BASE + 20,
    CORRUPTED_MANTLE: ITEM_ID_BASE + 21,
}

# Per-quest permit IDs are derived from the stable Wilds Mission ID.
for _quest in QUESTS:
    _permit_name = quest_permit_name(_quest)
    if _permit_name is not None:
        ITEM_NAME_TO_ID[_permit_name] = ITEM_ID_BASE + 1_000 + int(_quest["id"])

ITEM_CLASSIFICATIONS: dict[str, ItemClassification] = {
    VICTORY: ItemClassification.progression_skip_balancing,
    PROGRESSIVE_WEAPON_RARITY: ItemClassification.progression,
    PROGRESSIVE_ARMOR_RARITY: ItemClassification.progression,
    ZENNY_PACK: ItemClassification.filler,
    POTIONS_PACK: ItemClassification.filler,
    TRAP_PACK: ItemClassification.filler,
    SPHERE_PLUS_PACK: ItemClassification.filler,
    BUFF_PACK: ItemClassification.useful,
    HEAVY_SPHERE_PACK: ItemClassification.useful,
    MEAL_VOUCHER_PACK: ItemClassification.useful,
    HUNTER_POINTS_PACK: ItemClassification.filler,
    FREE_QUEST_PERMIT: ItemClassification.progression,
    EVENT_QUEST_PERMIT: ItemClassification.progression,
    PROGRESSIVE_FREE_QUEST_PERMIT: ItemClassification.progression,
    PROGRESSIVE_EVENT_QUEST_PERMIT: ItemClassification.progression,
    ROCKSTEADY_MANTLE: ItemClassification.useful,
    MENDING_MANTLE: ItemClassification.useful,
    EVASION_MANTLE: ItemClassification.useful,
    CORRUPTED_MANTLE: ItemClassification.useful,
}

for _name in ITEM_NAME_TO_ID:
    if _name.endswith(" Permit") and _name not in ITEM_CLASSIFICATIONS:
        ITEM_CLASSIFICATIONS[_name] = ItemClassification.progression

# Composition weights, not placement rules. Buff Pack and Heavy Sphere Pack
# are both valid immediately at any rank; Wilds itself decides when the player
# chooses to consume the resulting items.
LOW_FILLER_WEIGHTS: tuple[tuple[str, int], ...] = (
    (ZENNY_PACK, 30),
    (POTIONS_PACK, 30),
    (TRAP_PACK, 20),
    (SPHERE_PLUS_PACK, 10),
    (MEAL_VOUCHER_PACK, 5),
    (HUNTER_POINTS_PACK, 5),
    (BUFF_PACK, 5),
    (HEAVY_SPHERE_PACK, 5),
)

HIGH_FILLER_WEIGHTS: tuple[tuple[str, int], ...] = (
    (ZENNY_PACK, 25),
    (POTIONS_PACK, 25),
    (TRAP_PACK, 15),
    (SPHERE_PLUS_PACK, 10),
    (HUNTER_POINTS_PACK, 10),
    (MEAL_VOUCHER_PACK, 5),
    (BUFF_PACK, 5),
    (HEAVY_SPHERE_PACK, 5),
)


def mantle_items_for_goal(*, high_rank: bool) -> tuple[str, ...]:
    """Return optional combat Mantles appropriate to the configured goal.

    Rocksteady and Mending are Low Rank story rewards. Evasion and Corrupted
    arrive after the Low Rank campaign, so they are only useful in High Rank
    seeds. These are useful AP items, never required by access logic.
    """

    return MANTLE_ITEM_ORDER if high_rank else MANTLE_ITEM_ORDER[:2]


def progression_items_for_cap(maximum_rarity: int) -> tuple[str, ...]:
    """Return equipment progression items for one slot.

    R1 is free. Each copy raises the corresponding runtime cap by one tier.
    Low Rank always exposes progression through R4, while High Rank reaches R8.
    R3/R4 remain optional power for a Low Rank goal rather than logic gates.
    """

    copies = progression_rules.progressive_copies_for_cap(maximum_rarity)
    return (
        (PROGRESSIVE_WEAPON_RARITY,) * copies
        + (PROGRESSIVE_ARMOR_RARITY,) * copies
    )


def filler_pool(count: int, *, high_rank: bool) -> tuple[str, ...]:
    """Build an exact-size deterministic filler composition from weights.

    Placement remains Archipelago-randomized. Largest-remainder allocation
    keeps small Low Rank pools close to the configured percentages without
    requiring RNG at pool-construction time.
    """

    if count <= 0:
        return ()

    weights = HIGH_FILLER_WEIGHTS if high_rank else LOW_FILLER_WEIGHTS
    total_weight = sum(weight for _, weight in weights)
    exact = [(name, count * weight / total_weight) for name, weight in weights]
    allocations = {name: int(value) for name, value in exact}
    assigned = sum(allocations.values())

    remainder_order = sorted(
        enumerate(exact),
        key=lambda row: (-(row[1][1] - int(row[1][1])), row[0]),
    )
    for index, _ in remainder_order[: count - assigned]:
        name = exact[index][0]
        allocations[name] += 1

    pool: list[str] = []
    for name, _ in weights:
        pool.extend([name] * allocations[name])

    assert len(pool) == count
    return tuple(pool)


def create_item(world, name: str) -> MHWildsItem:
    try:
        code = ITEM_NAME_TO_ID[name]
        classification = ITEM_CLASSIFICATIONS[name]
    except KeyError as exc:
        raise KeyError(f"Unknown Monster Hunter Wilds item: {name}") from exc

    return MHWildsItem(name, classification, code, world.player)
