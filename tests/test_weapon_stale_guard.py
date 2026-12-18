"""Regressions reproduced by PC1 2026-11-09 log after 0.0.103 UI scout.

At 18:15:44 an R4 candidate was correctly blocked under R3; the player kept
the menu open. At 18:16:26 the snapshot reported R4 preview aged 1712 frames
with cap R3. At 18:16:29 the live equipment state was main=R4 / cap=R3.

This was caused by WeaponEquipGuard.evaluate_confirm returning true on a
stale candidate (5-second MAX_HOVER_AGE_FRAMES=300). While AP is armed and
the confirm is for a weapon, stale/missing/unknown data must NEVER allow a
transaction. Talismans/armor remain handled by their own guards.
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


def weapon_confirm():
    src = read("client/AP_CLIENT/WeaponEquipGuard.lua")
    return src.split("local function evaluate_confirm(controller)", 1)[1].split(
        "local function notify_block(", 1
    )[0]


def test_weapon_confirmation_rejects_stale_missing_and_unresolved_candidates():
    source = read("client/AP_CLIENT/WeaponEquipGuard.lua")
    block = weapon_confirm()
    assert "local MAX_HOVER_AGE_FRAMES = 1800" in source
    assert 'return false, "weapon selection not resolved; select it again", nil' in block
    assert 'return false, "weapon selection stale; select it again", candidate' in block
    assert 'return false, "weapon selection changed; select it again", candidate' in block
    assert 'return false, "weapon rarity unresolved; select it again", candidate' in block
    assert "return true, \"stale weapon candidate\"" not in block
    assert "return true, \"no weapon candidate\"" not in block
    assert "return true, \"candidate rarity unavailable\"" not in block


def test_weapon_guard_does_not_block_armor_or_talismans_on_stale_weapon_hover():
    block = weapon_confirm()
    assert "local selected_equip_index = selection_equip_index(controller)" in block
    assert "if selected_equip_index ~= 0 and selected_equip_index ~= 7 then" in block
    assert block.index("if selected_equip_index ~= 0") < block.index("local candidate = Guard.hovered")
    assert "return true, selected_equip_index == nil" in block


def test_same_seed_new_room_regression_only_warns_never_auto_replays_rewards():
    items = read("client/AP_CLIENT/Items.lua")
    part = items.split("-- A reset AP room using the SAME seed/slot", 1)[1].split(
        "for _, item in ipairs(ordered) do", 1
    )[0]
    assert "ITEM_HISTORY_SHORTER_THAN_LOCAL" in part
    assert "possible_new_room_same_seed=true" in part
    assert "manual_reset_required=true" in part
    assert "physical_rewards_untouched=true" in part
    assert "persist_seed_state(" not in part
    assert "Items.held =" not in part
    assert "Items.last_received_index =" not in part
