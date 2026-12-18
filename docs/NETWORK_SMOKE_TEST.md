# Step 15 network smoke test

This is the remaining live validation before the first release candidate. Use the clean Step 15 client build, not debug probes.

## A. Hosted archipelago.gg room

1. Build and verify the current release artifacts:

```powershell
python .\scripts\release_preflight.py
.\scripts\verify_release.cmd
```

2. Install `mhwilds-0.0.14.apworld` in Archipelago and use client `0.0.38`.
3. Generate locally with the desired YAML. Upload the generated Archipelago output to Host Game on archipelago.gg and create/open the room.
4. In Wilds, enter the hosted `archipelago.gg:<port>` address, exact slot name and room password if configured.
5. Confirm REFramework reports:

```text
Status: SLOT_CONNECTED
Seed APWorld: 0.0.14
Seed protocol: 7
Compatibility: OK
```

6. From the web room/tracker or another AP client, request a hint for the Wilds slot. Confirm the `ARCHIPELAGO HINT` native Wilds notice appears.
7. Clear one enabled quest. Confirm exactly one logical location is checked and the received reward is applied/displayed.
8. Disconnect and reconnect the Wilds client. Confirm the checked count and received progression state are unchanged.

Save `re2_framework_log.txt` after this test.

## Hosted-room result — 2026-09-18

Validated against a real `archipelago.gg` room with APWorld `0.0.14`, client `0.0.38` and protocol `7`:

- slot `Low` connected successfully and indexed 45 checks;
- Low completed logical Q2, Q7 and Q77; each produced one `CHECK_SENT` followed by `CHECK_CONFIRMED`;
- Q77 used the randomizer (`logical Q77 -> runtime Q79`) while the Archipelago check remained Q77;
- the room reported Low at 3/45 checks;
- those three Low locations sent Progressive Armor Rarity, Heavy Sphere Pack and Hunter Points Pack to slot `High`;
- slot `High` connected successfully and received the three items;
- reconnecting High replayed ReceivedItems from the server but the local item journal correctly classified all three as duplicates and did not reapply them;
- ItemSend native room-feed notices were emitted successfully.

External web/client-created Hint display is now validated: the client logged `HINT_NOTICE`, emitted a native titled notice, and synchronized the Wilds-owned location into the tracker without sending a location check.

### Room-log semantics

A server line such as `Low sent <item> to High (Clear Quest 7: ...)` is an **ItemSend caused by Low checking that location**. It is not an additional location check for High. Check counts remain per slot: in the validated run Low was 3/45 while High was 0/132, which is expected because High had received three items but had not cleared any High-owned locations yet.

## B. Compatibility quarantine smoke test

If an older incompatible generated room is available, connect client `0.0.38` to it once. The expected behavior is `INCOMPATIBLE_SEED`; gameplay slot handlers must not initialize and received items must not be applied. Do not use that room for actual play.

## C. Wilds multiplayer

QuestRandomizer multiplayer support must remain unclaimed until this section passes.

Use a seed with `free_quest_checks: true` and `quest_randomizer: true`, then test:

- host accepts a randomized Free quest;
- guest joins/accepts and both players see coherent quest content;
- SUCCESS results in exactly one logical Archipelago check for the owning Wilds slot;
- no duplicate check is emitted by the guest/non-owning client;
- join-in-progress behaves coherently;
- disconnect/reconnect during or immediately after the quest does not corrupt logical/runtime identity.

For each client, retain its `re2_framework_log.txt`. If only solo validation is available for the first release, document QuestRandomizer as solo-supported and multiplayer-unvalidated.
