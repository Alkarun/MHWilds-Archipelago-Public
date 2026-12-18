"""Contract tests for explicit safe new-room reset (no implicit AP state mutation)."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def source(path):
    return (ROOT / path).read_text(encoding="utf-8")


def test_powershell_reset_requires_explicit_apply_with_running_game_refusal():
    script = source("scripts/reset_ap_new_room_state.ps1")
    assert '[switch]$Apply' in script
    assert "Get-Process -Name \"MonsterHunterWilds\"" in script
    assert 'if (-not $Apply)' in script
    assert '[DRY RUN] Nothing changed' in script
    assert 'Loaded state key=' in script


def test_only_current_seed_slot_is_removed_and_backups_precede_writes():
    script = source("scripts/reset_ap_new_room_state.ps1")
    assert '"MHWildsAP_items.json", "MHWildsAP_quest_checks.json"' in script
    assert '$document.PSObject.Properties[$StateKey]' in script
    assert '$record.Document.PSObject.Properties.Remove($StateKey)' in script
    assert 'Copy-Item -LiteralPath $record.Path -Destination' in script
    assert script.index('Copy-Item -LiteralPath $record.Path -Destination') < script.index(
        '$record.Document.PSObject.Properties.Remove($StateKey)'
    )
    assert 'Failed to write AP journals; restored both backups' in script
    assert 'No game save or server check was changed' in script


def test_p2_zip_includes_manual_room_reset_script_without_autoreset():
    pack = source("scripts/build_multiplayer_test_pack.py")
    assert '"RESET_AP_NEW_ROOM.ps1"' in pack
    assert '"RESET_AP_NEW_ROOM.cmd"' in pack
    assert '"scripts" / "reset_ap_new_room_state.ps1"' in pack
    assert 'RESET_AP_NEW_ROOM.cmd -Apply' in pack
    assert 'NOT the Wilds save or Archipelago server' in pack
    assert 'NEVER apply this' in pack
    assert 'reset on an ordinary reconnect' in pack


def test_new_room_warning_is_visible_but_never_auto_resets_journals():
    items = source("client/AP_CLIENT/Items.lua")
    client = source("client/MHWildsAP.lua")
    assert "Items.room_reset_suspected = true" in items
    assert "POSSIBLE NEW AP ROOM" in items
    assert "type(Items.Notifications.show_error)" in items
    assert "action=close_game_preview_then_apply_RESET_AP_NEW_ROOM" in items
    assert "Items.initialize(AP, RewardsNative, Notifications)" in client
    assert "Items.room_reset_suspected = false" in items
    assert "Remove-Item" not in items


def test_new_room_reset_preview_shows_journal_index_and_scope():
    script = source("scripts/reset_ap_new_room_state.ps1")
    assert "[PREVIEW] Existing local ReceivedItems index=" in script
    assert "[SCOPE] This reset clears only local AP items/check journals" in script
    assert "ONLY for a truly NEW AP room with the SAME seed" in script


def test_same_seed_reset_not_in_production_runtime():
    manifest = source("release_manifest.json")
    assert 'reset_ap_new_room_state.ps1' not in manifest
    assert 'RESET_AP_NEW_ROOM.cmd' not in manifest


def test_p2_cmd_game_path_arguments_are_safe_with_trailing_slash():
    """The pack root comes from %%~dp0 (always ends with a backslash).

    Quoted Windows CLI args ending with a backslash can swallow the closing quote;
    append a dot so Resolve-Path receives a normal directory path on PC2.
    This applies to both collector and same-seed new-room reset wrappers.
    """
    pack = source("scripts/build_multiplayer_test_pack.py")
    assert '-GamePath "%GAME%."' in pack
    assert '-GamePath "%~dp0." %*' in pack
    assert '-GamePath "%GAME%"' not in pack
    assert '-GamePath "%~dp0" %*' not in pack
