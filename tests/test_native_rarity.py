from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def test_step9q_client_uses_native_rarity_modules():
    text = (ROOT / "client" / "MHWildsAP.lua").read_text(encoding="utf-8")
    assert 'CLIENT_VERSION = "0.0.23"' in text
    assert 'require("AP_CLIENT/EquipmentNative")' in text
    assert 'require("AP_CLIENT/ArmorEquipGuardNative")' in text
    assert "Step 9q - native displayed rarity classification" in text


def test_step9q_current_armor_uses_equiputil_getrare():
    text = (ROOT / "client" / "AP_CLIENT" / "EquipmentNative.lua").read_text(encoding="utf-8")
    assert '"getEquipCurrentArmorDatas()"' in text
    assert '"getRare(app.user_data.ArmorData.cData)"' in text
    assert "display_from_internal" in text
    assert "return raw + 1" in text
    assert "ArmorDef.Rare" not in text
    assert "smithy sort order" in text


def test_step9q_armor_candidate_never_calls_armordef_rare():
    text = (ROOT / "client" / "AP_CLIENT" / "ArmorEquipGuardNative.lua").read_text(encoding="utf-8")
    assert '"getRare(app.user_data.ArmorData.cData)"' in text
    assert "EquipUtil.getRare(ArmorData)+1" in text
    assert "ArmorDef.Rare" in text  # explanatory comment only
    assert ':call(nil, series' not in text
    assert "series_token" in text
    assert "sdk.PreHookResult.SKIP_ORIGINAL" in text
