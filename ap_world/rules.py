from __future__ import annotations

from worlds.generic.Rules import set_rule

from . import items, locations, progression_rules


def make_equipment_rule(player: int, required_rarity: int, permit: str | None = None, permit_count: int = 1):
    """Require equipment progression and, optionally, a category permit."""

    weapon_needed = max(0, int(required_rarity) - items.STARTING_WEAPON_RARITY)
    armor_needed = max(0, int(required_rarity) - items.STARTING_ARMOR_RARITY)

    def rule(state) -> bool:
        weapon_ok = weapon_needed == 0 or state.has(
            items.PROGRESSIVE_WEAPON_RARITY, player, weapon_needed
        )
        armor_ok = armor_needed == 0 or state.has(
            items.PROGRESSIVE_ARMOR_RARITY, player, armor_needed
        )
        permit_ok = permit is None or state.has(permit, player, permit_count)
        return weapon_ok and armor_ok and permit_ok

    return rule


def set_rules(world) -> None:
    player = world.player
    equipment_cap = progression_rules.equipment_cap_for_goal(
        world.options.goal.value
    )

    for quest in world._enabled_quests():
        location = world.multiworld.get_location(
            locations.quest_location_name(quest), player
        )
        runtime_quest = world._runtime_quest_for(quest)
        if quest.get("category") == "main":
            # Main/story checks are the guaranteed progression route and Wilds
            # may launch them automatically. Do not require AP equipment rarity.
            required_rarity = items.STARTING_WEAPON_RARITY
        else:
            required_rarity = progression_rules.required_rarity_for_randomized_quest(
                quest,
                runtime_quest,
                equipment_cap,
            )
        permit_requirement = world._quest_permit_requirement(quest)
        permit = permit_requirement[0] if permit_requirement is not None else None
        permit_count = permit_requirement[1] if permit_requirement is not None else 1
        set_rule(location, make_equipment_rule(
            player, required_rarity, permit, permit_count
        ))

    world.multiworld.completion_condition[player] = lambda state: state.has(
        items.VICTORY, player
    )
