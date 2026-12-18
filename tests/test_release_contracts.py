from __future__ import annotations

import hashlib
import importlib.util
import json
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = json.loads((ROOT / "release_manifest.json").read_text(encoding="utf-8"))

EXPECTED_RUNTIME_SOURCES = {
    "client/MHWildsAP.lua",
    "client/AP_REF/core.lua",
    "client/AP_CLIENT/Items.lua",
    "client/AP_CLIENT/RewardsNative.lua",
    "client/AP_CLIENT/Quests.lua",
    "client/AP_CLIENT/DeathLink.lua",
    "client/AP_CLIENT/Notifications.lua",
    "client/AP_CLIENT/NetworkFeed.lua",
    "client/AP_CLIENT/Tracker.lua",
    "client/AP_CLIENT/EquipmentNative.lua",
    "client/AP_CLIENT/WeaponEquipGuard.lua",
    "client/AP_CLIENT/ArmorEquipGuardNative.lua",
    "client/AP_CLIENT/EquipmentSetGuard.lua",
    "client/AP_CLIENT/ForgeGuard.lua",
    "client/AP_CLIENT/MantleGuard.lua",
    "client/AP_CLIENT/Bazaar.lua",
    "client/AP_CLIENT/ZennyCrafting.lua",
    "client/AP_CLIENT/StreamlinedTransitions.lua",
}

LEGACY_BASENAMES = {
    "Equipment.lua",
    "EquipmentCommitGuard.lua",
    "EquipmentSelectionGuard.lua",
    "ArmorEquipGuard.lua",
    "Lookups.lua",
    "Monsters.lua",
    "Session.lua",
}


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def load_release_module():
    path = ROOT / "scripts" / "build_release.py"
    spec = importlib.util.spec_from_file_location("build_release", path)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def test_release_manifest_is_exactly_the_production_runtime():
    sources = {entry["source"] for entry in MANIFEST["runtime_files"]}
    targets = [entry["target"] for entry in MANIFEST["runtime_files"]]

    assert sources == EXPECTED_RUNTIME_SOURCES
    assert len(targets) == len(set(targets))
    assert all((ROOT / source).is_file() for source in sources)
    assert all(target.startswith("reframework/autorun/") for target in targets)


def test_local_updater_copies_every_production_lua_runtime_file():
    updater = (ROOT / "scripts" / "update_local_test.ps1").read_text(encoding="utf-8")

    for entry in MANIFEST["runtime_files"]:
        source = entry["source"]
        if not source.endswith(".lua"):
            continue
        windows_source = source.replace("/", "\\")
        assert windows_source in updater, source


def test_release_manifest_excludes_legacy_debug_and_test_content():
    sources = {entry["source"] for entry in MANIFEST["runtime_files"]}

    assert not any(source.startswith("debug_tools/") for source in sources)
    assert not any(Path(source).name in LEGACY_BASENAMES for source in sources)
    assert "MHWilds-Test.yaml" in MANIFEST["never_package_files"]
    assert "debug_tools/" in MANIFEST["never_package_prefixes"]
    assert "research/" in MANIFEST["never_package_prefixes"]


def test_apworld_build_is_reproducible():
    build = ROOT / "scripts" / "build_apworld.py"
    output = ROOT / "dist" / "mhwilds.apworld"

    subprocess.run([sys.executable, str(build)], check=True)
    first = sha256(output)
    subprocess.run([sys.executable, str(build)], check=True)
    second = sha256(output)

    assert first == second


def test_release_builder_outputs_clean_client_apworld_and_checksums():
    release = load_release_module()
    client_zip, apworld, checksums = release.build_release(None)

    assert client_zip.is_file()
    assert apworld.is_file()
    assert checksums.is_file()

    with zipfile.ZipFile(client_zip) as archive:
        names = set(archive.namelist())

    expected_targets = {entry["target"] for entry in MANIFEST["runtime_files"]}
    assert expected_targets <= names
    assert {"README.md", "DEVELOPMENT.md", "LICENSE", "THIRD_PARTY.md", "INSTALL.txt", "INSTALL_GUIDE.md", "RC1_NOTES_DRAFT.md"} <= names
    with zipfile.ZipFile(client_zip) as archive:
        assert archive.read("LICENSE") == (ROOT / "LICENSE").read_bytes()
    with zipfile.ZipFile(apworld) as archive:
        assert archive.read("mhwilds/LICENSE") == (ROOT / "LICENSE").read_bytes()
        assert archive.read("mhwilds/THIRD_PARTY.md") == (ROOT / "THIRD_PARTY.md").read_bytes()
    assert "lua-apclientpp.dll" not in names
    assert not any(name.startswith("debug_tools/") for name in names)
    assert not any(Path(name).name in LEGACY_BASENAMES for name in names)
    assert "MHWilds-Test.yaml" not in names

    checksum_rows = {}
    for line in checksums.read_text(encoding="utf-8").splitlines():
        digest, filename = line.split("  ", 1)
        checksum_rows[filename] = digest

    assert checksum_rows[client_zip.name] == sha256(client_zip)
    assert checksum_rows[apworld.name] == sha256(apworld)

    gen_path = ROOT / "scripts" / "generate_bazaar_shop.py"
    spec = importlib.util.spec_from_file_location("release_bazaar_validator", gen_path)
    assert spec and spec.loader
    generator = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(generator)
    catalog = generator.load_catalog()
    asset = "natives/STM/GameDesign/Facility/ItemShopData.user.3"
    for mode in release.BAZAAR_MODES:
        pack = release.RELEASE_DIR / f"MHWilds-Archipelago-bazaar-{mode}-{release._client_version()}.zip"
        assert pack.is_file()
        assert checksum_rows[pack.name] == sha256(pack)
        with zipfile.ZipFile(pack) as archive:
            assert set(archive.namelist()) == {asset, "BAZAAR_INSTALL.txt"}
            ids = generator.parse_item_shop(archive.read(asset))
            assert ids == catalog["variants"][mode]["ids"]
            assert f"Mode: {mode}" in archive.read("BAZAAR_INSTALL.txt").decode("utf-8")
    assert len(checksum_rows) == 2 + len(release.BAZAAR_MODES)


def test_release_tooling_includes_checksum_verifier_and_preflight():
    verifier = ROOT / "scripts" / "verify_release.ps1"
    verifier_cmd = ROOT / "scripts" / "verify_release.cmd"
    preflight = ROOT / "scripts" / "release_preflight.py"
    step15 = ROOT / "scripts" / "test_step15.cmd"

    assert verifier.is_file()
    assert verifier_cmd.is_file()
    assert preflight.is_file()
    assert step15.is_file()
    assert "Get-FileHash" in verifier.read_text(encoding="utf-8")
    assert "ExecutionPolicy Bypass" in verifier_cmd.read_text(encoding="utf-8")
    assert "Release preflight PASS" in preflight.read_text(encoding="utf-8")
    assert "pip install --user pytest" in step15.read_text(encoding="utf-8")


def test_release_install_metadata_includes_protocol_contract():
    release = load_release_module()
    text = release._install_text("0.0.39", "0.0.15", 8, False)

    assert "Client: 0.0.39" in text
    assert "APWorld: 0.0.15" in text
    assert "Slot protocol: 8" in text


def test_full_smoke_pack_has_supported_yaml_and_matching_bazaar():
    """Never advertise a seed mode that the full-smoke ZIP cannot install."""
    subprocess.run(
        [sys.executable, str(ROOT / "scripts" / "build_apworld.py")],
        check=True,
        cwd=ROOT,
    )
    subprocess.run(
        [sys.executable, str(ROOT / "scripts" / "build_step16_full_smoke_pack.py")],
        check=True,
        cwd=ROOT,
    )
    import re
    source = (ROOT / "client" / "MHWildsAP.lua").read_text(encoding="utf-8")
    match = re.search(r'CLIENT_VERSION\s*=\s*"([^"]+)"', source)
    assert match
    pack = ROOT / "dist" / f"MHWildsAP-Step16-FullSmoke-v{match.group(1)}.zip"
    release = load_release_module()
    generator = release._bazaar_generator()
    catalog = generator.load_catalog()
    with zipfile.ZipFile(pack) as archive:
        yaml_text = archive.read("WildsStep16.yaml").decode("utf-8")
        assert "challenge_quest_checks:" not in yaml_text
        assert "arena_quest_checks: true" in yaml_text
        assert "bazaar_items: on" in yaml_text
        ids = generator.parse_item_shop(archive.read(release.BAZAAR_ASSET))
        assert ids == catalog["variants"]["on"]["ids"]
        assert len(ids) == 292


def test_rc1_install_and_draft_notes_have_current_versions():
    release = load_release_module()
    version = release._client_version()
    world = release._world_version()
    guide = (ROOT / "docs" / "INSTALL.md").read_text(encoding="utf-8")
    notes = (ROOT / "docs" / "RELEASE_NOTES_RC1_DRAFT.md").read_text(encoding="utf-8")
    assert f"client `{version}`" in guide
    assert f"APWorld `{world}`" in guide
    assert f"client `{version}`" in notes
    assert f"APWorld `{world}`" in notes
    assert f"MHWilds-Archipelago-bazaar-on-{version}.zip" in guide
    assert "NOT YET RELEASED" in notes
    assert "mantle_items" in notes and "streamlined_transitions" in notes


def test_rc1_player_ui_keeps_diagnostics_collapsed_and_warnings_visible():
    client = (ROOT / "client" / "MHWildsAP.lua").read_text(encoding="utf-8")
    main_ui = client.split("re.on_draw_ui(function()", 1)[1].split("re.on_config_save", 1)[0]
    diagnostics = client.split("local function draw_diagnostics()", 1)[1].split("local function on_off", 1)[0]
    for call in (
        "AP.draw_diagnostics_ui()", "NetworkFeed.draw_ui()", "Quests.draw_ui()",
        "DeathLink.draw_ui()", "MantleGuard.draw_ui()", "Bazaar.draw_ui()",
        "ZennyCrafting.draw_ui()", "StreamlinedTransitions.draw_ui()", "Items.draw_ui()",
        "RewardsNative.draw_ui()", "Equipment.draw_ui()", "WeaponEquipGuard.draw_ui()",
        "ArmorEquipGuard.draw_ui()", "EquipmentSetGuard.draw_ui()", "ForgeGuard.draw_ui()",
        "Notifications.draw_ui()",
    ):
        assert call in diagnostics
        assert call not in main_ui
    for call in (
        "AP.draw_ui()", "Items.draw_warning_ui()", "Tracker.draw_summary_ui()",
        "draw_player_warnings()", "Tracker.draw_ui(summary, checked)",
        'diagnostic_section("Diagnostics (support)", draw_diagnostics)',
    ):
        assert call in main_ui
    assert "if AP.slot_connected and AP.compatible then" in main_ui
    assert "Bazaar.draw_warning_ui()" in client
    assert "Quests.draw_warning_ui()" in client
    assert "re2_framework_log.txt" in diagnostics
    core = (ROOT / "client" / "AP_REF" / "core.lua").read_text(encoding="utf-8")
    assert 'imgui.button("Connect")' in core
    assert 'imgui.button("Disconnect")' in core
    assert 'imgui.button("Retry DLL load")' in core
    assert "Connection error:" in core
