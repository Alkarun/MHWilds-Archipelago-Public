from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def test_step9k_selection_guard_is_preserved_for_reference_only():
    guard = (ROOT / "client" / "AP_CLIENT" / "EquipmentSelectionGuard.lua").read_text(encoding="utf-8")
    client = (ROOT / "client" / "MHWildsAP.lua").read_text(encoding="utf-8")

    # Step 9k's early-callback experiment stays in-tree as research evidence.
    assert 'setWeaponData(app.EquipDef.EquipSet, System.Boolean)' in guard
    assert 'setArmorData(app.EquipDef.EquipSet, System.Boolean)' in guard
    assert 'setAmuletData(app.EquipDef.EquipSet, System.Boolean)' in guard
    assert '<EquipIndex>k__BackingField' in guard
    assert '<WeaponData>k__BackingField' in guard
    assert '<ArmorData>k__BackingField' in guard
    assert '<AmuletData>k__BackingField' in guard
    assert 'EQUIPMENT_SELECTION_BLOCKED' in guard
    assert 'sdk.PreHookResult.SKIP_ORIGINAL' in guard

    # Runtime later proved set*Data is a preview path, not the transaction
    # boundary. The active client therefore uses the plBoxDecide confirmation
    # guards instead of loading the obsolete Step 9k guard.
    assert 'require("AP_CLIENT/EquipmentSelectionGuard")' not in client
    assert 'EquipmentSelectionGuard.install' not in client
    assert 'require("AP_CLIENT/WeaponEquipGuard")' in client
    assert 'require("AP_CLIENT/ArmorEquipGuard")' in client
    assert 'CLIENT_VERSION = "0.0.22"' in client
    assert 'Step 9p - armor candidate rarity resolver' in client


def test_late_rollback_guard_is_not_active_after_step9p():
    client = (ROOT / "client" / "MHWildsAP.lua").read_text(encoding="utf-8")

    assert 'require("AP_CLIENT/EquipmentCommitGuard")' not in client
    assert 'EquipmentCommitGuard.install' not in client
    assert 'Equipment.install_menu_guard()' not in client
