from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def test_step9n_weapon_confirm_guard_contract():
    guard_text = (ROOT / "client" / "AP_CLIENT" / "WeaponEquipGuard.lua").read_text(encoding="utf-8")
    client_text = (ROOT / "client" / "MHWildsAP.lua").read_text(encoding="utf-8")

    # Runtime probes established setWeaponData as the preview source and
    # plBoxDecide as the player-box confirmation boundary.
    assert '"setWeaponData(app.EquipDef.EquipSet, System.Boolean)"' in guard_text
    assert 'td:get_method("plBoxDecide")' in guard_text
    assert "WEAPON_CANDIDATE" in guard_text
    assert "WEAPON_EQUIP_BLOCKED" in guard_text
    assert "sdk.PreHookResult.SKIP_ORIGINAL" in guard_text

    # WeaponData._Rare is a reverse-valued RARE_Serializable: 18=display R1,
    # 11=display R8 for the currently supported Wilds progression range.
    assert "[18] = 1" in guard_text
    assert "[11] = 8" in guard_text
    assert 'field_number(data, "_Rare")' in guard_text

    # The gate is seed-aware and only arms after an AP slot is connected.
    assert "Guard.Equipment.is_armed()" in guard_text
    assert "Guard.Items.get_weapon_rarity()" in guard_text
    assert '"WEAPON LOCKED"' in guard_text

    assert 'require("AP_CLIENT/WeaponEquipGuard")' in client_text
    assert "WeaponEquipGuard.install(Equipment, Items, Notifications)" in client_text
    assert "WeaponEquipGuard.update()" in client_text
    assert "WeaponEquipGuard.draw_ui()" in client_text
    assert 'CLIENT_VERSION = "0.0.22"' in client_text
