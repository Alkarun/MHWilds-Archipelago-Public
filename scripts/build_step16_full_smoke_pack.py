from __future__ import annotations

import hashlib
import importlib.util
import json
import re
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"
MANIFEST = json.loads((ROOT / "release_manifest.json").read_text(encoding="utf-8"))
CLIENT_TEXT = (ROOT / "client" / "MHWildsAP.lua").read_text(encoding="utf-8")

client_match = re.search(r'CLIENT_VERSION\s*=\s*"([^"]+)"', CLIENT_TEXT)
world_match = re.search(r'APWORLD_VERSION\s*=\s*"([^"]+)"', CLIENT_TEXT)
protocol_match = re.search(r'SLOT_PROTOCOL_VERSION\s*=\s*(\d+)', CLIENT_TEXT)
if client_match is None or world_match is None or protocol_match is None:
    raise RuntimeError("Could not read client/APWorld/protocol versions")

CLIENT_VERSION = client_match.group(1)
APWORLD_VERSION = world_match.group(1)
PROTOCOL_VERSION = protocol_match.group(1)

APWORLD = DIST / "mhwilds.apworld"
OUTPUT = DIST / f"MHWildsAP-Step16-FullSmoke-v{CLIENT_VERSION}.zip"
FIXED_ZIP_TIME = (2026, 1, 1, 0, 0, 0)
BAZAAR_MODE = "on"
BAZAAR_ASSET = "natives/STM/GameDesign/Facility/ItemShopData.user.3"


def build_smoke_bazaar_asset() -> bytes:
    """The full-smoke seed enables Bazaar; ship its matching boot-time asset."""
    path = ROOT / "scripts" / "generate_bazaar_shop.py"
    spec = importlib.util.spec_from_file_location("smoke_bazaar_generator", path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Cannot import Bazaar generator: {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    catalog = module.load_catalog()
    variant = catalog["variants"][BAZAAR_MODE]
    payload = module.build_item_shop(variant["ids"])
    if (len(variant["ids"]) != variant["expected_rows"]
            or module.parse_item_shop(payload) != variant["ids"]):
        raise RuntimeError("Full-smoke Bazaar rows do not match its YAML mode")
    return payload

SCOUTS = {
    "debug_tools/step16_multiplayer_quest_scout.lua":
        "reframework/autorun/MHWildsAP_Step16MultiplayerQuestScout.lua",
    "debug_tools/step16_bazaar_scout.lua":
        "reframework/autorun/MHWildsAP_Step16BazaarScout.lua",
    "debug_tools/step16_mantle_scout.lua":
        "reframework/autorun/MHWildsAP_Step16MantleScout.lua",
    "debug_tools/step16_deathlink_scout.lua":
        "reframework/autorun/MHWildsAP_Step16DeathLinkScout.lua",
}

TEST_YAML = """name: WildsStep16
game: Monster Hunter Wilds
description: MHWildsAP Step 16 full smoke

Monster Hunter Wilds:
  progression_balancing: 50
  accessibility: items
  goal: high_rank
  free_quest_checks: true
  event_quest_checks: true
  arena_quest_checks: true
  quest_randomizer: true
  quest_unlock_items: off
  death_link: true
  mantle_items: true
  bazaar_items: on
"""

README = f"""MHWildsAP - STEP 16 FULL SMOKE TEST PACK
========================================

APWorld: {APWORLD_VERSION}
Client: {CLIENT_VERSION}
Slot protocol: {PROTOCOL_VERSION}

This archive is intentionally a TEST pack. It contains the exact production
runtime plus read-only Step 16 diagnostics and the matching mhwilds.apworld.

PREREQUISITES
-------------
- Monster Hunter Wilds
- REFramework
- compatible lua-apclientpp.dll in the game root
- REFramework LooseFileLoader_Enabled=true for Bazaar

INSTALL APWORLD
---------------
Install mhwilds.apworld into the same Archipelago installation used to generate
the seed. Generate a NEW seed; old slot_data is not compatible with these Step
16 options.

INSTALL CLIENT
--------------
Close Wilds, then extract the reframework folder AND matching natives folder
from this archive directly into the MonsterHunterWilds game directory.
This pack already includes the AP-generated ON shop data
(292 rows); disable other mods that replace the same ItemShopData.user.3 path
and back up any existing conflicting asset. Confirm REFramework
LooseFileLoader_Enabled=true before launching Wilds.

For two-player testing install the same client/scouts on both PCs. Each PC must
connect to a DIFFERENT Monster Hunter Wilds slot in the SAME Archipelago room.

RECOMMENDED SEED
----------------
Use WildsStep16.yaml. Duplicate it for Player 2 with another top-level name.

ONE-PASS SMOKE MATRIX
---------------------
1. Bazaar:
   - Open the normal item shop.
   - ON should add safe items without monster hunt materials or certificates.
   - Buy several added rows and reopen the shop.
   - Confirm a monster scale/certificate is NOT sold; check an ore and armor sphere are sold.

2. Mantles:
   - With mantle_items enabled, an already vanilla-owned Rocksteady/Mending/
     Evasion/Corrupted mantle should be refused until its AP item is received.
   - After receiving the AP item, activation should succeed.
   - Ghillie remains vanilla.
   - Use the Mantle Scout "Scan mantle/save schemas" button once and keep JSON.
   - The production client DOES NOT write vanilla StoryPackage flags.

3. Multiplayer randomized quest - normal join:
   - Host posts a randomized Free quest.
   - Player 2 joins before departure.
   - Clear it.
   - On Player 2 expect QUEST_SYNC_RECEIVED / QUEST_SYNC_GUEST_BOUND and
     CHECK_MULTIPLAYER_GUEST using the host LOGICAL quest ID.

4. Multiplayer randomized quest - join in progress:
   - Host departs first.
   - Player 2 joins after quest start.
   - If the initial announce was missed, Player 2 should emit
     QUEST_SYNC_REQUEST_SENT; host should emit QUEST_SYNC_REQUEST_RECEIVED and
     QUEST_SYNC_SENT; Player 2 should then bind the logical/runtime pair.
   - Clear and confirm each slot checks that logical location exactly once.

5. Randomized Event:
   - Launch one enabled mission type 6 Event.
   - Its donor must also be mission type 6.
   - Challenge type 7 and Arena type 8 are never randomizer donors.

6. Challenge/Arena separation:
   - Challenge locations are never seedable. Arena locations are enabled here.
   - No Challenge location should exist in the slot tracker.
   - Arena checks remain available and vanilla (not randomized).

7. DeathLink FAIL without cart:
   - Cause a real quest FAIL without the local hunter first crossing HP to zero.
   - Expect exactly one DEATHLINK_SENT kind=quest_fail.
   - FAIL must not produce a LocationCheck.

8. Donor vanilla rewards:
   - On one randomized quest, record the runtime donor ID from the log.
   - Inspect the quest-clear reward screen and verify rewards belong to the
     donor actually played. This remains a runtime validation item.

FILES TO RETURN
---------------
Run COLLECT_STEP16_RESULTS.cmd after testing on each PC. Return the created
Desktop folder from both players. A Bazaar screenshot is also useful.

SAFETY / CURRENT LIMITS
-----------------------
- Zenny-only smithy crafting is now implemented via native recipe material
  quantities. This particular smoke seed leaves zenny_only_crafting OFF.
  See RC1 notes before assuming all recipe classes have live coverage.
- AP Mantles gate activation; the client mirrors AP-owned combat Mantles
  through the active-skill table without writing vanilla StoryPackage flags.
  Positive mantle-unlock behavior still requires live RC validation.
- Challenge checks are optional and OFF in the recommended smoke.
"""

COLLECTOR = r"""@echo off
setlocal

set "ROOT=%~dp0"
set "OUT=%USERPROFILE%\Desktop\MHWildsAP_STEP16_RESULTS"
if not exist "%OUT%" mkdir "%OUT%"

call :copy "%ROOT%re2_framework_log.txt" "re2_framework_log.txt"
call :copy "%ROOT%reframework\data\MHWildsAP_step16_multiplayer_quest_scout.json" "MHWildsAP_step16_multiplayer_quest_scout.json"
call :copy "%ROOT%reframework\data\MHWildsAP_step16_bazaar_scout.json" "MHWildsAP_step16_bazaar_scout.json"
call :copy "%ROOT%reframework\data\MHWildsAP_step16_mantle_scout.json" "MHWildsAP_step16_mantle_scout.json"
call :copy "%ROOT%reframework\data\MHWildsAP_step16_deathlink_scout.json" "MHWildsAP_step16_deathlink_scout.json"

echo.
echo Results folder:
echo %OUT%
echo.
pause
exit /b

:copy
if exist "%~1" (
  copy /Y "%~1" "%OUT%\%~2" >nul
  echo Copied %~2
) else (
  echo MISSING: %~2
)
exit /b
"""


def write_bytes(archive: zipfile.ZipFile, target: str, data: bytes) -> None:
    info = zipfile.ZipInfo(target.replace("\\", "/"), FIXED_ZIP_TIME)
    info.compress_type = zipfile.ZIP_DEFLATED
    info.external_attr = 0o644 << 16
    archive.writestr(info, data)


def write_text(archive: zipfile.ZipFile, target: str, text: str) -> None:
    write_bytes(archive, target, text.replace("\n", "\r\n").encode("utf-8"))


if not APWORLD.is_file():
    raise FileNotFoundError(
        f"{APWORLD} is missing. Run: python scripts/build_apworld.py"
    )

DIST.mkdir(parents=True, exist_ok=True)

with zipfile.ZipFile(OUTPUT, "w") as archive:
    for entry in MANIFEST["runtime_files"]:
        source = ROOT / entry["source"]
        if not source.is_file():
            raise FileNotFoundError(source)
        write_bytes(archive, entry["target"], source.read_bytes())

    write_bytes(archive, BAZAAR_ASSET, build_smoke_bazaar_asset())

    for source_name, target in SCOUTS.items():
        source = ROOT / source_name
        if not source.is_file():
            raise FileNotFoundError(source)
        write_bytes(archive, target, source.read_bytes())

    write_bytes(archive, "mhwilds.apworld", APWORLD.read_bytes())
    write_text(archive, "WildsStep16.yaml", TEST_YAML)
    write_text(archive, "INSTALL_AND_TEST_STEP16.txt", README)
    write_text(archive, "COLLECT_STEP16_RESULTS.cmd", COLLECTOR)

digest = hashlib.sha256(OUTPUT.read_bytes()).hexdigest()
(OUTPUT.with_suffix(OUTPUT.suffix + ".sha256")).write_text(
    f"{digest}  {OUTPUT.name}\n", encoding="utf-8"
)

print(OUTPUT)
print(f"sha256:{digest}")
