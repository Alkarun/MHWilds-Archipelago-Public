from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import re
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"
RELEASE_DIR = DIST / "release"
MANIFEST_PATH = ROOT / "release_manifest.json"
CLIENT_ENTRY = ROOT / "client" / "MHWildsAP.lua"
APWORLD_META = ROOT / "ap_world" / "archipelago.json"
APWORLD_OUTPUT = DIST / "mhwilds.apworld"
ZIP_EPOCH = (1980, 1, 1, 0, 0, 0)
BAZAAR_ASSET = "natives/STM/GameDesign/Facility/ItemShopData.user.3"
BAZAAR_MODES = ("on",)


def _load_manifest() -> dict:
    return json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))


def _client_version() -> str:
    text = CLIENT_ENTRY.read_text(encoding="utf-8")
    match = re.search(r'CLIENT_VERSION\s*=\s*"([^"]+)"', text)
    if not match:
        raise RuntimeError("CLIENT_VERSION not found in client/MHWildsAP.lua")
    return match.group(1)


def _world_version() -> str:
    data = json.loads(APWORLD_META.read_text(encoding="utf-8"))
    version = data.get("world_version")
    if not isinstance(version, str) or not version:
        raise RuntimeError("world_version missing from ap_world/archipelago.json")
    return version


def _protocol_version() -> int:
    text = CLIENT_ENTRY.read_text(encoding="utf-8")
    match = re.search(r"SLOT_PROTOCOL_VERSION\s*=\s*(\d+)", text)
    if not match:
        raise RuntimeError("SLOT_PROTOCOL_VERSION not found in client/MHWildsAP.lua")
    return int(match.group(1))


def _zip_bytes(archive: zipfile.ZipFile, target: str, data: bytes) -> None:
    info = zipfile.ZipInfo(target.replace("\\", "/"), ZIP_EPOCH)
    info.compress_type = zipfile.ZIP_DEFLATED
    info.external_attr = 0o644 << 16
    archive.writestr(info, data)


def _zip_file(archive: zipfile.ZipFile, source: Path, target: str) -> None:
    _zip_bytes(archive, target, source.read_bytes())


def _sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _bazaar_generator():
    """Import the existing, source-only Wilds v1.041/TDB81 Bazaar serializer."""
    path = ROOT / "scripts" / "generate_bazaar_shop.py"
    spec = importlib.util.spec_from_file_location("mhwildsap_release_bazaar", path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Cannot import Bazaar serializer: {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _build_bazaar_packs(client_version: str) -> list[Path]:
    """Optional static asset, excluded from the base client ZIP."""
    generator = _bazaar_generator()
    catalog = generator.load_catalog()
    output_paths: list[Path] = []
    for mode in BAZAAR_MODES:
        variant = catalog["variants"][mode]
        payload = generator.build_item_shop(variant["ids"])
        if (len(variant["ids"]) != variant["expected_rows"]
                or generator.parse_item_shop(payload) != variant["ids"]):
            raise RuntimeError(f"Bazaar serialized asset mismatch: {mode}")
        path = RELEASE_DIR / f"MHWilds-Archipelago-bazaar-{mode}-{client_version}.zip"
        install = f"""MHWildsAP optional Bazaar boot-time asset
Client: {client_version}
Mode: {mode} ({len(variant["ids"])} rows)
REQUIRES Monster Hunter Wilds v1.041 / TDB81 compatible ItemShopData.
CLOSE THE GAME. Only install this ZIP if your seed's bazaar_items option
is enabled (including legacy enabled modes). Replace old AP Bazaar assets; never mix variants.
Requires REFramework LooseFileLoader_Enabled=true before game startup.
Disable Shop Tweaks and other mods replacing this same ItemShopData path.
Back up any existing ItemShopData.user.3 before overwriting it.
Extract this ZIP into the MonsterHunterWilds game root.
For bazaar_items: off, remove the AP-generated asset only if it is yours;
never delete an unknown file belonging to another mod.
Credits: Alkarun and contributors; LordGregory and Synthlight (Shop Tweaks).
The original project generator is MIT-licensed; game data and third-party
material retain their own rights. See THIRD_PARTY.md in the client archive.
"""
        with zipfile.ZipFile(path, "w") as archive:
            _zip_bytes(archive, BAZAAR_ASSET, payload)
            _zip_bytes(archive, "BAZAAR_INSTALL.txt", install.encode("utf-8"))
        output_paths.append(path)
    return output_paths


def _install_text(client_version: str, world_version: str, protocol_version: int, dll_included: bool) -> str:
    dependency_line = (
        "lua-apclientpp.dll is included at the archive root."
        if dll_included
        else "lua-apclientpp.dll is NOT included; install a compatible build in the Monster Hunter Wilds game root."
    )
    return f"""Monster Hunter Wilds Archipelago\n\nClient: {client_version}\nAPWorld: {world_version}\nSlot protocol: {protocol_version}\n\nINSTALL\n1. Install REFramework for Monster Hunter Wilds.\n2. Extract this archive into the Monster Hunter Wilds game directory so reframework/autorun/MHWildsAP.lua exists.\n3. {dependency_line}\n4. Install the matching mhwilds.apworld in Archipelago.\n5. Generate a NEW seed whenever the APWorld version/config changes.\n6. For bazaar_items != off: extract ONLY the matching optional Bazaar ZIP first.\n   Enable REFramework LooseFileLoader_Enabled=true BEFORE launching Wilds.\n   The main client ZIP does NOT contain ItemShopData.user.3; see INSTALL_GUIDE.md.\n7. Start Wilds, open REFramework -> Monster Hunter Wilds Archipelago, then enter Host / Slot / Password.\n\nUPDATING\nReplace the files from this archive. Runtime state under reframework/data is intentionally not bundled or deleted.\n\nDEBUG / LEGACY\nNo debug_tools or legacy equipment guards are included in this package.\n"""


def build_release(lua_apclientpp: Path | None = None) -> tuple[Path, Path, Path]:
    manifest = _load_manifest()
    client_version = _client_version()
    world_version = _world_version()
    protocol_version = _protocol_version()

    for entry in manifest["runtime_files"]:
        source = ROOT / entry["source"]
        if not source.is_file():
            raise RuntimeError(f"release manifest source missing: {entry['source']}")

    if lua_apclientpp is not None and not lua_apclientpp.is_file():
        raise RuntimeError(f"lua-apclientpp.dll not found: {lua_apclientpp}")

    subprocess.run([sys.executable, str(ROOT / "scripts" / "build_apworld.py")], check=True)

    RELEASE_DIR.mkdir(parents=True, exist_ok=True)
    client_zip = RELEASE_DIR / f"MHWilds-Archipelago-client-{client_version}.zip"
    apworld_copy = RELEASE_DIR / f"mhwilds-{world_version}.apworld"
    checksums = RELEASE_DIR / f"SHA256-{client_version}-{world_version}.txt"

    shutil.copy2(APWORLD_OUTPUT, apworld_copy)
    if client_zip.exists():
        client_zip.unlink()

    with zipfile.ZipFile(client_zip, "w") as archive:
        for entry in manifest["runtime_files"]:
            _zip_file(archive, ROOT / entry["source"], entry["target"])

        if lua_apclientpp is not None:
            _zip_file(archive, lua_apclientpp, "lua-apclientpp.dll")

        _zip_file(archive, ROOT / "README.md", "README.md")
        _zip_file(archive, ROOT / "DEVELOPMENT.md", "DEVELOPMENT.md")
        _zip_file(archive, ROOT / "LICENSE", "LICENSE")
        _zip_file(archive, ROOT / "THIRD_PARTY.md", "THIRD_PARTY.md")
        _zip_file(archive, ROOT / "docs" / "INSTALL.md", "INSTALL_GUIDE.md")
        _zip_file(archive, ROOT / "docs" / "RELEASE_NOTES_RC1_DRAFT.md", "RC1_NOTES_DRAFT.md")
        _zip_bytes(
            archive,
            "INSTALL.txt",
            _install_text(client_version, world_version, protocol_version, lua_apclientpp is not None).encode("utf-8"),
        )

    bazaar_packs = _build_bazaar_packs(client_version)

    lines = [
        f"{_sha256(client_zip)}  {client_zip.name}",
        f"{_sha256(apworld_copy)}  {apworld_copy.name}",
    ]
    lines.extend(f"{_sha256(path)}  {path.name}" for path in bazaar_packs)
    checksums.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")

    print(f"Client archive: {client_zip}")
    print(f"APWorld:        {apworld_copy}")
    print(f"Checksums:      {checksums}")
    for path in bazaar_packs:
        print(f"Optional Bazaar: {path.name}")
    if lua_apclientpp is None:
        print("NOTE: lua-apclientpp.dll was not bundled; pass --lua-apclientpp <path> only if redistribution is appropriate.")

    return client_zip, apworld_copy, checksums


def main() -> None:
    parser = argparse.ArgumentParser(description="Build clean Monster Hunter Wilds Archipelago release artifacts.")
    parser.add_argument(
        "--lua-apclientpp",
        type=Path,
        default=None,
        help="Optional path to lua-apclientpp.dll to bundle at the game-root level.",
    )
    args = parser.parse_args()
    build_release(args.lua_apclientpp)


if __name__ == "__main__":
    main()
