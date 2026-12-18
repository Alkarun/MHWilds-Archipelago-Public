from __future__ import annotations

from collections.abc import Iterable, Sequence
from typing import Final, Protocol, TypeVar


FREE_RANDOMIZABLE_CATEGORIES: Final[frozenset[str]] = frozenset({"free"})
EVENT_RANDOMIZABLE_CATEGORIES: Final[frozenset[str]] = frozenset({"event"})
RANDOMIZABLE_CATEGORIES: Final[frozenset[str]] = FREE_RANDOMIZABLE_CATEGORIES
DIFFICULTY_DELTA: Final[int | None] = None
LOW_RANK_MAX_QUEST_LEVEL: Final[int] = 3

T = TypeVar("T")


class ChoiceRng(Protocol):
    def choice(self, sequence: Sequence[T]) -> T: ...


def quest_phase(quest: dict) -> str | None:
    """Return the coarse vanilla progression phase used by Step 14 v1.

    The verified Wilds catalog uses quest levels 1-3 for Low Rank and levels
    4+ for High Rank. Unknown/missing levels are intentionally ineligible for
    randomization rather than guessed.
    """

    level = quest.get("level")
    if not isinstance(level, int):
        return None
    return "low" if level <= LOW_RANK_MAX_QUEST_LEVEL else "high"


def randomizable_categories(*, include_events: bool = False) -> frozenset[str]:
    if include_events:
        return FREE_RANDOMIZABLE_CATEGORIES | EVENT_RANDOMIZABLE_CATEGORIES
    return FREE_RANDOMIZABLE_CATEGORIES


def randomizer_family(quest: dict) -> str | None:
    category = quest.get("category")
    if category == "free":
        return "free"
    if category in EVENT_RANDOMIZABLE_CATEGORIES:
        return "event"
    return None


def is_randomizable_quest(
    quest: dict,
    *,
    include_events: bool = False,
) -> bool:
    """Return whether one logical quest may be randomized for this seed."""

    quest_id = quest.get("id")
    stage = quest.get("stage")
    return (
        isinstance(quest_id, int)
        and isinstance(stage, int)
        and quest.get("category") in randomizable_categories(include_events=include_events)
        and quest_phase(quest) is not None
    )


def candidate_donors(
    original: dict,
    donor_catalog: Iterable[dict],
    *,
    difficulty_delta: int | None = DIFFICULTY_DELTA,
    include_events: bool = False,
    same_stage_required: bool = True,
) -> tuple[dict, ...]:
    """Return deterministic-safe donor quests for one logical quest.

    The pool is unbounded by quest level/rank. Free quests randomize among Free
    quests; when include_events is enabled, normal Event quests randomize among
    normal Event quests. Challenge/Arena quests are excluded.
    same_stage_required keeps the conservative same-map contract; disabling it
    enables experimental cross-map
    donors while preserving logical check identity.

    Returning the original quest as a final fallback is intentional. It keeps
    generation total and lets the runtime safely behave as vanilla if a small
    catalog slice has no alternate donor satisfying every v1 invariant.
    """

    if not is_randomizable_quest(original, include_events=include_events):
        return ()

    original_id = int(original["id"])
    original_stage = int(original["stage"])
    family = randomizer_family(original)

    candidates = [
        donor
        for donor in donor_catalog
        if is_randomizable_quest(donor, include_events=include_events)
        and randomizer_family(donor) == family
        and int(donor["id"]) != original_id
        and (
            not same_stage_required
            or int(donor["stage"]) == original_stage
        )
    ]
    candidates.sort(key=lambda quest: int(quest["id"]))

    if candidates:
        return tuple(candidates)
    return (original,)


def build_mapping(
    logical_quests: Iterable[dict],
    donor_catalog: Iterable[dict],
    rng: ChoiceRng,
    *,
    enabled: bool,
    difficulty_delta: int | None = DIFFICULTY_DELTA,
    include_events: bool = False,
    same_stage_required: bool = True,
) -> dict[int, int]:
    """Build the seed-owned logical Mission ID -> runtime donor Mission ID map.

    The mapping is generated once from Archipelago's slot RNG and serialized in
    slot_data. Lua must consume this mapping; it must never reroll locally.
    """

    if not enabled:
        return {}

    catalog = tuple(donor_catalog)
    mapping: dict[int, int] = {}
    originals = sorted(
        (
            quest
            for quest in logical_quests
            if is_randomizable_quest(quest, include_events=include_events)
        ),
        key=lambda quest: int(quest["id"]),
    )

    for original in originals:
        candidates = candidate_donors(
            original,
            catalog,
            difficulty_delta=difficulty_delta,
            include_events=include_events,
            same_stage_required=same_stage_required,
        )
        if not candidates:
            continue
        donor = rng.choice(candidates)
        mapping[int(original["id"])] = int(donor["id"])

    return mapping


def validate_mapping(
    mapping: dict[int, int],
    quests_by_id: dict[int, dict],
    *,
    difficulty_delta: int | None = DIFFICULTY_DELTA,
    include_events: bool = False,
    same_stage_required: bool = True,
) -> tuple[str, ...]:
    """Return human-readable contract violations for a generated mapping."""

    errors: list[str] = []
    for original_id, donor_id in sorted(mapping.items()):
        original = quests_by_id.get(int(original_id))
        donor = quests_by_id.get(int(donor_id))
        if original is None:
            errors.append(f"missing original quest {original_id}")
            continue
        if donor is None:
            errors.append(f"missing donor quest {donor_id} for {original_id}")
            continue
        if not is_randomizable_quest(original, include_events=include_events):
            errors.append(f"ineligible original quest {original_id}")
        if not is_randomizable_quest(donor, include_events=include_events):
            errors.append(f"ineligible donor quest {donor_id} for {original_id}")
        if randomizer_family(original) != randomizer_family(donor):
            errors.append(f"family mismatch {original_id}->{donor_id}")
        if same_stage_required and original.get("stage") != donor.get("stage"):
            errors.append(f"stage mismatch {original_id}->{donor_id}")

    return tuple(errors)
