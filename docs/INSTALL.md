# Installation — MHWilds Archipelago RC1 (candidate)

**Current build:** REFramework client `0.0.106`; APWorld `0.0.24`; slot-data protocol `14`.
This guide covers the **RC1 prerelease**, not a stable release. See [RC1 notes](RELEASE_NOTES_RC1_DRAFT.md) and [validation baseline](VALIDATION_BASELINE.md). **v0.0.106 updates only the Lua client and leaves APWorld 0.0.24/protocol 14 unchanged; existing compatible seeds and local AP journals do not need a reset.**

## Prerequisites

- **Monster Hunter Wilds PC**, using compatible Wilds game data (the optional Bazaar serializer targets Wilds **v1.041 / TDB81**).
- Compatible **REFramework for MH Wilds**, installed and working.
- Compatible external **`lua-apclientpp.dll`**, installed in the **MonsterHunterWilds game root**. It is **not included** in the production release ZIP.
- Archipelago **0.6.7+**, with matching custom `mhwilds.apworld` installed for generation.

The separately prepared RC1 native archive is `MHWildsAP-lua-apclientpp-v0.6.5-ref-lua543-msvc-x64.zip`. The tested DLL SHA-256 is `e9757e78f618a95ef5caae5f47dc89f6ec95a7bcee6a30ab9788c2f5cf2861ba`. It passed local check/reward and hosted-room connection/reconnect smoke. Obtain the exact validated archive from the [RC1 release](https://github.com/Alkarun/MHWilds-Archipelago-Public/releases/tag/v0.0.106-rc1), verify its `SHA256.txt`, and retain its dependency notices, build provenance and patch. The ordinary upstream DLL has not been validated as interchangeable. Back up the installed DLL before replacing it.

Do not mix REFramework Lua versions, old AP clients, or a seed generated with an incompatible APWorld/protocol. This release intentionally contains no research/debug autorun modules.

## Files to download

Download the matching files from the [RC1 release](https://github.com/Alkarun/MHWilds-Archipelago-Public/releases/tag/v0.0.106-rc1):

| File | Purpose |
| --- | --- |
| `MHWilds-Archipelago-client-0.0.106.zip` | Clean production REFramework Lua runtime |
| `mhwilds-0.0.24.apworld` | Custom Archipelago world for local seed generation |
| `SHA256-0.0.106-0.0.24.txt` | Checksums for **all three** release payloads |
| `MHWilds-Archipelago-bazaar-on-0.0.106.zip` | Optional Bazar (292 rows, no hunt materials) |
| `MHWildsAP-lua-apclientpp-v0.6.5-ref-lua543-msvc-x64.zip` | Required compatible native bridge, with its own checksums and notices |

Players download the individual release files directly; no GitHub Actions artifact or development tools are needed. Keep the native bridge archive's notices and provenance. The source-build workflow also produces a wrapper ZIP for maintainers.

## Install on each PC

1. **Close Wilds completely.**
2. Back up your Wilds save using your existing trusted save-backup procedure. Do **not** delete `reframework/data`.
3. Install REFramework. Put a compatible `lua-apclientpp.dll` in the **game root**.
4. Extract `MHWilds-Archipelago-client-0.0.106.zip` directly into `MonsterHunterWilds/`, preserving the folder structure. Replace older MHWildsAP Lua files.
5. Check `MonsterHunterWilds/reframework/autorun/MHWildsAP.lua` and the `AP_REF/` and `AP_CLIENT/` subfolders.
6. If upgrading a **development/test installation**, remove **only project-owned** old `MHWildsAP_Step*.lua`, `MHWildsAP_*Scout.lua`, `MHWildsAP_Step16DevChecks.lua` debug autoruns and legacy guards. Do not remove unrelated mods or delete persistent `MHWildsAP_items.json` / `MHWildsAP_quest_checks.json` journals.
7. For an AP seed with `bazaar_items: off`, **do not** install any Bazar ZIP. For non-off, perform the optional Bazar instructions below **before game startup**.
8. Launch Wilds, open REFramework → **Monster Hunter Wilds Archipelago**, enter the room host, exact slot name and password, and connect. Both PCs must use **different slots in the same room**, not the same slot.

### In-game interface and troubleshooting

The compact Archipelago panel shows connection, quest progress, rarity caps, goal, active options, Mantle collection and actionable warnings. Expand **Tracker & Hints** for quest search, filters and hint requests. Expand **Diagnostics (support)** for technical counters, hook status, reconciliation and notification display tests; these details are not needed during normal play. Diagnostics are grouped by subsystem and do not enable or disable gameplay features. If reporting an issue, include the relevant expanded diagnostic section and `re2_framework_log.txt` from the game root. Redact room credentials and personal information before sharing logs publicly.

### Bazar installation (optional, boot-time static data)

**The production client ZIP alone cannot change the boot-time shop stock.** The current Wilds shop data is loaded before Lua autorun, so Bazar requires a matching generated static `ItemShopData.user.3` **before** starting Wilds. Match the `bazaar_items` mode in your YAML/seed:

- `off`: no Bazar ZIP; vanilla item shop.
- `on` (including old enabled modes): extract the single optional Bazar ZIP into the **game root**. It installs:
  `MonsterHunterWilds/natives/STM/GameDesign/Facility/ItemShopData.user.3`

Before installing, enable `LooseFileLoader_Enabled=true` in REFramework's `re2_fw_config.txt`. **Back up any existing file at this exact path.** Disable Shop Tweaks or another mod that overrides the same file. Replace the previous AP asset when migrating an enabled seed; remove only known AP assets when switching off.

Changing seed/mode requires changing the matching static asset **while the game is closed**. Connecting to an enabled seed saves the requested mode locally but does not install the production optional ZIP for you. If the shop remains vanilla, exit fully, verify that the ON ZIP was extracted to the game root and LooseFileLoader is enabled, then restart. Two pages instead of the expected 19 on a fully expanded shop warrants checking the runtime Bazaar diagnostics. To return to `off`, remove only the **known AP-generated** asset (never delete a conflicting unknown mod file). If the installed game data changes substantially from Wilds v1.041 / TDB81, treat these assets as **version-specific** and verify compatibility before using them.

## Install APWorld and host

Builds are generated **locally**, using matching `mhwilds-0.0.24.apworld` installed in your Archipelago custom world installation:

1. Install the `.apworld` with Archipelago's custom world installation procedure.
2. Generate a multiworld from your YAML. Changes to APWorld version or seed options require a **new seed**.
3. For online hosting, upload the generated Archipelago output to [archipelago.gg](https://archipelago.gg) and create a room.
4. Connect your Wilds clients to the resulting host/port, each using its own exact slot name.

Client-only Lua updates normally do not require a new seed when the APWorld/protocol remains compatible.

## Updating and reconnect safety

**Normal reconnect / client update:** keep both local journals under `reframework/data/`; Archipelago will replay received items, and the client deduplicates their indices. Do not perform a reset.

**New AP room reusing the exact same seed and slots:** the local journal key `seed::slot` cannot distinguish the two rooms. With Wilds **closed**, run `scripts/reset_ap_new_room_state.cmd` from the developer repository to preview the exact slot and game path, then use `-Apply` *only when intentionally starting that new room*. The tool backs up local AP item/check state; it does not clear Wilds save/inventory or server-side checked locations. Existing physical rewards may therefore be added again when a new room replays them.

**Uninstall:** remove only the project-owned `reframework/autorun/MHWildsAP.lua`, `AP_REF/core.lua`, and the modules listed in `release_manifest.json`. Remove persistent AP journals only if you explicitly intend to abandon that local history.

## Verify SHA-256

From the repository on Windows, with the three payloads and checksum manifest extracted into `dist/release/`:

```powershell
.\scripts\verify_release.cmd
```

Without a repository checkout, compare the SHA-256 of each file with the supplied manifest using PowerShell:

```powershell
Get-FileHash ".\MHWilds-Archipelago-client-0.0.106.zip" -Algorithm SHA256
Get-Content ".\SHA256-0.0.106-0.0.24.txt"
```

All three SHA-256 entries must match. **The optional Bazar ZIPs are not required to be installed; their hashes are included for integrity.**

## Known RC1 limitations and troubleshooting

- Main/story is never randomized. Challenge/type-7 is not an AP check. Arena may be separately checkable but is not randomized. Rotating temporary Event quests are not seedable.
- Rarity locks apply to weapons and five armor pieces; talismans remain unrestricted.
- `mantle_items` is **optional and OFF by default**: all four combat Mantles passed the 2026-12-17 RC1 solo unlock, activation and effect test (tester report).
- `streamlined_transitions` has been **retired and is inert even when set to true** in an old room. The release intentionally does not alter NPC escorts, travel, cinematic skips or hunt cameras. See [the research archive](TRANSITION_ARCHIVE.md).
- Bazar variant data is Wilds-version-sensitive; the old `everything` (676 rows) was checked extensively at runtime. The new ON (292 rows) was live-validated on PC1 on 2026-12-17, including legacy enabled seed, cold restart without DEV override, OFF/vanilla and purchases. PC2 clean production ZIP installation on 2026-12-18 also confirmed 292 rows / 19 pages, four items on the final page, and no restart required.
- A received item does **not** automatically increase that player's checked location count. `Tracker & Hints` shows server-authoritative per-slot checks and separately updates item progression.
- Incompatible APWorld/slot-data protocol triggers `INCOMPATIBLE_SEED`; do not attempt to bypass it or reset journals to hide a version mismatch.
- Missing `lua-apclientpp.dll`, disabled LooseFileLoader for a non-off Bazar, or an old test client can make a correct ZIP installation appear broken.

For a quick player guide, see [README](../README.md). For all supported options and technical boundaries, see [Development and reference](../DEVELOPMENT.md). Historical checks and the remaining optional test matrix are recorded in [VALIDATION_BASELINE](VALIDATION_BASELINE.md) and [RELEASE_CHECKLIST](RELEASE_CHECKLIST.md).
