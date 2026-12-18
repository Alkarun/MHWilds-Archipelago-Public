from __future__ import annotations

import hashlib
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RELEASE_DIR = ROOT / "dist" / "release"

TEST_FILES = [
    "tests/test_scaffold.py",
    "tests/test_step10_progression_rules.py",
    "tests/test_step11_fillers.py",
    "tests/test_step12_catalog.py",
    "tests/test_step12_titles.py",
    "tests/test_step14_randomizer.py",
    "tests/test_step14_runtime_bridge.py",
    "tests/test_step16_gameplay_polish.py",
    "tests/test_weapon_stale_guard.py",
    "tests/test_received_item_reconciliation.py",
    "tests/test_same_seed_room_reset.py",
    "tests/test_multiplayer_collection.py",
    "tests/test_multiplayer_pack_integration.py",
    "tests/test_release_contracts.py",
    "tests/test_transition_lab_pack.py",
]


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def current_artifacts() -> dict[str, str]:
    """Audit the complete artifact set for the currently-built release version."""
    from build_release import _client_version, _world_version, BAZAAR_MODES

    version, world = _client_version(), _world_version()
    names = [
        f"MHWilds-Archipelago-client-{version}.zip",
        f"mhwilds-{world}.apworld",
        f"SHA256-{version}-{world}.txt",
    ]
    names.extend(f"MHWilds-Archipelago-bazaar-{mode}-{version}.zip" for mode in BAZAAR_MODES)
    paths = [RELEASE_DIR / name for name in names]
    for path in paths:
        if not path.is_file():
            raise RuntimeError(f"missing release artifact: {path.name}")
    return {path.name: sha256(path) for path in paths}


def run() -> None:
    print("[1/4] Running release contract tests")
    subprocess.run([sys.executable, "-m", "pytest", "-q", *TEST_FILES], cwd=ROOT, check=True)

    print("[2/4] Building release artifacts")
    subprocess.run([sys.executable, str(ROOT / "scripts" / "build_release.py")], cwd=ROOT, check=True)
    first = current_artifacts()

    print("[3/4] Rebuilding to verify reproducibility")
    subprocess.run([sys.executable, str(ROOT / "scripts" / "build_release.py")], cwd=ROOT, check=True)
    second = current_artifacts()
    if first != second:
        raise RuntimeError(f"release build is not reproducible:\nfirst={first}\nsecond={second}")

    print("[4/4] Verifying checksum manifest")
    checksum_files = sorted(RELEASE_DIR.glob("SHA256-*.txt"))
    checksum_file = checksum_files[-1]
    expected = {}
    for row in checksum_file.read_text(encoding="utf-8").splitlines():
        if not row.strip():
            continue
        digest, filename = row.split("  ", 1)
        expected[filename] = digest.lower()

    if set(expected) != set(first) - {checksum_file.name}:
        raise RuntimeError("checksum manifest must cover every release payload")
    for filename, digest in expected.items():
        path = RELEASE_DIR / filename
        if not path.is_file():
            raise RuntimeError(f"checksum target missing: {filename}")
        actual = sha256(path)
        if actual != digest:
            raise RuntimeError(f"checksum mismatch for {filename}: expected {digest}, got {actual}")

    print("Release preflight PASS")
    for filename, digest in sorted(expected.items()):
        print(f"  {digest}  {filename}")


if __name__ == "__main__":
    run()
