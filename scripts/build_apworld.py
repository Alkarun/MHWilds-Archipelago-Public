from pathlib import Path
import os
import zipfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "ap_world"
DIST = ROOT / "dist"
OUTPUT = DIST / "mhwilds.apworld"
TEMP_OUTPUT = ROOT / ".mhwilds.apworld.tmp"
ZIP_EPOCH = (1980, 1, 1, 0, 0, 0)


def _write_file(archive: zipfile.ZipFile, source: Path, target: Path) -> None:
    info = zipfile.ZipInfo(target.as_posix(), ZIP_EPOCH)
    info.compress_type = zipfile.ZIP_DEFLATED
    info.external_attr = 0o644 << 16
    archive.writestr(info, source.read_bytes())


def main() -> None:
    # Build outside dist first. This avoids leaving a half-written APWorld and
    # also survives a missing/recreated dist directory on Windows.
    if TEMP_OUTPUT.exists():
        TEMP_OUTPUT.unlink()

    try:
        with zipfile.ZipFile(TEMP_OUTPUT, "w") as archive:
            for path in sorted(SOURCE.rglob("*")):
                if not path.is_file():
                    continue
                if "__pycache__" in path.parts or path.suffix in {".pyc", ".pyo"}:
                    continue
                _write_file(archive, path, Path("mhwilds") / path.relative_to(SOURCE))
            _write_file(archive, ROOT / "LICENSE", Path("mhwilds/LICENSE"))
            _write_file(archive, ROOT / "THIRD_PARTY.md", Path("mhwilds/THIRD_PARTY.md"))

        DIST.mkdir(parents=True, exist_ok=True)

        if OUTPUT.exists():
            try:
                OUTPUT.unlink()
            except PermissionError as exc:
                raise RuntimeError(
                    f"Cannot replace {OUTPUT}: the file is locked or read-only. "
                    "Close Archipelago/7-Zip/File Explorer previews using the APWorld, "
                    "clear the read-only attribute if needed, then retry."
                ) from exc

        os.replace(TEMP_OUTPUT, OUTPUT)
    finally:
        # If the final move failed, never leave the temporary artifact behind.
        if TEMP_OUTPUT.exists():
            TEMP_OUTPUT.unlink()

    print(f"Built {OUTPUT}")


if __name__ == "__main__":
    main()
