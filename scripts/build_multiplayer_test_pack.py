from __future__ import annotations

import argparse
import importlib.util
import json
import re
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = json.loads((ROOT / "release_manifest.json").read_text(encoding="utf-8"))
CLIENT_TEXT = (ROOT / "client" / "MHWildsAP.lua").read_text(encoding="utf-8")
VERSION_MATCH = re.search(r'CLIENT_VERSION\s*=\s*"([^"]+)"', CLIENT_TEXT)
WORLD_MATCH = re.search(r'APWORLD_VERSION\s*=\s*"([^"]+)"', CLIENT_TEXT)
PROTOCOL_MATCH = re.search(r'SLOT_PROTOCOL_VERSION\s*=\s*(\d+)', CLIENT_TEXT)
if VERSION_MATCH is None or WORLD_MATCH is None or PROTOCOL_MATCH is None:
    raise RuntimeError("Could not read client/APWorld/protocol versions from client/MHWildsAP.lua")

CLIENT_VERSION = VERSION_MATCH.group(1)
APWORLD_VERSION = WORLD_MATCH.group(1)
PROTOCOL_VERSION = PROTOCOL_MATCH.group(1)
parser = argparse.ArgumentParser()
parser.add_argument(
    "--bazaar-mode",
    choices=("off", "on"),
    default="on",
    help="Preload matching static Bazaar asset; default matches current two-PC seed.",
)
args = parser.parse_args()
BAZAAR_MODE = args.bazaar_mode
OUTPUT = ROOT / "dist" / f"MHWildsAP-MultiplayerRandomizer-Test-v{CLIENT_VERSION}.zip"
SCOUTS = {
    "debug_tools/step16_multiplayer_quest_scout.lua":
        "reframework/autorun/MHWildsAP_Step16MultiplayerQuestScout.lua",
    "debug_tools/step16_bazaar_scout.lua":
        "reframework/autorun/MHWildsAP_Step16BazaarScout.lua",
    "debug_tools/step16_equipment_ui_refresh_scout.lua":
        "reframework/autorun/MHWildsAP_Step16EquipmentUIRefreshScout.lua",
    # The Mantle and Smithy gameplay contracts were already validated.
    # Excluding their verbose research scouts keeps P2 logs small and focused.
}
FIXED_ZIP_TIME = (2026, 1, 1, 0, 0, 0)


def write_bytes(archive: zipfile.ZipFile, target: str, data: bytes) -> None:
    info = zipfile.ZipInfo(target.replace("\\", "/"), FIXED_ZIP_TIME)
    info.compress_type = zipfile.ZIP_DEFLATED
    info.external_attr = 0o644 << 16
    archive.writestr(info, data)


def write_text(archive: zipfile.ZipFile, target: str, text: str) -> None:
    write_bytes(archive, target, text.replace("\n", "\r\n").encode("utf-8"))


install_text = f"""MHWildsAP - PLAYER 2 MULTIPLAYER RANDOMIZER TEST PACK
==========================================================

Client: {CLIENT_VERSION}
APWorld expected: {APWORLD_VERSION}
Slot protocol: {PROTOCOL_VERSION}
Bazaar static mode: {BAZAAR_MODE}

CONTENTS
--------
- Complete production MHWildsAP runtime.
- READ-ONLY diagnostics for multiplayer, Bazaar and equipment UI refresh (no verbose Mantle/Smithy scouts).
- Exact AP-generated boot-time Bazaar asset for the selected mode (unless off).
- A collector for the runtime log, scout JSON files and durable quest-check state.
- A lightweight read-only equipment UI refresh observer (no native hooks).

PREREQUISITES
-------------
1. Monster Hunter Wilds + working REFramework.
2. Compatible lua-apclientpp.dll in the MonsterHunterWilds game root.
3. Both PCs use this same client version.
4. Each PC connects to a DIFFERENT Monster Hunter Wilds AP slot in the SAME room.
   In the current test room, Player 2 can use slot "Nova" if that is the intended
   second slot. Never connect Player 1 and Player 2 to the same AP slot.

INSTALL PLAYER 2
----------------
1. Close Monster Hunter Wilds.
2. Extract the CONTENTS of this ZIP into the MonsterHunterWilds game folder.
3. Merge/replace reframework files when asked.
4. Verify REFramework LooseFileLoader_Enabled=true when Bazaar mode is not off.
5. The packaged Bazaar mode MUST match the seed's bazaar_items option.
   If you use a different seed, rebuild with --bazaar-mode <seed_mode>.
6. Start Wilds and connect Player 2 to its own AP slot.
7. Expected for the current test seed: BAZAAR_CONFIG ... static_rows=292
   expected_rows=292 static_mismatch=false restart_required=false.

TEST A - RANDOMIZED FREE QUEST / NORMAL JOIN
--------------------------------------------
1. Both AP clients connected.
2. Player 1 posts a Free quest that is visibly randomized (logical != runtime).
3. Player 2 joins BEFORE departure.
4. Clear it together.
Expected on Player 2:
  QUEST_SYNC_RECEIVED
  QUEST_SYNC_GUEST_BOUND
  QUEST_SYNC_ACK_SENT
  CHECK_MULTIPLAYER_GUEST
  CHECK_SENT then CHECK_CONFIRMED for the HOST LOGICAL quest ID.
Expected on Player 1:
  QUEST_SYNC_ACK_RECEIVED
  exactly one check for the same logical quest ID.

TEST B - JOIN IN PROGRESS
-------------------------
1. Player 1 posts another randomized Free quest and departs alone.
2. Player 2 joins after the quest is already running.
Expected recovery if the initial announce was missed:
  P2: QUEST_SYNC_REQUEST_SENT
  P1: QUEST_SYNC_REQUEST_RECEIVED
  P1: targeted QUEST_SYNC_SENT
  P2: QUEST_SYNC_RECEIVED + QUEST_SYNC_GUEST_BOUND
3. Clear together. Both slots must check the logical ID exactly once.

TEST C - AP DISCONNECT / RECONNECT DURING THE QUEST
---------------------------------------------------
This test disconnects ARCHIPELAGO only. Do NOT leave the Wilds multiplayer quest.
1. Start a randomized quest together and wait until Player 2 is fully in quest.
2. On Player 2, REFramework > MHWilds AP > Disconnect.
3. Keep playing in the same Wilds quest for a few seconds.
4. Reconnect Player 2 to its own AP slot.
Expected:
  P2: SLOT_CONNECTED
  P2: QUEST_SYNC_RECONNECT_RESYNC role=guest
  P2: QUEST_SYNC_REQUEST_SENT
  P1: QUEST_SYNC_REQUEST_RECEIVED
  P1: targeted QUEST_SYNC_SENT
  P2: QUEST_SYNC_RECEIVED / bind remains the same logical/runtime pair.
  Scout: no net.leave_member / net.leave_session event caused by the AP reconnect.
5. Clear it. There must be no duplicate, missing or donor-ID check.

Optional mirror test:
- Repeat once with Player 1's AP client disconnected/reconnected.
Expected P1:
  QUEST_SYNC_RECONNECT_RESYNC role=host
  immediate QUEST_SYNC_SENT.

TEST D - RANDOMIZED EVENT QUEST
-------------------------------
1. Choose an enabled Event quest (Wilds mission type 6) whose mapping is
   logical != runtime.
2. Player 1 posts it and Player 2 joins before departure.
3. Confirm both PCs play the SAME randomized donor.
4. Clear it.
Expected:
- same host logical/runtime pair on both clients;
- CHECK_MULTIPLAYER_GUEST on P2;
- logical Event location checked exactly once per slot;
- no Challenge/Arena donor substitution.

TEST E - LIVE PROGRESSIVE EQUIPMENT REFRESH
-------------------------------------------
1. On Player 2, open the equipment-change menu and highlight an item that is
   exactly one rarity above the current AP cap.
2. Send/cheat ONE matching Progressive Weapon Rarity or Progressive Armor
   Rarity to Player 2, using the same AP test method as before.
3. Do NOT disconnect AP and do NOT close/reopen the equipment menu.
4. Confirm the newly legal weapon/armor immediately.
Expected:
- PROGRESSION_UPDATE changes the cap immediately;
- no unrelated MANTLE_EQUIP_BLOCKED appears for the weapon/armor confirmation;
- the newly legal item equips without reconnecting AP or reopening the menu;
- a genuinely over-cap weapon or armor is still blocked by its respective
  guard. Talismans are unrestricted and must NEVER block equip or joining.

TEST F - INVALID GUEST EQUIPMENT REJECTION
------------------------------------------
1. Player 1 posts a Free or Event quest and leaves it posted.
2. Player 2 deliberately equips at least one WEAPON/ARMOR ABOVE its AP rarity
   cap. A high-rarity talisman alone is now fully legal.
3. Player 2 attempts to join Player 1.
Expected on Player 2:
  QUEST_GUEST_EQUIPMENT_REJECT_PENDING
  MP_QUEST_DIRECTOR_CALL method=notifyInviteJoinFailed()
  MP_QUEST_DIRECTOR_CALL method=notifyLeaveQuestSession()
  QUEST_GUEST_EQUIPMENT_REJECTED ... invite_failed=true leave_session=true
4. Without Player 1 cancelling/reposting the quest, Player 2 returns to a normal
   non-quest state, changes to legal equipment and joins that SAME posted quest.
5. Player 2 must also remain able to leave/join other quests normally.

IMPORTANT
---------
- This pack ships the generated boot-time ItemShopData for its explicit Bazaar
  mode. It is not an arbitrary third-party binary and is not in the release
  manifest. Back up any conflicting shop mod before extracting the ZIP.
- A Wilds network disconnect is a different failure mode. For Test C, only
  disconnect the Archipelago client while remaining in the same Wilds quest.
- Do not worry about the REFramework overlay on the guest beyond connection/logs.
- Quest sync is host-authoritative. Player 2 must not independently rerandomize
  the host's runtime donor.
- The durable MHWildsAP_quest_checks.json should end with no pending quest after
  successful server acknowledgement.

SAME-SEED NEW-ROOM LOCAL RESET (EXPLICIT, OFF BY DEFAULT)
-------------------------------------------------------------
If you create a NEW room with the SAME .archipelago seed, old local item
indices and quest checks may be mistakenly carried over. AP RoomInfo does
not expose a reliable unique room ID, so no automatic reset is performed.
For BOTH PCs, BEFORE reconnecting to the new room:
1. CLOSE Wilds.
2. Run RESET_AP_NEW_ROOM.cmd and inspect the DRY RUN seed::slot key.
3. Only if you confirmed the room really changed, run:
   RESET_AP_NEW_ROOM.cmd -Apply
This creates a local backup and resets only the current seed::slot AP item
and quest-check journals, NOT the Wilds save or Archipelago server.
Existing physical items remain in your inventory and may be granted again
by the new room. A shorter server ReceivedItems history triggers a visible
warning, but it is a heuristic, NOT proof of a new room. NEVER apply this
reset on an ordinary reconnect or when resuming the same room URL.

TEST G - IN-PLACE EQUIPMENT UI PROGRESSION REFRESH (OPTIONAL)
----------------------------------------------------------------
1. While connected to AP, open the equipment box and highlight an R-cap+1 item.
2. REFramework > Step 16 Equipment UI Refresh Scout: Snapshot current selection,
   then Scan possible native refresh methods (once).
3. Keep the menu open. Receive one actual AP Progressive Weapon/Armor Rarity.
4. Without closing the window, take another snapshot, re-hover the same item,
   and try to equip it. Do not force new checks if none are available.
5. Return the scout JSON along with the logs. This scout never modifies saves.

FILES TO SEND BACK
------------------
Run COLLECT_MULTI_TEST_RESULTS.cmd on BOTH PCs after the six tests.
The ZIP includes MHWildsAP_MULTI_COLLECTION_INFO.json with actual runtime
client/pack versions, slot, log timestamps and multiplayer scout event count.
Confirm BOTH runtime versions match and logs cover the SAME Wilds session.
Return the two ZIP archives.
"""

collector = r"""@echo off
setlocal
set "GAME=%~dp0"

rem This CMD must remain in MonsterHunterWilds, not on the Desktop.
if not exist "%GAME%reframework\autorun\MHWildsAP.lua" (
    echo [STOP] Put this collector in the MonsterHunterWilds game folder.
    echo [STOP] No MHWildsAP.lua found at "%GAME%reframework\autorun\".
    pause
    exit /b 2
)

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%GAME%COLLECT_MULTI_TEST_RESULTS.ps1" -GamePath "%GAME%."
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" echo [STOP] Collection failed with exit code %RC%.
pause
exit /b %RC%
"""

OUTPUT.parent.mkdir(parents=True, exist_ok=True)

# Generate the same independently-written ItemShopData as update_local_dev.
# The former Player2 pack omitted this asset, silently loading 26 vanilla rows
# even though the 0.0.24 seed requested 292 rows and a restart was required.
bazaar_asset = None
if BAZAAR_MODE != "off":
    path = ROOT / "scripts" / "generate_bazaar_shop.py"
    spec = importlib.util.spec_from_file_location("ap_bazaar_test_pack", path)
    module = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(module)
    variant = module.load_catalog()["variants"][BAZAAR_MODE]
    bazaar_asset = module.build_item_shop(variant["ids"])
    if module.parse_item_shop(bazaar_asset) != variant["ids"]:
        raise RuntimeError("Bazaar static pack asset failed round-trip validation")

with zipfile.ZipFile(OUTPUT, "w") as archive:
    for entry in MANIFEST["runtime_files"]:
        source = ROOT / entry["source"]
        if not source.is_file():
            raise FileNotFoundError(source)
        write_bytes(archive, entry["target"], source.read_bytes())

    for source_name, target in SCOUTS.items():
        source = ROOT / source_name
        if not source.is_file():
            raise FileNotFoundError(source)
        write_bytes(archive, target, source.read_bytes())

    if bazaar_asset is not None:
        write_bytes(
            archive,
            "natives/STM/GameDesign/Facility/ItemShopData.user.3",
            bazaar_asset,
        )

    write_text(archive, "INSTALL_MULTI_TEST.txt", install_text)
    write_bytes(
        archive,
        "RESET_AP_NEW_ROOM.ps1",
        (ROOT / "scripts" / "reset_ap_new_room_state.ps1").read_bytes(),
    )
    write_text(archive, "RESET_AP_NEW_ROOM.cmd", r"""@echo off
setlocal
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0RESET_AP_NEW_ROOM.ps1" -GamePath "%~dp0." %*
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" echo [STOP] AP reset preview/apply failed: %RC%
pause
exit /b %RC%
""")

    write_text(archive, "COLLECT_MULTI_TEST_RESULTS.cmd", collector)
    write_bytes(
        archive,
        "COLLECT_MULTI_TEST_RESULTS.ps1",
        (ROOT / "scripts" / "collect_multi_results.ps1").read_bytes(),
    )
    write_text(
        archive,
        "TEST_PACK_VERSION.txt",
        f"MHWildsAP multiplayer randomizer test pack\nClient {CLIENT_VERSION}\nBazaar {BAZAAR_MODE}\nCommit-built pack\n",
    )

print(OUTPUT)
