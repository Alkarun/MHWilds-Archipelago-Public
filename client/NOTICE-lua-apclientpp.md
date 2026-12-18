# lua-apclientpp

The Step-3 client uses `lua-apclientpp`, maintained by black-sliver:

- Source: https://github.com/black-sliver/lua-apclientpp
- Development target: v0.6.5
- License: MIT; binary bundles may include third-party components documented by upstream.

The binary is not stored in the repository or main client ZIP. For RC1, use the separate `MHWildsAP-lua-apclientpp-v0.6.5-ref-lua543-msvc-x64.zip` release asset, including its original dependency licenses, SHA256 and build provenance. The native build recipe is in `.github/workflows/build-lua-apclientpp-reframework.yml`.

`install_lua_apclientpp.ps1` is a historical Step-3 developer helper: it downloads the generic upstream Lua 5.4 release, not the validated Wilds-compatible RC1 build. Do not use it to install or replace the RC1 DLL.
