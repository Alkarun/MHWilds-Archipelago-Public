# MHWilds Archipelago RC1 — candidate notes (NOT YET RELEASED)

**Proposed RC1 pair:** REFramework client `0.0.106` · APWorld `0.0.24` · slot-data protocol `14` · Archipelago `0.6.7+`.

**State:** This is a staged candidate on `release/rc1-client-0.0.106`, derived from Step 16. **Do not describe it as a stable release or a published tag.** Distribution artifacts are created by the GitHub Actions release preflight; the clean Windows production install and logical quest check passed on PC2 on 2026-12-18. The v0.0.106 client retires transition skip without changing APWorld or existing seeds.

## What is supported by live testing

- Hosted Archipelago room connection, per-slot quest checks and `ReceivedItems` replay with durable deduplication.
- Physical in-game items and currency via native Wilds calls: offline `Hunter Points Pack` granted **+1,000 points**, `Potions Pack` granted **+5 Mega Potions / +1 Max Potion**; all 10 prior indices replayed without duplicate application after reconnect on PC2 (2026-12-13).
- Weapon/armor progressive rarity gates (including smithy craft/equip and saved-set restrictions), with **unrestricted talismans**. Open-equipment-menu cap refresh observed; R8 talisman legal when loadout is otherwise legal.
- QuestRandomizer for eligible **Free→Free** and persistent **Event→Event**, including cross-map / unbounded donor rank and logical location identity. Host-authoritative guest sync and join-in-progress both passed historical two-PC testing on 2026-11-04.
- Tracker server-authoritative checked counts, quest categories, item progression and external hints; hosted external web/client Hint smoke was validated on 2026-09-20; PC2 tracker Q11/Q77/Q85 checked, 3/192.
- DeathLink carts/echo suppression historically tested; can be disabled per seed.
- Optional Bazaar ON/OFF: PC1 live validation on 2026-12-17 confirmed 292 rows / 19 pages, targeted hunt-material exclusions, vanilla OFF, legacy enabled seed without DEV override, restart persistence and successful purchases (user report). PC2 clean production ZIP installation on 2026-12-18 confirmed the same 292 rows / 19 pages and no restart required.
- Zenny-only smithy materials and rarity guard, live confirmed for a legal forge and forbidden over-cap forge.
- Optional combat Mantles (`mantle_items`, OFF by default): all four appeared on AP checks, activated and produced working effects in the 2026-12-17 RC1 solo test (tester report); historical logs confirm lock rejection and native activation.

- PC2 production smoke (2026-12-18): compatible hosted slot, Q105 played Q76 successfully, logical location 9500105 confirmed and Potions Pack sent to the other player (tester report); no pending checks or physical effects, R5/R3 progression and unrestricted R8 talisman visible in screenshots.

These are a mix of **historical live tests**, current `v0.0.106` runtime logs, screenshots and tester reports. See `docs/VALIDATION_BASELINE.md` for exactly which claims are current and which remain historical.

## Experimental / intentionally limited in RC1

- **`streamlined_transitions` — REMOVED FROM THE ACTIVE FEATURE SET:** this legacy option remains accepted for APWorld 0.0.24 seed compatibility but does **nothing** in the v0.0.106 client, even when true. No skip, fast-travel, hunt-camera or story-speed hooks are installed. Research archived; not a release blocker.
- **Bazaar:** old enabled modes migrate to ON; the matching optional static asset must be installed before startup. PC1 passed current ON/OFF tests; a one-off startup hang was not reproduced and its cause is unknown. Production ZIP smoke now passed on PC2.
- **Quest randomizer OFF, incompatibility quarantine, all YAML goal combinations and full fresh-save playthroughs** have not all been separately live smoke-tested on a clean current install.
- **Optional 0.0.106 two-PC regression** remains useful, but past normal-join and literal join-in-progress success are accepted as historic validation to avoid repeating an entire multiplayer matrix.

## Explicit non-features

- Main/story quest randomization; Challenge/type-7 Archipelago locations; rotating temporary online Event checks; vanilla story/area gates changed by AP; cross-save atomicity; **transition skip / automatic NPC escort acceleration**.

## Install and file inventory

Download the **single RC1 production artifact from the successful GitHub Actions run**, unzip that wrapper, then use:

1. `MHWilds-Archipelago-client-0.0.106.zip` — only 18 production Lua modules and documentation, no debug tools.
2. `mhwilds-0.0.24.apworld` — matching custom world.
3. `SHA256-0.0.106-0.0.24.txt` — integrity manifest covering the three payloads.
4. `MHWilds-Archipelago-bazaar-on-0.0.106.zip` — optional single ON asset, installed before game start when `bazaar_items` is not `off`.

External `REFramework` and `lua-apclientpp.dll` are required and **not bundled in the main client ZIP**. The separately prepared native bridge archive `MHWildsAP-lua-apclientpp-v0.6.5-ref-lua543-msvc-x64.zip` passed Windows loader, local AP and hosted connection/reconnect smoke; distribute only the tested binary with its licenses, provenance and SHA-256 after final review. Same-character Mantle seed isolation also passed by tester report (4/4 to 0/4; prior Mantles disappear). Source: [REFramework](https://github.com/praydog/REFramework) and [lua-apclientpp](https://github.com/black-sliver/lua-apclientpp). The optional Bazar binary is generated by this repository from a **Shop Tweaks v1.11 reference-derived item-ID catalog**, with AP-specific exclusions; **no original Shop Tweaks archive/binary is redistributed**. Its format is sensitive to Wilds native data updates. **Shop Tweaks credits:** LordGregory (Nexus *Created by*) and Synthlight (Nexus *Uploaded by*, published C# `ShopTweaks.cs`). Synthlight granted project-specific adaptation permission with attribution. The provenance and scope are recorded in [`THIRD_PARTY.md`](../THIRD_PARTY.md); private correspondence is not redistributed.

The archive contains `INSTALL_GUIDE.md`. Full source docs: `docs/INSTALL.md` and `THIRD_PARTY.md`.

## RC1 release gates before public publication

1. Candidate code/CI commit `8496492` passed 212 tests, Lua/PowerShell/Python checks and deterministic release/checksum preflight using Node.js 24. Final documentation commit must also pass CI.
2. **Passed 2026-12-18:** clean Windows production ZIP install with existing external dependencies, hosted connection and logical Q105 confirmed by tester report; no crash reported.
3. Mantles remain optional/OFF by default; all four positive paths passed the RC1 solo test. Transition skip has been **retired**, not deferred as a release test. No test/claim needed for it.
4. Final review of upstream references, notices and third-party redistribution restrictions.
5. Only then decide the target branch/merge and create a release tag. The present candidate is **not** a release/tag.

## Changes relative to old draft notes

The original notes were for client `0.0.38` / APWorld `0.0.14` / protocol `7`. They are obsolete: talismans are **now unrestricted**, QuestRandomizer Free/Event donors are **not** restricted by phase/stage/rank, and multiplayer sync has been historically validated.
