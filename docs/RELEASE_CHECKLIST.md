# Release validation checklist

**Release scope 2026-12-16:** transition skip is retired and not a blocker. Client **v0.0.106** / APWorld **0.0.24**, protocol **14**; require separate REFramework + lua-apclientpp.dll. The clean production ZIP installation and room/quest smoke passed on PC2 on 2026-12-18; final distribution review and tag remain.

**Before repeating any manual check:** consult [`VALIDATION_BASELINE.md`](VALIDATION_BASELINE.md) for historical live passes, the 2026-12-13 PC2 findings, the current green CI and the minimal remaining regression run. Old unchecked boxes are not proof that a feature has never been live validated. This is the exhaustive release breadth list, not the next-session test script.

**2026-12-13 latest evidence:** see [`VALIDATION_BASELINE.md`](VALIDATION_BASELINE.md) for PC2's 3/192 Tracker, Q77→114 `CHECK_CONFIRMED`, the **successful offline physical Hunter Points/Potions delivery**, **ten replay indices suppressed** on reconnect, **Tracker R5/R3 refresh confirmed**, PC1 R8 talisman and progressive menu refresh. PC1's last supplied runtime logs showed v0.0.104 versus PC2 v0.0.105; verify current PC1 before final two-PC test. Historical live passes do not need repeated testing.

Use this checklist before tagging the first public release candidate.

Automated local preflight:

```powershell
.\scripts\test_step15.cmd
```

This installs the current production client, builds the APWorld, runs the release contract suite twice where relevant, rebuilds release artifacts deterministically and verifies their SHA-256 manifest. Live network/gameplay items below still require manual runtime validation.

## Build / packaging

- [x] `python scripts/build_apworld.py` deterministic output verified by candidate CI.
- [x] `python scripts/build_release.py` succeeds in candidate CI.
- [x] Client archive production manifest contract passed in CI.
- [x] No debug tools, research probes, test YAMLs or legacy equipment guards packaged (CI contracts).
- [ ] `mhwilds.apworld` installs and generates a seed with the documented options.
- [x] PC2 production UI: client 0.0.106 / APWorld 0.0.24 / protocol 14, compatible.

## Compatibility / error hardening

- [x] Client checks APWorld version before exposing slot_data to gameplay modules.
- [x] Client checks slot-data protocol version.
- [x] Incompatible seed enters `INCOMPATIBLE_SEED` quarantine.
- [x] ReceivedItems are ignored while quarantined.
- [ ] Runtime smoke test against one intentionally incompatible old seed/room.

## Core networking

- [x] Connect to localhost room with rebuilt RC1 native bridge; DEV check/reward and reconnect smoke passed (2026-12-18).
- [x] Disconnect/reconnect without losing received-item/check state.
- [x] Connect to a real `archipelago.gg:<port>` hosted room.
- [x] External Archipelago Hint is displayed in Wilds.
- [x] ItemSend feed is displayed.

## Goals / generation

- [ ] Fresh Low Rank goal seed reaches configured Low goal.
- [ ] Fresh High Rank goal seed reaches Q686 goal.
- [ ] Main-only generation works.
- [ ] Free Quest checks ON works.
- [ ] Event checks ON works with the 60 normal Event quests only.
- [x] Challenge/type-7 is not an AP check option; both persistent and scheduled Challenges remain runtime-only.
- [ ] Arena checks ON works.
- [ ] Combined all-categories generation has expected catalog counts.

## Equipment progression

- [x] Weapon rarity lock blocks forbidden equip confirmation.
- [x] Armor rarity lock blocks forbidden equip confirmation.
- [x] Talisman R8 equips freely and is excluded from equipment violations (PC1 2026-12-13: status OK with R3/R2-legal gear). Guest **quest joining with R8** remains a separate unverified integration case.
- [ ] Custom lock overlay remains visible in full-screen equipment menus.
- [ ] Quest acceptance rejects a forbidden normal loadout.
- [ ] Challenge mission type 7 remains equipment-exempt.
- [ ] Arena mission type 8 remains equipment-exempt.
- [x] Main/story quest starts ignore the AP equipment rarity gate and no longer retry/spam.
- [x] Saved equipment-set apply remains blocked while connected.
- [ ] Disconnected vanilla equipment behavior is untouched.

## Physical rewards

- [ ] Zenny Pack.
- [x] Potions Pack (PC2 2026-12-13: Mega Potions 30→35, Max Potion 0→1, completed native reward journal).
- [x] Trap Pack (PC1 2026-12-13: four native reward components applied, completed).
- [x] Sphere+ Pack (PC2 2026-12-13: Armor Sphere+ 0→3, completed native reward journal).
- [x] Buff Pack at any rank.
- [x] Heavy Sphere Pack at any rank.
- [ ] Meal Voucher Pack.
- [x] Hunter Points Pack (PC2 2026-12-13: 1,160→2,160 via native points API; item effect complete).
- [x] Restart confirms physical reward persistence without duplicate gain (PC2 2026-12-13 22:00: indices 0–9 all duplicates; user reports points not granted twice).
- [x] Reconnect does not duplicate completed logical or physical rewards (PC1 replay indices 0–3; PC2 replay indices 0–9 on 22:00 restart, all `ITEM_DUPLICATE`; physical Hunter Points/Potions not re-applied).

## Tracker / hints

- [ ] Remaining / Checked / Hinted / All filters (Checked demonstrated by PC2 screenshot; remaining filter modes not tested visually).
- [ ] Category filters, search and sort.
- [x] Server-authoritative checked counts (PC2 screenshot: 3/192, Q11 + Q77 + Q85; Q77 directly confirmed in log).
- [ ] In-game `LocationScouts(..., 2)` hint request.
- [x] Web/client-created PrintJSON Hint appears in Wilds.
- [x] Hints never perform `LocationChecks`.

## QuestRandomizer OFF

- [ ] Free quests launch vanilla.
- [ ] Logical check identity remains normal.
- [ ] No randomizer substitution logs.

## QuestRandomizer ON — unified experimental contract

- [x] One YAML option controls all randomization.
- [x] Free origins only use Free donors.
- [x] Normal Event origins only use normal Event donors.
- [x] Challenge and Arena quests are excluded from randomization.
- [x] Main/story is excluded.
- [x] Donor rank/phase is unbounded.
- [x] Cross-map donors are generated when available.
- [x] Runtime smoke test one Free cross-map donor.
- [x] Runtime smoke test randomized normal Event 418 -> donor 420; SUCCESS checked logical 418.
- [x] SUCCESS checks the logical/original location, not the donor.
- [x] ABORT performs no LocationCheck.
- [ ] FAIL performs no LocationCheck.
- [x] Reconnect/restart preserves the seed-owned mapping.
- [ ] Invalid donor contract falls back to vanilla instead of blocking play.

## DeathLink

- [x] Local hunter cart sends one DeathLink.
- [x] Incoming DeathLink forces one real hunter cart.
- [x] Remote-induced cart does not echo another DeathLink.
- [x] Self-bounce is ignored.
- [x] Live two-client multiplayer send/receive test passed.
- [ ] Explicit live quest-failure-without-cart send test.

Hosted-room and multiplayer procedure: `docs/NETWORK_SMOKE_TEST.md`.

## Wilds multiplayer validation

Multiplayer randomizer release checks:

- [x] Host starts a randomized quest.
- [x] Guest joins/accepts and sees the host runtime donor without rerandomizing it.
- [x] Host SUCCESS produces the host logical location check.
- [x] Synced guest SUCCESS checks the host logical quest in the guest AP slot exactly once when that location exists.
- [x] Bounce request/resend/bind/ACK logical-ID synchronization is implemented and exercised in normal shared starts.
- [x] Literal join-in-progress smoke: host Q85->83 already in field, guest joined later and both slots checked Q85 (2026-11-04).
- [x] Disconnect/reconnect during a multiplayer quest preserved logical/runtime identity in the earlier two-PC test.
- [ ] Investigate if a fresh first-join loading failure (cQuestLeaveInLoading) recurs after using vanilla/unrestricted talismans; do not attribute it to Mantles without new evidence.
- [ ] Live check: P2 with talisman R7 and legal weapon/armor can join without a quest/equipment error.

## Mantles

- [x] Generate with `mantle_items: true` (2026-12-17 solo test).
- [ ] Rocksteady/Mending appear as AP items in Low Rank.
- [ ] Evasion/Corrupted also appear in High Rank.
- [x] Historical AP-locked Evasion use rejection (2026-09-23) and Rocksteady equip rejection (2026-10-02); exact current-build full matrix not repeated.
- [x] Historical AP-owned Corrupted and Evasion unlock/native activation (2026-09-29/30, non-exempt). RC1 solo test on 2026-12-17: all four combat Mantles appear on AP checks, activate and have working effects (tester report).
- [x] Same character, new HR seed with `mantle_items: true`: prior 4/4 becomes 0/4 and previous combat Mantles disappear from availability (2026-12-18 tester report; no separate activation attempt claimed).
- [ ] Ghillie remains vanilla.
- [ ] Main/Challenge/Arena fixed-loadout contexts remain exempt.

## Bazaar

- [x] `bazaar_items: on`: PC1 2026-12-17 boot-loaded 292/292 asset; 19 pages, ore/sphere/consumables available and targeted hunt materials excluded.
- [x] Legacy enabled seed connects using new ON asset without regeneration (PC1, no DEV override, 2026-12-17).
- [x] PC2 production ZIP ON: 292 rows / 19 pages, four entries on last page, no restart required (2026-12-18 screenshots). Historical 676-row validation retained separately.
- [ ] Blacklisted special ammo/coatings/pods/eggs are not added.
- [x] `bazaar_items: off` leaves the vanilla shop unchanged (PC1, 2026-12-17).
- [x] Missing ON asset leaves the vanilla shop available (PC1); corrupt/changed foreign UserData is not separately live-validated.
- [x] Purchases of several items including a ticket succeeded (PC1 user report, 2026-12-17).

## Challenge/type-7 checks

- [ ] Generate a fresh 0.0.24 seed and confirm no `challenge_quest_checks` option exists.
- [ ] Tracker/DataPackage contain no Challenge/type-7 locations.
- [ ] Clearing a permanent Challenge quest sends no AP check.
- [ ] A schedule-driven/temporary Challenge quest sends no AP check.

## Zenny-only Smithy

- [ ] Generate with `zenny_only_crafting: true`.
- [ ] Legal weapon/armor/talisman recipes require 0 materials but still charge normal Zenny (user confirms Zenny-only forge works; logs show material rows patched; not all three recipe classes/price changes independently measured).
- [ ] Vanilla story/recipe visibility gates are unchanged.
- [x] AP rarity guard blocks an above-cap forge (PC2 2026-12-13: R2 weapon blocked against R1 cap). Upgrade variant remains covered by earlier tests.
- [ ] Disconnect/script reset restores original material quantities.
- [ ] Inspect Smithy scout output for a safe row-disabled/greyed visual boundary; functional blocking must not depend on it.

## Retired transition skip (not a release gate)

- [x] User decision on 2026-12-16: **stop all transition skip/escort speed experiments** for this release.
- [x] Archive research, failed approaches, native types, and old source in [`TRANSITION_ARCHIVE.md`](TRANSITION_ARCHIVE.md).
- [x] Retain legacy APWorld/YAML key for seed compatibility, default OFF, but **ignore it at runtime regardless of value**.
- [x] Replace production Lua module with a no-op (no `sdk.hook`, no story/quest writes), and verify an update overwrites the old v0.0.105 script.
- [ ] Verify on the new client version that vanilla scripted transitions remain unchanged and no Transition Lab autorun files are installed. **This is a simple clean-install check, not a replay of forced tutorial scenes.**

## Archipelago notification identity

- [ ] Titled AP notice renders `[AP]` with the native `TXT_Accent` color, not literal markup.
- [ ] Normal AP info/network text renders through the titled native log with the same colored `[AP]` identity.
- [ ] If the titled native route fails, fallback text is a plain `[AP]` system log without literal markup.
- [ ] AP refusal/error overlay keeps its distinct accent and remains visible in menus.
- [ ] Native physical item pickup notifications still behave normally.

## Final release

- [x] Node.js 24 migration candidate `8496492` passed 212 tests and release preflight (run 50140745162). Rerun after final documentation commit.
- [x] PC2 clean production ZIP install, room connection and Q105→Q76 SUCCESS, logical check 9500105 confirmed per tester report (2026-12-18); see validation baseline.
- [x] README and INSTALL match the three payloads and checksum manifest.
- [ ] THIRD_PARTY attribution reviewed.
- [x] Known limitations explicitly documented; historical tests remain distinguished from current RC1 smoke.
- [x] SHA-256 file generated and verified in candidate CI; regenerate on final release commit.
- [x] Compact player UI accepted by the maintainer after in-game visual review; CI run 50342850059 on `168d263` passed 213 tests and release preflight. This is a UI smoke, not a new complete gameplay regression.
- [x] Source export privacy scanner passed (144 files from `a407638`, no Git history). Regenerate from the final commit, then review the public snapshot and metadata before publication.
- [x] AI disclosure prepared in README and public release notes; pin it in the community game thread when publishing.
- [x] Rebuilt compatible native bridge: Windows loader, local AP and hosted-room connection/reconnect smoke passed; installed SHA-256 confirmed. See validation baseline.
- [x] Downloaded and inspected exact validated native ZIP: CRC passes, embedded DLL SHA-256 matches installed test binary, source pins/build patch and original dependency notice files present; no claim of independent exhaustive legal audit.
- [ ] Publish that exact native archive with all accompanying files.
- [ ] Release/tag created only after final distribution review, public dependency availability and final CI.
