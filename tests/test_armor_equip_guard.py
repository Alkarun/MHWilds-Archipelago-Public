from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def test_step9p_armor_talisman_confirm_guard_contract():
    guard_text = (ROOT / "client" / "AP_CLIENT" / "ArmorEquipGuard.lua").read_text(encoding="utf-8")
    client_text = (ROOT / "client" / "MHWildsAP.lua").read_text(encoding="utf-8")

    # Player equip indexes 1..5 are armor and 6 is the amulet/talisman slot.
    # Confirmation still happens at the same player-box boundary validated for
    # weapons and, at runtime, for talismans.
    assert '"setArmorData(app.EquipDef.EquipSet, System.Boolean)"' in guard_text
    assert '"setAmuletData(app.EquipDef.EquipSet, System.Boolean)"' in guard_text
    assert 'td:get_method("plBoxDecide")' in guard_text
    assert "ARMOR_CANDIDATE" in guard_text
    assert "TALISMAN_CANDIDATE" in guard_text
    assert "ARMOR_EQUIP_BLOCKED" in guard_text
    assert "TALISMAN_EQUIP_BLOCKED" in guard_text
    assert "sdk.PreHookResult.SKIP_ORIGINAL" in guard_text

    # Serialized candidate rarity remains the preferred path: 18=display R1,
    # 11=display R8. Talisman runtime validation uses this path directly.
    assert "[18] = 1" in guard_text
    assert "[11] = 8" in guard_text
    assert 'field_number(data, "_Rare")' in guard_text
    assert '[1] = "helm"' in guard_text
    assert '[5] = "legs"' in guard_text
    assert "if index ~= 6" in guard_text

    # Step 9o runtime showed lightweight armor candidates with _Index populated
    # but _Rare/_Series absent. Step 9p must therefore resolve the full read-only
    # ArmorData through EquipUtil, and retain ArmorDef.Rare as a final fallback.
    assert 'name == "getEquipArmorData"' in guard_text
    assert 'name == "getEquipWorkArmorFromData"' in guard_text
    assert "ARMOR_RESOLVER_FOUND" in guard_text
    assert 'find_method("app.ArmorDef", "Rare(app.ArmorDef.SERIES)")' in guard_text
    assert "display_from_internal_rare" in guard_text
    assert "ARMOR_CONFIRM_FAIL_OPEN" in guard_text
    assert "rarity_source" in guard_text

    # Seed-aware caps: armor uses Progressive Armor Rarity and talismans follow
    # Items.get_talisman_rarity(), which currently follows the armor unlock.
    assert "Guard.Items.get_armor_rarity()" in guard_text
    assert "Guard.Items.get_talisman_rarity()" in guard_text
    assert '"ARMOR LOCKED"' in guard_text
    assert '"TALISMAN LOCKED"' in guard_text

    assert 'require("AP_CLIENT/ArmorEquipGuard")' in client_text
    assert "ArmorEquipGuard.install(Equipment, Items, Notifications)" in client_text
    assert "ArmorEquipGuard.update()" in client_text
    assert "ArmorEquipGuard.draw_ui()" in client_text
    assert 'CLIENT_VERSION = "0.0.22"' in client_text
    assert "Step 9p - armor candidate rarity resolver" in client_text
