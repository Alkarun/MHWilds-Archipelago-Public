"""Regression contracts for the 2026-11-09 Player 2 stale-cache reproduction.

Observed: Nova on PC1 replayed 6 AP items => weapon R5 / armor R3;
Nova on PC2 had last_received_index=5 but weapon R1 / armor R1.
The new reconciliation MUST restore logical items without re-granting physical loot.
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def read(path: str) -> str:
    return (ROOT / path).read_text(encoding="utf-8")


def test_complete_server_history_rebuilds_stale_logical_progression():
    source = read("client/AP_CLIENT/Items.lua")
    block = source.split("local function reconcile_logical_from_complete_history(", 1)[1].split(
        "function Items.initialize(", 1
    )[0]
    assert 'or #ordered < last_index + 1' in block
    assert "if index ~= next_index or type(item.item) ~= \"number\" then" in block
    assert "if next_index ~= last_index + 1 then return end" in block
    assert "resolve_item_name(item.item)" in block
    assert "expected[name] = (expected[name] or 0) + 1" in block
    assert "Items.held = repaired" in block
    assert "if not persist_seed_state() then" in block
    assert "Items.held = previous" in block
    assert "ITEM_STATE_RECONCILED source=complete_received_history" in block
    assert "reconcile_logical_from_complete_history(ordered)" in source


def test_physical_rewards_are_not_duplicated_by_server_history_replay():
    source = read("client/AP_CLIENT/Items.lua")
    block = source.split("local function reconcile_logical_from_complete_history(", 1)[1].split(
        "function Items.initialize(", 1
    )[0]
    assert "Items.Rewards.is_reward(name)" in block
    assert "repaired[name] = count -- physical items: keep durable grant history" in block
    assert "queue_physical_item(" not in block
    assert "apply_logical_item(" not in block
    assert "Items.pending_effects =" not in block
    assert "physical_preserved=true" in block


def test_p2_package_contains_game_root_collector_and_ap_item_journal():
    pack = read("scripts/build_multiplayer_test_pack.py")
    collector = read("scripts/collect_multi_results.ps1")
    assert "COLLECT_MULTI_TEST_RESULTS.ps1" in pack
    assert '"scripts" / "collect_multi_results.ps1"' in pack
    assert 'if not exist "%GAME%reframework\\autorun\\MHWildsAP.lua"' in pack
    assert "MHWildsAP_items.json" in collector
    assert "Compress-Archive" in collector
