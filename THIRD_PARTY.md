# Third-party references

## MHRise-APWorld

Architectural reference: `HillbillyDroid/MHRise-APWorld`.

## Monster Hunter Wilds QuestRandomizer

Reference: `kmy0/QuestRandomizer`.

The project owner states that the QuestRandomizer author has granted permission to use/adapt the mod for this project.

Step 14 currently uses the upstream project as an implementation reference for Wilds-native quest-data handling. In particular, the read-only probe and dormant runtime bridge follow the upstream construction pattern for `app.cActiveQuestData`: create the managed object with REFramework simplified-object mode, invoke `.ctor(app.user_data.QuestData, System.Boolean)`, then retain the object for the required lifetime.

No upstream source file is copied verbatim into the Archipelago client. The Step 14 code is a project-specific implementation around Archipelago seed-owned Mission ID mappings, logical/runtime identity separation, durable AP checks and fail-safe vanilla fallback.

Before copying any additional upstream source directly, record the upstream URL, author, exact permission/license text, adapted files, and significant modifications here.


## Monster Hunter Wilds runtime research references

Research-only references used during Step 16:

- `nerdontheinternet/monster-hunter-wilds-mods` — confirms the live
  `app.mcActiveSkillController.startASkillEffectiveTimer` mantle boundary,
  `_CurrentSkillType`, `_ActiveSkills` and cooldown setters.
- `jwlei/radial_queue` — independently confirms
  `startASkillEffectiveTimer` plus the normal mantle removal boundaries.
- `kassent/mhwilds_data` and `Synthlight/RE-Editor` — confirm that live item
  metadata is reached through the `app.VariousDataManager` singleton.
- `dtlnor/MHWs-in-json` — confirms the current Wilds UserData relationships
  between VariousDataManagerSetting, FacilitySetting, ItemShopData and ItemData.

These are API/data-boundary research references only. No third-party source file
is copied into MHWildsAP; the Archipelago runtime remains an independent
implementation.

## External runtime dependencies and reference-derived data

- **REFramework**, by praydog and contributors: https://github.com/praydog/REFramework — external native mod framework. Install a game-compatible build separately; no framework DLL is packaged here.
- **lua-apclientpp**, by black-sliver and contributors: https://github.com/black-sliver/lua-apclientpp — MIT-licensed external bridge. No DLL is packaged in the main client ZIP. The separate RC1 native archive is a project-built v0.6.5 compatibility build, using REFramework's pinned Lua 5.4.3 sources, MSVC x64 /MT, OpenSSL 3.5.10 and zlib 1.4. Preserve the archive's original license files, SHA256, BUILD_INFO, SOURCE_PROVENANCE and MSVC project patch together with the binary.
  - Included dependency notices reviewed in the actual native artifact: lua-apclientpp, apclientpp, luaglue, wswrap, wsjs, Lua and nlohmann/json (MIT); Asio (Boost Software License 1.0); Valijson (BSD-style terms in its original notice); OpenSSL (Apache 2.0); zlib (zlib license). The original texts govern; this summary is not a replacement for them.
  - The native source/build recipe is in [the workflow](.github/workflows/build-lua-apclientpp-reframework.yml). The archive records the original staging build commit, upstream pins and toolchain versions. A history-free source export does not preserve that staging commit, but retains the build recipe. The generic upstream download is not the validated RC1 binary.
  - The project MIT license does not relicense these dependencies. No claim is made that every transitive source/header notice has undergone an independent legal audit.
- **Shop Tweaks – All Items in the Shop** ([Nexus Mods #30](https://www.nexusmods.com/monsterhunterwilds/mods/30), v1.11). Nexus lists **LordGregory** under *Created by* and **Synthlight** under *Uploaded by*. Synthlight publishes and maintains the [C# `ShopTweaks.cs` source](https://github.com/Synthlight/RE-Editor/blob/master/RE-Editor/Mods/MHWS/ShopTweaks.cs) in `Synthlight/RE-Editor`. Our `scripts/data/bazaar_shop_catalog.json` is a Shop Tweaks v1.11 **reference-derived item-ID catalog**; `scripts/generate_bazaar_shop.py` applies AP-specific exclusions and independently serializes native `ItemShopData.user.3` assets. We do **not** redistribute the original Nexus Shop Tweaks ZIP or copy an upstream compiled shop file into the release.
  - **Permission (2026-12-16):** Synthlight granted project-specific permission to adapt his linked Shop Tweaks implementation with attribution. The original permission correspondence is retained privately; it is not redistributed.
  - **Scope/attribution:** record this as **direct project-specific permission from Synthlight to adapt his linked Shop Tweaks implementation**, with credit to **both Synthlight and LordGregory** in release notices. Nexus still attributes original creation to LordGregory; the message does **not independently establish Synthlight's ownership of any third-party-exclusive assets**, nor authorize rehosting the original Nexus download, selling assets, or redistributing unrelated RE-Editor files. GitHub does not display a repository license for `Synthlight/RE-Editor`; do not infer one from this permission.
  - This is a permission record, **not an endorsement claim**. The RC1 Bazaar remains an independent Python generator that writes version-sensitive Wilds native files and does not bundle RE-Editor or Shop Tweaks binaries.

These are links/attributions, not statements of endorsement. Before final public release, archive the exact permission evidence for any adapted QuestRandomizer code if source-level copying is introduced; no upstream code file is currently included in the production manifest.

- RC1 Bazaar fixed-ID name cross-reference: [kassent/mhwilds_data](https://github.com/kassent/mhwilds_data/blob/master/items.json). Used to classify the existing reference IDs; no source dump is bundled.
