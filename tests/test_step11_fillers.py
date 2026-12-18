from __future__ import annotations

from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def read(relative: str) -> str:
    return (ROOT / relative).read_text(encoding="utf-8")


def weight_block(source: str, name: str, next_name: str) -> str:
    return source.split(name, 1)[1].split(next_name, 1)[0]


def test_supply_cache_is_not_an_active_apworld_item():
    source = read("ap_world/items.py")
    assert '"Supply Cache"' not in source
    assert "SUPPLY_CACHE" not in source


def test_low_rank_fillers_allow_buff_and_heavy_spheres():
    source = read("ap_world/items.py")
    block = weight_block(source, "LOW_FILLER_WEIGHTS", "HIGH_FILLER_WEIGHTS")

    assert "(ZENNY_PACK, 30)" in block
    assert "(POTIONS_PACK, 30)" in block
    assert "(TRAP_PACK, 20)" in block
    assert "(SPHERE_PLUS_PACK, 10)" in block
    assert "(MEAL_VOUCHER_PACK, 5)" in block
    assert "(HUNTER_POINTS_PACK, 5)" in block
    assert "(BUFF_PACK, 5)" in block
    assert "(HEAVY_SPHERE_PACK, 5)" in block


def test_high_rank_fillers_include_buff_and_heavy_spheres():
    source = read("ap_world/items.py")
    block = source.split("HIGH_FILLER_WEIGHTS", 1)[1].split("def progression_items_for_cap", 1)[0]

    assert "(ZENNY_PACK, 25)" in block
    assert "(POTIONS_PACK, 25)" in block
    assert "(TRAP_PACK, 15)" in block
    assert "(SPHERE_PLUS_PACK, 10)" in block
    assert "(HUNTER_POINTS_PACK, 10)" in block
    assert "(MEAL_VOUCHER_PACK, 5)" in block
    assert "(BUFF_PACK, 5)" in block
    assert "(HEAVY_SPHERE_PACK, 5)" in block


def test_runtime_pack_quantities_match_step11_design():
    rewards = read("client/AP_CLIENT/RewardsNative.lua")

    assert 'amount = 5000, label = "5000 Zenny"' in rewards
    assert 'amount = 5, label = "5 Mega Potions"' in rewards
    assert 'amount = 1, label = "1 Max Potion"' in rewards
    assert 'amount = 4, label = "4 Tranq Bombs"' in rewards
    assert 'amount = 2, label = "2 Mega Barrel Bombs"' in rewards
    assert 'amount = 3, label = "3 Armor Sphere+"' in rewards
    assert 'MEGA_DEMONDRUG = 169' in rewards
    assert 'MEGA_ARMORSKIN = 172' in rewards
    assert 'amount = 2, label = "2 Mega Demondrugs"' in rewards
    assert 'amount = 2, label = "2 Mega Armorskins"' in rewards
    assert 'amount = 5, label = "5 Might Seeds"' in rewards
    assert 'amount = 5, label = "5 Adamant Seeds"' in rewards
    assert 'amount = 1, label = "1 Heavy Armor Sphere"' in rewards
    assert 'amount = 1, label = "1 Pick-a-meal Voucher"' in rewards
    assert 'amount = 1000, label = "1000 Hunter Points"' in rewards


def test_all_physical_filler_packs_are_immediate_at_any_rank():
    rewards = read("client/AP_CLIENT/RewardsNative.lua")
    items = read("client/AP_CLIENT/Items.lua")

    assert "HIGH_RANK_ONLY" not in rewards
    assert "deferred until an R5+" not in rewards
    assert "is_high_rank_phase" not in items


def test_received_physical_rewards_are_journaled_before_completion():
    items = read("client/AP_CLIENT/Items.lua")

    assert "pending_effects" in items
    assert "ITEM_EFFECT_JOURNALED" in items
    assert "ITEM_EFFECT_COMPLETE" in items
    assert "component_index" in items
