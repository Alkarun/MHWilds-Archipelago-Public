"""Integration tests of the exact archived Player 2 install/test pack.

The build is source-only: no Monster Hunter Wilds, save data or native DLL
is needed. Every generated shop asset is decoded again to verify row identity.
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
import re
import subprocess
import sys
import zipfile
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
BAZAAR_ASSET = "natives/STM/GameDesign/Facility/ItemShopData.user.3"

spec = importlib.util.spec_from_file_location(
    "bazaar_shop_for_pack_integration",
    ROOT / "scripts" / "generate_bazaar_shop.py",
)
assert spec is not None and spec.loader is not None
generator = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generator)
CATALOG = generator.load_catalog()

CLIENT = (ROOT / "client" / "MHWildsAP.lua").read_text(encoding="utf-8")
CLIENT_VERSION = re.search(r'CLIENT_VERSION\s*=\s*"([^"]+)"', CLIENT).group(1)
OUTPUT = ROOT / "dist" / f"MHWildsAP-MultiplayerRandomizer-Test-v{CLIENT_VERSION}.zip"
MANIFEST = json.loads((ROOT / "release_manifest.json").read_text(encoding="utf-8"))
RUNTIME = {entry["target"] for entry in MANIFEST["runtime_files"]}
SCOUTS = {
    "reframework/autorun/MHWildsAP_Step16MultiplayerQuestScout.lua",
    "reframework/autorun/MHWildsAP_Step16BazaarScout.lua",
    "reframework/autorun/MHWildsAP_Step16EquipmentUIRefreshScout.lua",
}
TOOLS = {
    "COLLECT_MULTI_TEST_RESULTS.ps1",
    "COLLECT_MULTI_TEST_RESULTS.cmd",
    "RESET_AP_NEW_ROOM.ps1",
    "RESET_AP_NEW_ROOM.cmd",
    "INSTALL_MULTI_TEST.txt",
    "TEST_PACK_VERSION.txt",
}


def build(mode: str) -> bytes:
    subprocess.run(
        [sys.executable, str(ROOT / "scripts" / "build_multiplayer_test_pack.py"),
         "--bazaar-mode", mode],
        check=True, cwd=ROOT, capture_output=True, text=True,
    )
    return OUTPUT.read_bytes()


@pytest.mark.parametrize(
    "mode,rows",
    [("off", None), ("on", 292)],
)
def test_all_bazaar_modes_build_and_round_trip_exact_packaged_rows(mode, rows):
    build(mode)
    with zipfile.ZipFile(OUTPUT) as archive:
        names = set(archive.namelist())
        assert len(names) == len(archive.namelist())  # no shadowed ZIP paths
        assert RUNTIME | SCOUTS | TOOLS <= names
        assert (BAZAAR_ASSET in names) == (rows is not None)
        assert not any(name.startswith("reframework/data/") for name in names)
        assert "lua-apclientpp.dll" not in names  # separate external dependency
        assert f"Client {CLIENT_VERSION}" in archive.read("TEST_PACK_VERSION.txt").decode()
        assert f"Bazaar {mode}" in archive.read("TEST_PACK_VERSION.txt").decode()
        assert f"Bazaar static mode: {mode}" in archive.read("INSTALL_MULTI_TEST.txt").decode()
        collector = archive.read("COLLECT_MULTI_TEST_RESULTS.cmd").decode()
        reset = archive.read("RESET_AP_NEW_ROOM.cmd").decode()
        assert '-GamePath "%GAME%."' in collector
        assert '-GamePath "%~dp0." %*' in reset
        if rows is not None:
            packed_ids = generator.parse_item_shop(archive.read(BAZAAR_ASSET))
            assert len(packed_ids) == rows
            assert packed_ids == CATALOG["variants"][mode]["ids"]


def test_repeated_same_mode_pack_build_is_byte_identical():
    first = hashlib.sha256(build("on")).hexdigest()
    second = hashlib.sha256(build("on")).hexdigest()
    assert first == second, "Player 2 test ZIP should be reproducible"
