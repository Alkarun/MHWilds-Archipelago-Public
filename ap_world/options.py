from __future__ import annotations

from dataclasses import dataclass

from Options import Choice, PerGameCommonOptions, Toggle


class Goal(Choice):
    """Choose where a Monster Hunter Wilds seed ends."""

    display_name = "Goal"
    option_low_rank = 0
    option_high_rank = 1
    default = 1


class FreeQuestChecks(Toggle):
    """Add optional/free quests to the Archipelago location pool."""

    display_name = "Free Quest Checks"
    default = 1


class EventQuestChecks(Toggle):
    """Add normal persistent Event Quests to the Archipelago location pool."""

    display_name = "Event Quest Checks"
    default = 0


class ArenaQuestChecks(Toggle):
    """Add arena/tournament quests to the Archipelago location pool."""

    display_name = "Arena Quest Checks"
    default = 0


class QuestRandomizer(Toggle):
    """Randomize eligible quest runtime targets deterministically.

    One switch enables the complete randomizer contract:
    - Free quests randomize among Free quests;
    - normal Event quests randomize among normal Event quests;
    - donors may come from another Wilds stage/map;
    - Main/story, Challenge and Arena quests are never randomized.

    The Archipelago location/check always stays bound to the selected logical
    Mission ID.
    """

    display_name = "Quest Randomizer"
    default = 0


class DeathLink(Toggle):
    """Share hunter carts and quest failures with DeathLink-enabled players."""

    display_name = "Death Link"
    default = 0


class MantleItems(Toggle):
    """Add combat Mantles as Archipelago items.

    Each received AP Mantle removes that Mantle's live equipment-list story
    gate while connected. Wilds story-save flags are not modified. Ghillie
    remains vanilla and the AP use gate prevents using unreceived Mantles.
    """

    display_name = "Mantle Items"
    default = 0


class BazaarItems(Choice):
    """Enable the expanded Bazaar without monster hunt materials or certificates.

    Includes safe consumables, ingredients, gathering materials, armor spheres
    and ordinary exchange/event items. Install the optional static Bazaar ZIP
    before launching Wilds. Legacy enabled values resolve to ON.
    """

    display_name = "Bazaar Items"
    option_off = 0
    option_on = 1
    alias_consumables = 1
    alias_consumables_ingredients = 1
    alias_materials = 1
    alias_everything = 1
    default = 0

    @classmethod
    def from_any(cls, data):
        # YAML can contain old numeric modes as well as their names.
        if str(data).lower() in {"2", "3", "4", "true", "on", "1"}:
            return cls(1)
        if str(data).lower() in {"false", "off", "0"}:
            return cls(0)
        return super().from_any(data)


class ZennyOnlyCrafting(Toggle):
    """Keep Smithy zenny costs but remove material quantity requirements.

    Vanilla recipe/story unlock gates remain intact; Archipelago rarity guards
    still block equipment above the received rarity cap.
    """

    display_name = "Zenny-only Crafting"
    default = 0


class StreamlinedTransitions(Toggle):
    """Deprecated compatibility option; accepted but ignored by client v0.0.106+.

    Kept in APWorld 0.0.24 so older YAMLs/seeds still parse without breaking
    their checks, item placements or the slot-data protocol. Default OFF.
    The entire transition-skip project is archived for potential future work.
    """

    display_name = "Streamlined Transitions"
    default = 0


class QuestUnlockItems(Choice):
    """Choose how optional quest access is unlocked by Archipelago items.

    category: one Free permit and one Event permit.
    rank: progressive Free/Event permits; N copies unlock quest Rank N.
    per_quest: every Free/Event quest has its own permit.
    """

    display_name = "Quest Unlock Items"
    option_off = 0
    option_category = 1
    option_rank = 2
    option_per_quest = 3
    default = 0


@dataclass
class MHWildsOptions(PerGameCommonOptions):
    # Main/story quest checks are intentionally mandatory. Every generated
    # Wilds world always contains them inside the selected goal rank.
    goal: Goal
    free_quest_checks: FreeQuestChecks
    event_quest_checks: EventQuestChecks
    arena_quest_checks: ArenaQuestChecks
    quest_randomizer: QuestRandomizer
    death_link: DeathLink
    mantle_items: MantleItems
    bazaar_items: BazaarItems
    zenny_only_crafting: ZennyOnlyCrafting
    streamlined_transitions: StreamlinedTransitions
    quest_unlock_items: QuestUnlockItems
