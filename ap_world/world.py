"""Monster Hunter Wilds Archipelago world entrypoint."""
from __future__ import annotations

import json
import pkgutil
from collections.abc import Mapping
from typing import Any

from worlds.AutoWorld import World

from . import items, locations, progression_rules, quest_randomizer, regions, rules
from . import options as mhwilds_options
from .data.quests import QUESTS, QUESTS_BY_ID
from .web_world import MHWildsWebWorld

_MANIFEST_BYTES = pkgutil.get_data(__package__, "archipelago.json")
if _MANIFEST_BYTES is None:
    raise RuntimeError("archipelago.json missing from Monster Hunter Wilds APWorld package")
WORLD_VERSION = json.loads(_MANIFEST_BYTES.decode("utf-8"))["world_version"]

LOW_RANK_GOAL_QUEST_ID = 51   # Guardian Zoh Shia
HIGH_RANK_GOAL_QUEST_ID = 686  # Gogmazios / current High Rank story endpoint

assert QUESTS_BY_ID[LOW_RANK_GOAL_QUEST_ID]["category"] == "main"
assert QUESTS_BY_ID[LOW_RANK_GOAL_QUEST_ID]["level"] == 3
assert QUESTS_BY_ID[HIGH_RANK_GOAL_QUEST_ID]["category"] == "main"


class MHWildsWorld(World):
    game = "Monster Hunter Wilds"
    web = MHWildsWebWorld()

    options_dataclass = mhwilds_options.MHWildsOptions
    options: mhwilds_options.MHWildsOptions

    item_name_to_id = items.ITEM_NAME_TO_ID
    location_name_to_id = locations.LOCATION_NAME_TO_ID
    origin_region_name = regions.ORIGIN_REGION_NAME

    def _enabled_quests(self) -> tuple[dict, ...]:
        return locations.enabled_quests(self.options)

    def _goal_quest_id(self) -> int:
        return LOW_RANK_GOAL_QUEST_ID if int(self.options.goal.value) == 0 else HIGH_RANK_GOAL_QUEST_ID

    def _is_high_rank_goal(self) -> bool:
        return int(self.options.goal.value) != 0

    def _equipment_cap(self) -> int:
        return progression_rules.equipment_cap_for_goal(self.options.goal.value)

    def _build_quest_randomizer_mapping(self) -> dict[int, int]:
        randomizer_enabled = bool(self.options.quest_randomizer.value)
        include_events = randomizer_enabled
        same_stage_required = False
        mapping = quest_randomizer.build_mapping(
            self._enabled_quests(),
            QUESTS,
            self.random,
            enabled=randomizer_enabled,
            difficulty_delta=quest_randomizer.DIFFICULTY_DELTA,
            include_events=include_events,
            same_stage_required=same_stage_required,
        )
        errors = quest_randomizer.validate_mapping(
            mapping,
            QUESTS_BY_ID,
            difficulty_delta=quest_randomizer.DIFFICULTY_DELTA,
            include_events=include_events,
            same_stage_required=same_stage_required,
        )
        if errors:
            raise RuntimeError(
                "Invalid Monster Hunter Wilds quest randomizer mapping: "
                + "; ".join(errors)
            )
        return mapping

    def _quest_randomizer_mapping(self) -> dict[int, int]:
        mapping = getattr(self, "_quest_randomizer_map_cache", None)
        if mapping is None:
            mapping = self._build_quest_randomizer_mapping()
            self._quest_randomizer_map_cache = mapping
        return mapping

    def _runtime_quest_for(self, logical_quest: dict) -> dict:
        donor_id = self._quest_randomizer_mapping().get(int(logical_quest["id"]))
        if donor_id is None:
            return logical_quest
        return QUESTS_BY_ID.get(int(donor_id), logical_quest)

    def generate_early(self) -> None:
        # Generate once from Archipelago's per-slot RNG. The Lua client consumes
        # this seed-owned mapping and must never reroll quests locally.
        self._quest_randomizer_map_cache = self._build_quest_randomizer_mapping()

    def create_regions(self) -> None:
        regions.create_regions(self)

    def set_rules(self) -> None:
        rules.set_rules(self)

    def _quest_unlock_mode(self) -> int:
        return int(self.options.quest_unlock_items.value)

    def _quest_permit_requirement(self, quest: dict) -> tuple[str, int] | None:
        mode = self._quest_unlock_mode()
        category = quest.get("category")
        if mode == 0:
            return None
        if mode == 1:
            if category == "free":
                return items.FREE_QUEST_PERMIT, 1
            if category == "event":
                return items.EVENT_QUEST_PERMIT, 1
            return None
        if mode == 2:
            return items.progressive_rank_permit_requirement(quest)
        if mode == 3:
            permit = items.quest_permit_name(quest)
            return (permit, 1) if permit is not None else None
        raise ValueError(f"Unknown quest unlock mode: {mode}")

    def _quest_permit_for(self, quest: dict) -> str | None:
        requirement = self._quest_permit_requirement(quest)
        return requirement[0] if requirement is not None else None

    def _quest_permit_items(self, enabled: tuple[dict, ...]) -> tuple[str, ...]:
        # For progressive-rank permits, N copies unlock ranks 1..N in order.
        # For category/per-quest modes, each requirement only needs one copy.
        copies: dict[str, int] = {}
        for quest in enabled:
            requirement = self._quest_permit_requirement(quest)
            if requirement is None:
                continue
            name, count = requirement
            copies[name] = max(copies.get(name, 0), count)

        pool: list[str] = []
        for name in sorted(copies):
            pool.extend([name] * copies[name])
        return tuple(pool)

    def create_items(self) -> None:
        enabled = self._enabled_quests()
        goal_quest_id = self._goal_quest_id()
        goal_name = locations.QUEST_ID_TO_LOCATION_NAME[goal_quest_id]

        self.multiworld.get_location(goal_name, self.player).place_locked_item(
            self.create_item(items.VICTORY)
        )

        progression = items.progression_items_for_cap(self._equipment_cap())
        permits = self._quest_permit_items(enabled)
        mantles = (
            items.mantle_items_for_goal(high_rank=self._is_high_rank_goal())
            if bool(self.options.mantle_items.value)
            else ()
        )
        fixed_pool = progression + permits + mantles
        available_pool_slots = len(enabled) - 1
        if len(fixed_pool) > available_pool_slots:
            raise RuntimeError(
                "Not enough enabled locations for Monster Hunter Wilds fixed item pool: "
                f"need {len(fixed_pool)}, have {available_pool_slots}"
            )

        for name in fixed_pool:
            self.multiworld.itempool.append(self.create_item(name))

        filler_count = available_pool_slots - len(fixed_pool)
        for name in items.filler_pool(filler_count, high_rank=self._is_high_rank_goal()):
            self.multiworld.itempool.append(self.create_item(name))

    def create_item(self, name: str) -> items.MHWildsItem:
        return items.create_item(self, name)

    def get_filler_item_name(self) -> str:
        return items.ZENNY_PACK

    def fill_slot_data(self) -> Mapping[str, Any]:
        enabled = self._enabled_quests()
        goal_quest_id = self._goal_quest_id()
        max_equipment_rarity = self._equipment_cap()
        randomizer_mapping = self._quest_randomizer_mapping()
        randomizer_enabled = bool(self.options.quest_randomizer.value)
        randomizer_same_stage = False
        randomizer_categories = quest_randomizer.randomizable_categories(
            include_events=randomizer_enabled
        )
        quest_locations = {
            str(quest["id"]): locations.quest_location_name(quest)
            for quest in enabled
        }
        quest_categories = {
            str(quest["id"]): quest["category"]
            for quest in enabled
        }
        quest_permits = {
            str(quest["id"]): {"name": requirement[0], "count": requirement[1]}
            for quest in enabled
            if (requirement := self._quest_permit_requirement(quest)) is not None
        }
        randomizer_entries = {}
        for logical_id, runtime_id in sorted(randomizer_mapping.items()):
            logical_quest = QUESTS_BY_ID[logical_id]
            runtime_quest = QUESTS_BY_ID[runtime_id]
            randomizer_entries[str(logical_id)] = {
                "runtime_quest_id": runtime_id,
                "logical_level": logical_quest.get("level"),
                "runtime_level": runtime_quest.get("level"),
                "logical_stage": logical_quest.get("stage"),
                "runtime_stage": runtime_quest.get("stage"),
                "logical_category": logical_quest.get("category"),
                "runtime_category": runtime_quest.get("category"),
                "required_rarity": progression_rules.required_rarity_for_randomized_quest(
                    logical_quest,
                    runtime_quest,
                    max_equipment_rarity,
                ),
            }

        return {
            "world_version": WORLD_VERSION,
            "protocol_version": 14,
            "goal": "low_rank" if int(self.options.goal.value) == 0 else "high_rank",
            "features": {
                "main_quest_checks": True,
                "free_quest_checks": bool(self.options.free_quest_checks.value),
                "event_quest_checks": bool(self.options.event_quest_checks.value),
                "arena_quest_checks": bool(self.options.arena_quest_checks.value),
                "physical_filler_rewards": True,
                "quest_randomizer": randomizer_enabled,
                "quest_unlock_items": self._quest_unlock_mode() != 0,
                "quest_unlock_mode": self._quest_unlock_mode(),
                "death_link": bool(self.options.death_link.value),
                "mantle_items": bool(self.options.mantle_items.value),
                "bazaar_items": int(self.options.bazaar_items.value) != 0,
                "zenny_only_crafting": bool(self.options.zenny_only_crafting.value),
                "streamlined_transitions": bool(self.options.streamlined_transitions.value),
            },
            "death_link": bool(self.options.death_link.value),
            "mantle_items": bool(self.options.mantle_items.value),
            "bazaar_items": int(self.options.bazaar_items.value),
            "zenny_only_crafting": bool(self.options.zenny_only_crafting.value),
            "streamlined_transitions": bool(self.options.streamlined_transitions.value),
            "progression": {
                "starting_weapon_rarity": items.STARTING_WEAPON_RARITY,
                "starting_armor_rarity": items.STARTING_ARMOR_RARITY,
                "max_weapon_rarity": max_equipment_rarity,
                "max_armor_rarity": max_equipment_rarity,
                "weapon_rarity_items": progression_rules.progressive_copies_for_cap(max_equipment_rarity),
                "armor_rarity_items": progression_rules.progressive_copies_for_cap(max_equipment_rarity),
                "talismans_follow_armor_rarity": True,
            },
            # Only checks instantiated in this seed are sent to the Lua client.
            "quest_locations": quest_locations,
            "quest_categories": quest_categories,
            "quest_permits": quest_permits,
            "goal_quest_id": goal_quest_id,
            "quest_randomizer": {
                "enabled": randomizer_enabled,
                # Runtime substitution remains seed-owned. One randomizer switch
                # enables Free + normal Event donors across stages. Challenge
                # quests are runtime-only/non-checks; Arena keeps its vanilla rules.
                "runtime_apply": randomizer_enabled,
                "same_stage_required": randomizer_same_stage,
                "same_phase_required": False,
                "difficulty_unbounded": True,
                "difficulty_delta": None,
                "eligible_categories": sorted(randomizer_categories),
                "eligible_mission_types": [
                    mission_type
                    for mission_type, category in sorted(
                        {2: "free", 6: "event"}.items()
                    )
                    if category in randomizer_categories
                ],
                "mapping": {
                    str(logical_id): runtime_id
                    for logical_id, runtime_id in sorted(randomizer_mapping.items())
                },
                "entries": randomizer_entries,
            },
        }