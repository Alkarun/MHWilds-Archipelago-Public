from __future__ import annotations

from BaseClasses import Region

from . import locations

ORIGIN_REGION_NAME = "Monster Hunter Wilds"


def create_regions(world) -> None:
    root = Region(ORIGIN_REGION_NAME, world.player, world.multiworld)

    for quest in locations.enabled_quests(world.options):
        name = locations.quest_location_name(quest)
        address = locations.quest_location_id(quest["id"])
        root.locations.append(
            locations.MHWildsLocation(world.player, name, address, root)
        )

    world.multiworld.regions.append(root)
