# Validation baseline — do not repeat already validated tests

## 2026-12-18 — Rebuilt native bridge and Mantle seed isolation

- Native workflow run 50350028128 at `167f165`: successful MSVC x64 build of lua-apclientpp v0.6.5 with pinned REFramework Lua 5.4.3, OpenSSL 3.5.10 and zlib 1.4, static runtime. Dependency notice collection and Windows loader smoke passed. The separate artifact includes BUILD_INFO, SOURCE_PROVENANCE, a build patch, SHA256 and upstream license notices. Final redistribution review and publication remain separate.
- Installed DLL SHA-256 confirmed by maintainer: `e9757e78f618a95ef5caae5f47dc89f6ec95a7bcee6a30ab9788c2f5cf2861ba`. Size 6,331,904 bytes. Original DLL backed up before replacement.
- Local live smoke: game startup, slot connection, seven DEV checks, seven received packs, 18 physical components applied, 25 notifications, no pending checks or rewards, reconnect and 11 replay indices deduplicated. This is a network/reward smoke using DEV checks, not a new complete quest regression.
- Hosted live smoke: successful socket and compatible slot connections to archipelago.gg, disconnect/reconnect, retained item history and Mantle synchronization. This validates hosted connection; no claim of an independently inspected TLS certificate handshake or fresh remote quest completion.
- Mantle isolation: maintainer reports that the same character showed 4/4 in the previously rewarded seed and 0/4 in a genuinely new HR seed with Mantle items enabled; the old Mantles disappeared from availability. This is a tester report of seed isolation and equipment visibility, not a new direct activation attempt or complete exempt-context matrix. AP ownership is seed + slot scoped; native ItemFound flags are deliberately not erased from saves.
- No Lua gameplay or APWorld changes were required for this validation. New native binary is the release candidate dependency; do not substitute the generic upstream binary without validation.

## 2026-12-18 — Compact RC1 player UI

Maintainer reports the new REFramework Archipelago panel is visually clearer and more accessible in game. This is a direct visual acceptance report; no new UI screenshot or complete gameplay rerun was supplied. Diagnostics remain grouped and collapsible; the gameplay hooks continue independently. Candidate `168d263` passed 213 tests, 27 Lua syntax checks and deterministic release preflight (run 50342850059). Public-source snapshot scanner passed with 144 files from `a407638`; regenerate after final documentation updates and review before publishing.

## 2026-12-18 — PC2 RC1 production installation and quest smoke PASSED

- Tester report and five supplied screenshots: old AP components cleaned, saves and journals backed up; production client 0.0.106 and optional ON ZIP installed with existing REFramework and lua-apclientpp.dll; LooseFileLoader enabled. No crash or blocked menu reported. UI confirms DLL loaded, SLOT_CONNECTED, compatibility OK, APWorld 0.0.24, protocol 14.
- A deliberately different server history for a reused seed triggered POSSIBLE NEW AP ROOM. Tester backed up and reset local journals and received all 10 server items. UI shows last index 9, R5 weapon/R3 armor, R8 unrestricted talisman, six applied reward components, zero pending effects. This is intentional new-room replay, not proof of duplicate suppression on a normal reconnect; historical normal reconnect evidence remains separate. Reset can reapply physical rewards to an existing Wilds save.
- Production Bazaar: screenshots confirm 292 static rows, 19 pages, four last-page entries, no restart required; 266 additions, no preload/buy-mode failures. Zenny-only active, 2374 recipe rows / 7465 slots patched. Transitions disabled. Native notifications show 17 emitted / 0 failures.
- Q105 accepted/started as Q76, SUCCESS; victory screenshot 2:13.54 and UI shows zero pending AP checks, one ItemSend. Tester report confirms logical location 9500105 server acknowledgment and Potions Pack sent Player2 to Player1. No fresh raw REFramework log was supplied; the exact server ACK and item recipient are report-based, not independently log-verified. No new full multiplayer guest regression claimed.
- Node.js 24 migration CI run 50140745162 at `8496492`: 212 tests passed, 27 Lua syntax checks, release preflight PASS; prior Node.js 20 warning absent. Runtime/APWorld unchanged since production ZIP test candidate. This closes the planned clean-install gate; final documentation rebuild, distribution/visibility and release tag remain. Do not publish private room details or player logs.

## 2026-12-17 — RC1 solo Mantle validation

Tester confirms a new solo world with all four combat Mantles (Rocksteady, Mending, Evasion, Corrupted) appearing on AP checks, activating and providing working effects. Positive-path validation complete by direct tester report; no new runtime log reviewed. This does not independently establish a fresh full locked/exempt/multiplayer matrix. No repeat required for RC1; optional/OFF by default. Historical evidence below remains valid.

## 2026-12-17 — Historical Mantle evidence recovered during RC1 review

The December statement that positive Mantle activation was unproven applied to the then-current test seed, not all past testing. Recovered project logs establish:

- `re2_framework_log(20260929-084123).txt`, 10:30:23, lines 4756–4758: Corrupted Mantle AP=true, ItemFound false→true, row story flag 620→-1, native cache rebuilt. At 10:34:46, lines 5590–5596: local, armed=true, exempt=false, held=true, native effective timer and skill 4 active=true.
- `re2_framework_log(20260930-114312).txt`, 13:28:50, line 4702: Evasion AP=true, row 619→-1 verified. At 13:35:23, lines 5871–5875: local, armed=true, exempt=false, held=true, native skill 3 active=true.
- `re2_framework_log(20260923-095039).txt`: AP-locked Evasion use rejected; `re2_framework_logp2.txt` 2026-10-02 19:04:39, line 6052: Rocksteady equip rejected. The later October 2 commit `16d9a12` changed equip selection isolation, not the native activation gate.
- These are historical positive activation tests of AP-owned Mantles, not proof of all four fresh AP receipt paths or all effects on v0.0.106. Mantles remain optional/OFF by default, not an entirely unvalidated experimental system. No new gameplay change or repeated full matrix is required solely because December logs showed locked Mantles.


## 2026-12-17 — RC1 Bazaar PC1 validation and candidate CI

- Candidate code commit `2e760be`, client 0.0.106 / APWorld 0.0.24 / protocol 14: [CI run 50111989523](https://github.com/Alkarun/MHWilds-Archipelago/actions/runs/50111989523) passed 212 regression tests, PowerShell/Python/Lua syntax and deterministic release/checksum preflight. Production artifact contains the client, APWorld, optional ON ZIP and checksum manifest. Test packs are separate, not public production payloads.
- PC1 local dev updater generated 292 rows, 8308 bytes, SHA256 `3b45b5b7106e362fa6fdeb11c0afe8bd8360a6035c7fe362912ea3852554a5d4`. ON displayed 19 pages; OFF returned to vanilla; legacy enabled seed persisted mode ON without DEV override.
- PC1 REFramework log 18:42–18:43: `BAZAAR_STATIC_SHOP_DETECTED rows=292 expected_rows=292`; `BAZAAR_CONFIG mode=on seed_mode=on startup=on dev_override=false static=true static_rows=292 expected_rows=292 static_mismatch=false restart_required=false preload_missed=false`; `BAZAAR_MENU81_STATE rows=292 patched=true static=true`. User confirmed 19 pages and successful purchases of a ticket and other items (purchase evidence is user report, not a transaction log). A prior vanilla-only launch and a one-off startup hang did not recur; exact hang cause not established.
- No new Bazaar code changes needed based on these results. PC2 676-row evidence is historical. PC1 used the dev updater, **not** a clean production ZIP. The planned clean production ZIP gate subsequently passed on PC2 on 2026-12-18 (see above); keep journals intact on normal reconnect. Mantle unlock/activation has historical live evidence (see correction below), and transition skip remains retired.


## 2026-12-16 — Transition skip RETIRED for Archipelago release

**User decision:** stop transition-skip experiments entirely, preserve the findings for later, and prioritize the **Archipelago release**. This supersedes historical experiment "next test" instructions below; those are now **ARCHIVED, NOT TODO**.

- Client v0.0.106 ships a **no-op** `AP_CLIENT/StreamlinedTransitions.lua`; all skip/ride-speed/camera/travel hooks disabled, regardless of `streamlined_transitions` legacy seed flag. APWorld v0.0.24/protocol 14 left unchanged to preserve generated-seed and `seed::slot` journal compatibility.
- Original active implementation preserved at `research/transition_skip_2026_12_16/StreamlinedTransitions_legacy.lua`, plus `docs/TRANSITION_ARCHIVE.md` and all unbundled experimental debug tools. No user-uploaded binary logs have been committed; the observations below, commit history and PR discussion preserve the technical evidence.
- **No new transition speed experiment should block publication.** Continue with RC1 production packaging, SHA-256 integrity, external REFramework/lua-apclientpp installation, one clean Windows smoke, then release review.

## 2026-12-16 10:29 — V3 run confirms no effective speed change; V4 fixes wrong trigger

User supplied `MHWildsAP_TransitionLab_20261216-102955.zip` after the **post-Quematrice NPC movement** and the **Plains→Forest story passage**. Five *actual* Story Rails v3 button presses were recorded:

| Arm / run | Wall-clock (Europe/Paris) | Reason ended | Actual speed overrides |
| --- | --- | --- | --- |
| 1 — NPC | 10:23:31–10:23:51 | replaced by run 2 | 0 |
| 2 — Seikret | 10:23:51–10:24:02 | replaced by run 3 | 0 |
| 3 — BOTH | 10:24:02–10:24:32 | 30s timeout | 0 |
| 4 — NPC | 10:27:23–10:27:53 | 30s timeout | 0 |
| 5 — BOTH | 10:27:54–10:28:24 | 30s timeout | 0 |

- V3 resolved two enum override *hooks* (`available.porter=true`, `available.npc=true`) and correctly decoded legal SPEED_LV names: Porter `DASH=4`, `TOP=5`, `MAX=6`; NPC `DASH=4`, `TOP=5`, `MAX=6`. But the user saw **no improvement**, consistent with counters **`porter_changed=0`, `npc_changed=0`**. The `porter_calls=2,809,823` are broad idle/global getter interceptions, **not** 2.8 million story movement updates. The NPC evaluator `applyParam` was never called in this session (`npc_calls=0`).
- Root cause of A/B gating **not the multiplier**: V3 waited on `app.PlayerCommonAction.cPorterRideNPCGeneral.doUpdate` (`ride_frames=0`). Meanwhile the Inspector recorded **678** calls to `app.PlayerCommonSubAction.cPorterRideNPCGeneral.doUpdate` and **513** to `app.PlayerCommonAction.cPorterRideStart.doUpdate`. The latter is a mounting/transition action and is NOT sufficient proof of a forced NPC escort; the real SubAction is the safer A trigger.
- Temporal mismatch: observed `cPlayerCommonSubAction...doUpdate` **10:21:07–10:21:45**, before user started tests at 10:23:31, and again **10:28:45–10:28:47**, after the final 30-second test expired at 10:28:24. `cPorterRideStart.doUpdate` occurred around **10:27:14–10:27:20**, just before user armed run 4. Thus **zero overrides** is explained by wrong native action AND manual windows missing live controller activity.
- `TransitionLab` v2 remained in observation mode (`run_index=0`). Scout saw story Demo IDs 6, 8, 9, 10 and normal `DEMO_SKIP_END` but nothing proving an actual forced game-scene skip. The movement Inspector still cannot resolve world coordinates from `cPlayerManageInfo`; no speed-in-meters-per-second measurements are available.
- User's local **production** runtime (loaded before the experimental files) still logged `STORY_RIDE_SPEED_HOOKS installed=3 multiplier=6.0`, i.e. *an earlier client source than the latest branch's type guard*. No `SLOT_CONNECTED` occurred in this session, so it wasn't actively changing story rides. The branch now safely rejects the enum/float mismatch; avoid turning on outdated runtime transitions on this local install.

**V4 intervention committed:** Replace fixed 30-second immediate UI start with **ARM A/B up to 240s, triggered by an actual observed native SubAction/PNJ evaluator call**, then run the experiment for 30 seconds; default OFF. A triggers on `app.PlayerCommonSubAction.cPorterRideNPCGeneral.doUpdate` (confirmed live), never on generic mounting action; B waits for `cCheckStoryMoveSpeed_Param.applyParam` (0 calls in this log). Porter's enum override is constrained to DASH only if the original level is lower; B tries `TOP` (since earlier post-Chatacabra observer showed `_SpeedLv=4`, i.e. already DASH). No forced story trigger, teleport, quest/save write, or claim of improved speed. **Not validated live yet**. Don't repeat this exact chronology unless naturally available on a repeat-run character.


## 2026-12-16 — Two complete early-story captures (user labeled temporal order)

User supplied **two ZIPs** (all clock times below are **Europe/Paris**, converted from the inspector's Unix timestamps): `01 tutorial` and `02 post chatacabra`; each contains the complete TransitionLab v2 JSON, Inspector v2 JSON, Scout JSON and REFramework log. These are separate game sessions; **do not** merge their relative Scout `time` values into a continuous timeline.

**01 — Tutorial, Balahara chase / forced Seikret ride:**
- `cPorterRideNPCGeneral.doUpdate`: **2,243 calls**, observed **09:23:34–09:24:10** in 19 retained samples (~37 seconds of that action at 60 FPS; method count does not equal total story duration).
- `cPorterRideStart.doUpdate`: **201 calls** around **09:26:41–09:26:51**; `_NavigateMotionType=2`, `_Phase=1/2`, `_SaddleConstTime≈0.35`. Inspector saw concrete `_AcNav:app.PlayerCommonActionComponent.acNavigate`.
- Scout captured the surrounding Demo starts (IDs 2060,1,2,10003,10005,10006,10004,101,10002,3) and `cAutoMoveReaction`/ride start transitions. None of these should be force-skipped by generic `DemoMediator.requestSkip`.
- Inspector player manager exists, but `getMasterPlayer()` returns `app.cPlayerManageInfo`, **not** a GameObject. 0/167 snapshots contain coordinates because its `get_Transform`/GameObject calls do not resolve. This is a separate position-measurement bug.

**02 — After Chatacabra, companion escort / honey / Kunafa:**
- `cPorterRideStart.doUpdate`: **943 calls** (Inspector's method samples spread **09:29:12–09:42:15**, not necessarily continuous riding). It exposes `_AcNav` and `_NavigateMotionType=2`.
- `app.NpcGoaTreeEvaluators.cCheckStoryMoveSpeed_Param.applyParam(goatree.cEvaluator)`: **6 calls**, a sampled `_SpeedLv=4` at **09:43:45**. This verifies a speed-level parameter is *evaluated* but does **not** prove which NPC moves or that changing the field speeds the escort.
- Scout shows `cPorterRideStart` doEnter/doExit and `cAutoMoveReaction` across the segment. Demo IDs 2060,4,5,100,2030 start as the story progresses; some normal `DEMO_SKIP_END` events occur independently of the Lab.
- Inspector again reports 0 world positions; the `app.cPlayerManageInfo` object is an info wrapper, not itself the transform. `cPlayerManageControl._PlayerObject:via.GameObject` is a possible future position source but does not prove availability on this build.

**Shared exact native TDB findings:**
- All V2 speed float hook groups remain `action=0 navigation=0 npc=0`; both ZIPs show **no Lab run** (`run_index=0`) and so are **clean observational baselines**.
- `cPorterRideWalk/Run/Dash.get_DefinedActionSpeed()` returns **`app.PorterDef.SPEED_LV` (an enum)**, not `System.Single`. The previous production `×6` float/posthook is **type-incorrect and unsafe** if enabled by AP slot_data. Fixed in `StreamlinedTransitions.lua`: reject wrong return type, never arm story speed boost, report unavailable until enum-safe gameplay evidence is obtained. Current production RC1 remains **experimental and OFF by default**.
- `app.NpcDef.SPEED_LV_Fixed` contains named `WALK/RUN/DASH/TOP`; `acNavigate` has `_NavigateTime`, `_NavigationTimeLimit`, `_MotionType`, `setupDashMotion`, `setupRunMotion`, and `beginNavigate` overloads. These are possible safe **action parameters**, not an authorized story-flow skip.

**New strictly experimental opt-in A/B test:** `MHWildsAP_Step16StoryRailsLab.lua` probes proper `SPEED_LV` enum override to `DASH` during observed `cPorterRideNPCGeneral.doUpdate` and scoped `cCheckStoryMoveSpeed_Param._SpeedLv` override **only during evaluator method invocation**, restoring original field in posthook. Both OFF by default, 30s max, separate from AP production, no scene/mission flag writes. **Not validated live yet**. It may have zero effect if those method calls don't overlap the chosen 30s, or if game has a dialogue/goal event waiting rule. See `docs/TRANSITION_LAB.md`. This is a controlled measurement, not a released skip feature.

**Desired behavior from user:** leave an ordinary *first playthrough* untouched; allow deliberate smoother/shorter **repeat-character / challenge / Archipelago** story onboarding. Prefer explicit `streamlined_transitions` seed toggle **OFF by default**, plus opt-in standalone diagnostics, not automatic detection by character age or AP slot resets. No forced `isActionEnd`, goal reached, teleport, fast-forward of arbitrary story Demo IDs or flag mutation without proving trigger safety.

## 2026-12-15 — Transition Lab v1 live findings, v2 inspector prepared

Two successive PC1 solo/story REFramework sessions were supplied with `MHWildsAP_step16_transition_lab.json`, `MHWildsAP_step16_transition_scout.json` and `re2_framework_log.txt` (first session starts **17:24:58**, second **18:06:06**). No need to re-test the same v1 speed buttons:

- **Both sessions**: `eligible.action=0`, `eligible.navigation=0`, `eligible.npc=0`. The first ran **11 mode selections**, the second **3**. Each actual speed mode reports **`modified=0`**. The previously advertised ×2 action/navigation/NPC multipliers were never applied, so visual speed is unmeasured, not empirically disproven. In the first session, action and combined timed out after 30s with zero modifications. Some other modes were switched off after 0–16s. The second session again has 0 effective override hooks.
- **Both sessions**: `eligible.safe_demo=8` and `eligible.fast_travel=4` identify installed/resolved hook boundaries, not successful skips. No `SAFE_DEMO_SKIP_REQUEST` or `FAST_TRAVEL_SKIP_REQUEST` was recorded. First session's `safe_demo` was selected for ~1s. The scout saw normal story Demo IDs 1/2/5/9/10/100 and recurring `DEMO_SKIP_END` events, but cannot attribute those to the lab.
- First `transition_scout` recorded **23 STORY_RIDE_CALL**, **14 DEMO_START**, **5 DEMO_SKIP_END**; the second includes actual `cPorterRideNPCGeneral`, `cAutoMoveReaction`, `cPorterRideStart` calls around story riding. The 2026-12-15 live TDB exposes `cNaviMove._AcNav:app.PlayerCommonActionComponent.acNavigate`, `_GoalPos`, `_TurnSpeed` and `cCheckStoryMoveSpeed_Param._SpeedLv:app.NpcDef.SPEED_LV_Fixed`. These are **potential control layers**; `_TurnSpeed` is not proven forward speed, `_SpeedLv` is an enum, and no field modification is justified yet.
- **Both sessions**: `hook_stats=null`; **all** stored movement snapshots lacked `position`, `speed_mps`, `mission_id`, and `porter_riding`. The original tool was incapable of quantitative movement-speed comparison; its sample ring overwrote early runs. This is a measurement/tooling defect, now explicitly diagnosed.
- The first REFramework log shows the production client `v0.0.105` and transition hooks initialized, but **no `SLOT_CONNECTED`/Archipelago room connection**, so the production `active()` gating could not enable story riding effects in that session. The standalone Lab is seed-independent, but had no eligible speed hooks. This is distinct from the user historically reporting that ×6 did not visibly accelerate story riding.
- First log also has native scanner/LooseFileLoader and other-mod startup diagnostics, but no correlated Transition Lab Lua fatal exception. Do not equate these unrelated startup diagnostics with a proven transition-speed regression.

**Follow-up implemented on the Step16 branch:** The optional, reversible **Transition Lab v2 pack** bundles `MHWildsAP_Step16TransitionInspector.lua` alongside Lab and Scout; it reads actual native method return types, `acNavigate` methods/fields, NPC speed-level enum, relevant action `doUpdate` and NPC `applyParam` calls; additionally reports `PlayerManager`/player/transform/position lookup success. The Lab now prints missing/incorrect getter return types, prevents pressing impossible ×2 modes, and retains per-test samples. The inspector is **read-only**, standalone, does not alter production RC1 or Archipelago seed/save, and is suitable for the next one-segment targeted test. **No arbitrary story skip or teleport** added.

**CI for v2 code:** [run #49601910133](https://github.com/Alkarun/MHWilds-Archipelago/actions/runs/49601910133) GREEN, **214 tests**, Lua5.4 syntax 26 files, release preflight PASS. Test artifact [`MHWildsAP-transition-lab-v0.0.105`](https://github.com/Alkarun/MHWilds-Archipelago/actions/runs/49601910133/artifacts/16910000622), not part of RC1 production. Guide: [`TRANSITION_LAB.md`](TRANSITION_LAB.md).


**Updated:** 2026-12-13. **Source of truth:** runtime observations in the repository's README, docs and previous hosted/two-PC test logs, supplemented by the 2026-12-13 PC2 `PC2.zip` local journal/scouts. This file distinguishes *historical live evidence* from *current-build CI* and *checks not yet proven on the exact current build*. Do not silently turn a historical pass into a current-build runtime pass.

## Current baseline

- APWorld `0.0.24`, client `0.0.105`, slot protocol `14`, Step16 branch.
- CI on 2026-12-13 (commit `a1b5516`, run `49119329757`): **208 passing tests**; Lua 5.4 syntax parses all 23 packaged runtime/scout Lua files; PowerShell parse passes; deterministic APWorld/release SHA-256; 5 Bazaar variant builds and serialized row round trips (off / consumables / consumables_ingredients / materials / everything); deterministic Player2 ZIP. These are source/packaging tests, **not Wilds runtime tests**.
- 2026-12-13 intentional *same seed, new room* resets completed with backups for both Player1 (PC1) and Player2 (PC2). **Never reset these journals again for a normal reconnect**. Wilds inventory is not erased by this reset.
- 2026-12-13 PC2 `PC2.zip`: local slot `Player2` using the intended seed; new item journal `last_received_index=1`, `Potions Pack: 1`, `Sphere+ Pack: 1`, `pending_effects: null`. Previous backup had last index 5 and 4 weapon + 2 armor progressives. New-room replay state is correctly separate from the old progressives. Actual application timing and inventory contents cannot be independently established from JSON alone.
- PC2 Bazaar scout: `ItemShopData.getDataNum() = 676`, `ItemData = 782`; user reports Bazaar works. PC2 equipment UI scout scanned eight native UI types, with R1/R1 caps but **no live progressive-cap change during an open menu**; scan completion does not validate live refresh behavior.
- PC2 multiplayer quest scout: 12 events, several `acceptQuest` calls and quest success flow; **solo observation only**. Uploaded `PC2.zip` has no `re2_framework_log.txt`; cannot infer `CHECK_SENT`, `CHECK_CONFIRMED`, exact logical-vs-runtime mapping, or server check count. `MHWildsAP_quest_checks.json: pending_quest_ids=null` only shows no pending local checks; it is **not the authoritative completed-check list**.

## Additional live evidence — 2026-12-13 evening (four REFramework logs, PC1 ZIP, PC2 Tracker)

**PC2 / Player2, client v0.0.105**

- Uploaded `re2_framework_log.txt` (20:43–21:07) confirms a clean *new-room* item state for `[redacted-seed]::Player2`, a randomized Free quest SUCCESS **logical Q77 → runtime Q114**, `CHECK_SENT` for `9500077`, then `CHECK_CONFIRMED` for `9500077` at 20:54:20. The locally pending check is cleared only after server confirmation.
- Same log confirms `Potions Pack` physically delivered (5 Mega Potions, 1 Max Potion) at 20:48:55 and `Sphere+ Pack` (3 Armor Sphere+) at 20:54:20; both `ITEM_EFFECT_COMPLETE` and no pending effects.
- A second Player2 REFramework log at 21:15 shows slot reconnect with `last_index=1`; indices 0/1 are `ITEM_DUPLICATE` and were **not** granted again. Bazaar static `everything` = 676/676, Zenny-only tables applied.
- Screenshot of **server-authoritative Player2 Tracker & Hints**: **3/192 checked**, Main **1/37** (Q11), Free **2/95** (Q77, Q85), Event 0/60, Arena 0/0. `Checked` filter lists Q11, Q77 (*plays Q114*, cross-map), Q85 (*plays Q427*). Screenshot is authoritative for the server check list, even though no separate log of Q11/Q85 completion was uploaded. It displays Player2's **R1/R1** because no progressive rarity was received in the PC2 logs supplied before 21:17.
- PC2 R2 forge above R1 cap is visibly denied in the log (`FORGE_BLOCKED`); user confirms a permitted Zenny-only recipe works. A REFramework startup warning about empty `MHWildsAP_bazaar_dev_override.json` and REFramework failed-hook diagnostics on `setArmorUpgradeInfo`, `callBuyItemWindow`, `getDataByIndex` were observed; **no unhandled MHWildsAP script exception** occurs in these runtime logs. They do not prove all optional scout hooks work.

**PC1 / Player1, two runtime logs + `pc1.zip`**

- **Version mismatch:** the two latest Player1 starts at 21:23 and 21:32 both load **client v0.0.104**, not v0.0.105. PC2 runs v0.0.105; install the same client before another *current-build* multiplayer smoke test.
- On PC1 21:23 connection: `New item state`, replay of two server items: `Trap Pack` at index 0 (four native components all applied), then Progressive Weapon at index 1. Later self-sent checks add Progressive Weapon at index 2 and Progressive Armor at index 3. `pc1.zip` confirms **R3 weapon, R2 armor**, `last_received_index=3`, `pending_effects=null`. PC1 reconnect at 21:32 replays indices 0–3 as duplicates and does not apply them again.
- **Asynchronous-delivery opportunity already exists without new quests:** at 21:26:50–21:27:13 the **debug-only** PC1 `DEV_CHECK_SENT` deliberately checked logical Q2, Q13, Q67, Q81, Q144 and Q418 on the real server. `NetworkFeed ITEM_SEND_NOTICE` confirms **six** items sent from **Player1 to Player2**: **2 Progressive Armor** (Q2, Q418) and **4 Progressive Weapon** (Q13, Q67, Q81, Q144). Last uploaded Player2 log ends at **21:17**, earlier than the sends. **Next action: reconnect Player2 after the sends;** if no other new sends, it should replay six new ReceivedItems (indices **2–7**) and unlock **R5 weapon / R3 armor**. This prediction is *not yet observed*; check Player2's actual next log. Do not reset AP journals.
- PC1 log confirms talisman **R8/unrestricted** while legal main/reserve/armors are within the **R3/R2** limits, with overall `EQUIPMENT_STATE status=OK`. This directly validates talisman equip legality, **not a guest join with R8**. User additionally confirms progressive unlock becomes available while the equipment menu remains open. Equipment scout `pc1.zip` captured cap changes R1→R2→R3 (weapon), R1→R2 (armor); user-reported live UI behavior supports the menu refresh result.
- PC1 shows `MANTLE_EQUIP_BLOCKED` for AP-locked Rocksteady; this establishes the equip gate, **not** an AP-owned mantle unlock/activation test.
- The six debug checks above permanently count as real **Player1** server checks; do not mistake them for organic hunt completions. No need to create a fresh room simply for this test.

**Important remaining distinction:** the PC1 Trap Pack index-0 journal does not log its sender/causing location after completion, so it alone is **not** evidence of a Player2→Player1 offline send. The six explicit Player1→Player2 `ItemSend` events were all received by Player2 at 21:50. See the 21:50 and 22:00 validations below.

## PC2 physical offline delivery completed — 2026-12-13 21:50

Direct evidence from user-uploaded `re2_framework_log.txt` (21:50:23–21:54:27) on PC2 (`Player2`, client `v0.0.105`, APWorld `0.0.24`, protocol 14, room `archipelago.gg (test port redacted)`):

- AP slot connects at 21:50:51.887; server provides **3 checked locations** and **10 total ReceivedItems**. Pre-existing indices 0–1 replay as duplicates.
- Six progressive items from Player1's earlier DEV checks are processed at indices **2–7**: Progressive Weapon ×4 gives **R5**, Progressive Armor ×2 gives **R3**. The equipment guard subsequently reports status OK with caps R5/R3.
- Two physically applied delayed rewards at indices **8–9**: `Hunter Points Pack` **1,160 → 2,160** (+1,000 points), `Potions Pack` **35 → 40 Mega Potions** and **1 → 2 Max Potions**. Both logged `ITEM_EFFECT_JOURNALED`, native `REWARD_COMPONENT_APPLIED`, and `ITEM_EFFECT_COMPLETE` at 21:50:52. No pending effect is seen in this log. Thus deferred delivery AND actual Wilds save mutation are live validated; it is not merely progression gate changes.
- No `CHECK_SENT`/`CHECK_CONFIRMED` in this session: **the tracker should remain at 3/192**, because receiving items does not complete Player2 quest locations. `Tracker.draw_ui()` recomputes `Progression: Weapon R5/R8 | Armor R3/R8` from current `Items` each draw. User reported "Tracker & Hints HUD did not update"; **the precise field they observed unchanged is not yet known**. If the *Progression* line itself stays R1/R1 after 21:50:52, capture a current screenshot: that would contradict current runtime state and require targeted debugging. Do not equate an unchanged check count with a UI bug.
- This log **does not** test duplicate suppression for newly received indices 8–9 on a *subsequent* reconnect; previous anti-duplicate tests cover the mechanism. One reconnect is optional for direct verification of these specific packs.
- Empty `MHWildsAP_quest_checks.json: pending_quest_ids=null` is normal (no pending outgoing checks), not a receipt journal. `MHWildsAP.json` confirms config `Player2` and the room.
- Existing recurring REFramework scanner/hook failures (`setArmorUpgradeInfo`, `callBuyItemWindow`, `getDataByIndex`) and invalid empty Bazaar dev override JSON are startup diagnostics. They did not prevent successful reward application; no unhandled MHWildsAP exception in the supplied session.

**Release implication:** offline physical item delivery is validated; the later 22:00 screenshot and replay (below) also verify Tracker refresh and absence of duplicate physical effects. Next worthwhile steps are one same-version two-slot shared randomized quest and any optional supported feature claims. No new DEV checks or further AP journal resets required.

## PC2 second reconnect confirms anti-duplicate and Tracker UI — 2026-12-13 22:00

Direct evidence from Player2 screenshot and `re2_framework_log.txt` recorded 22:00:29–22:02:31:

- Client **v0.0.105**, slot **Player2**, APWorld **0.0.24**, protocol **14** connects at **22:01:07**.
- `Items` loads `last_index=9` with **weapon R5 / armor R3** and **pending_effects=0**. Server replays **10 ReceivedItems**. Exactly **10 `ITEM_DUPLICATE` events for indices 0–9**; **no** `ITEM_EFFECT_JOURNALED`, `REWARD_COMPONENT_APPLIED`, or `ITEM_EFFECT_COMPLETE` for the replay. Thus the Hunter Points Pack and Potions Pack are not physically granted a second time. User also confirms **no Hunter Points duplicate** in Wilds.
- Screenshot `Tracker & Hints` shows **`Progression: Weapon R5/R8 | Armor R3/R8`**, server-authoritative **3/192 checks**, Main 1, Free 2, Event 0, with Q11/Q77/Q85 checked. **HUD refresh is correct**; unchanged check count is expected because receiving gifts does not complete Player2's locations.
- Equipment scan `status=OK` for this loaded character (main R1, reserve R2, armor R1, talisman R5/unrestricted); Bazaar external loose static asset **676/676**.
- Screenshot `DeathLink: disabled` and `Streamlined transitions: disabled` apply **to this seed**; they are not failures and cannot be positively exercised here. Mantles remain `AP=locked` and show no acquired combat mantle, so positive mantle-unlock activation is still unproven for this seed.
- `QuestRandomizer: runtime_apply=true / status=disabled / randomized=false` is a *no active quest* UI state (quest accepted/started IDs `nil`), not evidence the seed randomizer option is off.
- Existing REFramework scanner failures and debug scout `BAZAAR_CAPTURE_IGNORED` messages concern unrelated source-type guards; no unhandled MHWildsAP runtime error correlated with this reconnect.

**Consolidated verdict:** deferred physical reward (+1,000 Hunter Points; +5 Mega Potions/+1 Max Potion), persisted progression, full 10-index replay deduplication, and Tracker refresh are **fully live validated on PC2 v0.0.105**. **Do not repeat**. Only targeted live gate left is one same-version PC1+PC2 randomized shared quest including R8 talisman guest join, then optional separate-seed feature claims/release packaging.

## Already live validated (do not repeat without a regression signal)

| Feature | Evidence/qualification |
| --- | --- |
| Hosted Archipelago connection, checks, cross-slot ItemSend, receiving old items after reconnect, anti-duplicate item index, external hints | 2026-09-18 hosted-room smoke recorded in `docs/NETWORK_SMOKE_TEST.md`; later reconnect coverage in prior two-PC logs. Offline delivery is an AP protocol feature; a deliberately offline receiver test on the current room is still useful once, not another full network suite. |
| Randomized Free quest, cross-map donors, *logical* location id on success | Live PC1 logs and `README.md`; e.g. host Q85→Q83 checked `9500085`. |
| Randomized persistent Event quest constrained to Event donors | Live Q418→Q420, checked Q418, documented in `README.md`. Challenge (type 7), Arena (type 8), Main excluded by source tests. |
| Normal host/guest and literal late join, both slot checks | 2026-11-04 two-PC late-join smoke Q85→Q83, both checked Q85, documented in `README.md` and `docs/RELEASE_CHECKLIST.md`; other hosted-session notes confirm host-authoritative Bounce/ACK. One earlier Wilds loading join failed, but subsequent attempt passed with no correlated AP error. |
| Weapon and armor rarity equip blocks, smithy locked forge/upgrade, saved-set guard, Main quest exemption | Several live runtime validations and regression tests in `README.md`/`tests/test_step16_gameplay_polish.py`. The user re-observed rarity blocks on PC2 2026-12-13. Do not repeat ordinary invalid weapon/armor tests by default. |
| DeathLink cart, remote cart, self-echo suppression, multiplayer sharing | Documented live prior sessions. The PR history also records quest FAIL without cart being sent; the release checklist has an older unchecked box, so use the history over that stale box. |
| Physical filler Buff Pack and Heavy Sphere Pack immediately without rank-gate | Earlier runtime validation and tests. Current PC2 journal records completed Potion/Sphere packs without pending effects (inventory view not supplied). |
| Bazaar `everything` mode boot-loaded 676/676 | Previously confirmed on PC1; currently PC2 scout captured 676 and user confirmed UI. CI checks the other mode assets, but in-game switching/off still needs targeted checks only if claimed for release. |
| Tracker server-authoritative checked-location lookup, hint handling, and check/remaining UX implementation | `client/AP_CLIENT/Tracker.lua`, historical hosted Hint and feed tests. The full filter UX can be visually checked during one current play session, not rerun repeatedly. |

## Current code timing: asynchronous play, item receipts, check display

1. A quest clear creates a `LocationChecks` **for the clearing slot only**. The server can send an item from that location to the same or *another* player; other slots do **not** automatically inherit the check.
2. On AP slot authentication, the server supplies `Connected.checked_locations` and can replay `ReceivedItems` queued while the player was absent. `client/AP_REF/core.lua` processes the connection and item callbacks in `AP.update()` / `APClient:poll()`; this does not wait for the Wilds character to spawn.
3. `client/AP_CLIENT/Items.lua` applies logical progressives/permit/mantle ownership to the `seed::slot` journal upon `ReceivedItems`. World/UI mirrors (equipment/mantles) can need the game state and the module's subsequent refresh/reconcile passes.
4. Physical rewards are journaled before applying and queued through `RewardsNative`. They use `app.GUIManager.update()` and `SaveDataManager.getCurrentUserSaveData()`; if save data is unavailable, the journal remains pending and application is retried rather than tied to the exact AP handshake time.
5. The authoritative list of completed locations is **the server**, not the local `MHWildsAP_quest_checks.json` pending journal. In game: REFramework → Monster Hunter Wilds Archipelago → **Tracker & Hints** → `Checks: X/Y`, `Checked`, `Remaining`, category filters and search. Server text commands `!status`, `!checked`, `!missing`; a TextClient can use `/received`.

## Smallest remaining useful live tests on v0.0.105

1. **PC1 matching client:** verify Player1 has **v0.0.105**, not the earlier v0.0.104 seen at 21:32 (if `update_local_test.cmd` was subsequently run, inspect its new runtime log before assuming).
2. **One shared randomized quest:** host Player2 (R5/R3), guest Player1 with **legal weapon/armor and R8 talisman**. Use an unclaimed Free/Event logical location for **both** slots, clear it once, and verify each slot's **server-confirmed logical check** from both Tracker panels / REFramework logs. Historical shared start and join-in-progress checks already passed; just one current-build regression run is enough.
3. **Optional release claims (only if enabled in appropriate seeds):** `streamlined_transitions=true` user-facing skip paths, `mantle_items=true` positive AP-owned mantle unlock/activation; current Player2 seed has transitions/DeathLink disabled and its combat mantles are AP-locked. Do not retry these on a disabled seed. Other Bazaar modes need no additional in-game verification unless claiming each publicly and old automation coverage is insufficient.
4. Collect both clients' root `re2_framework_log.txt` after shared quest. **No more receipt/replay, Tracker, Bazaar 676, basic rarity, same-seed reset, or DeathLink retesting** absent a regression.

## Scope intentionally unsupported

Main/story randomization, changing vanilla area/story progression, scheduled rotating Event locations, Challenge/type-7 AP checks, cross-save atomicity. Do not treat these as remaining bugs or release blockers; see `README.md`.

See `docs/RELEASE_CHECKLIST.md` for the *full* optional breadth matrix. Historical unchecked boxes there are not automatically regressions.


## RC1 Bazaar migration (2026-12-17)

The candidate replaces the four public shop modes with OFF/ON. All old enabled values migrate to ON (292 rows); OFF remains vanilla. Historical 676-row validation is retained above, not carried over as a live pass for the new filtered asset. Before release, test the new asset on an existing enabled seed and check a representative excluded monster material and included ore/sphere. No seed/journal reset is needed.
