# Step 3 - Archipelago connection test

This step proves only:

```text
Monster Hunter Wilds / REFramework
        -> lua-apclientpp
        -> Archipelago server
        -> Slot Connected
```

No quest check is sent and no received item affects the game yet.

## A. Archipelago side

1. Use Archipelago **0.6.7 or newer**.
2. Install `mhwilds.apworld` using **Install APWorld** in the Archipelago Launcher.
3. Put `MHWilds-Test.yaml` in the Archipelago `Players` folder.
4. Generate locally.
5. Host the generated `AP_*.zip` with the Archipelago Server.
6. Note the server port. The client host will normally be `localhost:<port>` for a local test.

Expected slot name from the supplied YAML:

```text
WildsTest
```

## B. Wilds side

The release client ZIP is laid out to extract into the Monster Hunter Wilds game root:

```text
MonsterHunterWilds.exe
reframework/
  autorun/
    MHWildsAP.lua
    AP_REF/
      core.lua
install_lua_apclientpp.ps1
```

`lua-apclientpp.dll` must be in the **game root**, next to `MonsterHunterWilds.exe`.

### Install the AP DLL

Preferred development binary for this test:

- lua-apclientpp v0.6.5
- Lua 5.4
- x64 `ucrt64-static`

From PowerShell in the game root:

```powershell
powershell -ExecutionPolicy Bypass -File .\install_lua_apclientpp.ps1
```

The installer pins and verifies the official `lua54.7z` SHA-256 before copying the DLL.

If the default static build fails to load, try:

```powershell
powershell -ExecutionPolicy Bypass -File .\install_lua_apclientpp.ps1 -Variant mingw64-static
```

then `clang64-static` if needed. Do not repeatedly reload a failing DLL inside the same game process; restart Wilds between variants.

## C. Connect

1. Launch Wilds.
2. Press `Insert` to open REFramework.
3. Open `Monster Hunter Wilds Archipelago`.
4. Enter:
   - Host: `localhost:<server port>`
   - Slot: `WildsTest`
   - Password: empty, unless the room has one
5. Press `Connect`.

Expected log sequence:

```text
[MHWildsAP] DLL_READY
[MHWildsAP] CONNECTING
[MHWildsAP] SOCKET_CONNECTED
[MHWildsAP] ROOM_INFO
[MHWildsAP] SLOT_CONNECTED: slot=WildsTest game=Monster Hunter Wilds seed_world=0.0.2
```

A transient `SOCKET_ERROR_RETRYING` can occur during SSL/plain protocol detection. It is not considered fatal if `SLOT_CONNECTED` follows.

## D. Send back

If it connects, send the `[MHWildsAP]` lines from `re2_framework_log.txt`.

If it does not, send the same lines plus the exact `DLL_ERROR`, `SLOT_REFUSED`, or `POLL_ERROR` line.
