#!/usr/bin/env python3
"""Generate MHWilds ItemShopData.user.3 for the Archipelago Bazaar.

This is a tiny writer for the specific app.user_data.ItemShopData USR/RSZ shape
used by Monster Hunter Wilds v1.041 / TDB81. It does not depend on RE-Editor and
does not redistribute any third-party binary asset.
"""
from __future__ import annotations

import argparse
import copy
import hashlib
import json
import os
import struct
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG_PATH = ROOT / "scripts" / "data" / "bazaar_shop_catalog.json"

ROW_HASH = 0x732D8799
ROW_CRC = 0x6D6BAB95
ROOT_HASH = 0x5385DA2A
ROOT_CRC = 0xCF08C8E4

MODE_BY_NUMBER = {
    0: "off",
    1: "on",
    2: "on",  # legacy seed / bootstrap
    3: "on",
    4: "on",
}

# Quest-supply consumables are temporary inventory: Wilds returns them after a
# quest. Shop Tweaks v1.11 includes them through its broad EXPENDABLE rule, but
# AP deliberately filters them out because buying them is useless/noisy.
QUEST_SUPPLY_FIXED_IDS = frozenset({
    120, 121, 122, 123, 124, 198, 199, 200, 201,
    202, 203, 204, 205, 206, 207, 209, 210, 458,
})

# Explicit reviewed exclusions from the 676-row AP reference. Includes hunt
# materials/certificates, tempered/artian hunt rewards, and Monstie Egg (838),
# already blacklisted by the runtime. IDs are ItemDef.ID_Fixed, not runtime IDs.
# Name cross-reference: https://github.com/kassent/mhwilds_data/blob/master/items.json
ON_EXCLUDED_FIXED_IDS = frozenset({
    33, 34, 35, 36, 37, 60, 61, 80, 81, 82, 83, 84,
    85, 86, 87, 88, 89, 90, 91, 92, 93, 94, 95, 96,
    97, 98, 102, 103, 104, 105, 106, 139, 140, 141, 142, 143,
    144, 273, 274, 275, 276, 277, 292, 293, 294, 295, 296, 297,
    298, 299, 300, 301, 302, 303, 304, 305, 306, 307, 308, 309,
    310, 311, 312, 313, 314, 315, 316, 317, 318, 319, 320, 321,
    322, 323, 324, 325, 326, 327, 328, 329, 330, 331, 332, 333,
    334, 335, 336, 337, 338, 339, 340, 341, 342, 343, 344, 345,
    346, 347, 348, 349, 350, 351, 352, 353, 354, 355, 356, 357,
    358, 359, 360, 361, 362, 363, 364, 365, 366, 367, 368, 369,
    370, 371, 372, 373, 374, 375, 376, 377, 378, 379, 380, 381,
    382, 383, 384, 385, 386, 387, 388, 389, 390, 391, 392, 393,
    394, 395, 396, 397, 398, 399, 400, 401, 402, 403, 405, 406,
    407, 408, 410, 411, 418, 419, 420, 421, 422, 423, 424, 425,
    426, 427, 428, 429, 430, 431, 432, 433, 434, 435, 436, 437,
    438, 440, 441, 442, 443, 444, 445, 446, 447, 448, 449, 450,
    451, 452, 454, 455, 456, 459, 460, 462, 463, 464, 465, 466,
    480, 481, 482, 483, 484, 485, 486, 487, 488, 489, 490, 491,
    492, 493, 494, 496, 497, 498, 499, 502, 503, 504, 505, 506,
    507, 508, 509, 510, 511, 512, 513, 514, 515, 516, 517, 518,
    519, 520, 521, 522, 523, 524, 525, 526, 527, 528, 529, 530,
    531, 532, 533, 534, 536, 537, 538, 539, 540, 541, 542, 543,
    544, 545, 546, 547, 548, 549, 550, 551, 552, 553, 554, 555,
    556, 557, 558, 559, 560, 561, 562, 563, 564, 565, 566, 567,
    568, 569, 570, 571, 572, 573, 574, 575, 576, 577, 584, 585,
    590, 591, 592, 593, 594, 595, 596, 598, 599, 600, 601, 602,
    603, 604, 605, 606, 607, 608, 655, 656, 657, 658, 659, 660,
    661, 664, 665, 699, 700, 701, 702, 703, 704, 705, 706, 707,
    710, 711, 712, 713, 714, 715, 717, 719, 720, 721, 722, 723,
    724, 726, 727, 728, 729, 730, 731, 732, 733, 734, 735, 736,
    737, 738, 739, 740, 741, 743, 744, 745, 747, 748, 749, 750,
    751, 752, 753, 754, 755, 758, 759, 760, 761, 762, 826, 838,
})
ON_EXPECTED_ROWS = 292

AP_EXPECTED_ROWS = {
    "consumables": 127,
    "consumables_ingredients": 148,
    "materials": 575,
    "everything": 676,
}

def load_source_catalog() -> dict:
    """Load the unmodified Shop Tweaks v1.11 reference catalog."""
    return json.loads(CATALOG_PATH.read_text(encoding="utf-8"))

def build_ap_catalog(source_catalog: dict) -> dict:
    """Derive AP shop variants while preserving source-reference metadata."""
    catalog = copy.deepcopy(source_catalog)
    for name, variant in catalog["variants"].items():
        source_ids = list(variant["ids"])
        filtered_ids = [
            fixed_id for fixed_id in source_ids
            if fixed_id not in QUEST_SUPPLY_FIXED_IDS
        ]
        expected_rows = AP_EXPECTED_ROWS[name]
        if len(filtered_ids) != expected_rows:
            raise RuntimeError(
                f"AP Bazaar row-count contract failed for {name}: "
                f"{len(filtered_ids)} != {expected_rows}"
            )
        variant["source_expected_rows"] = variant["expected_rows"]
        variant["source_expected_sha256"] = variant["expected_sha256"]
        variant["ids"] = filtered_ids
        variant["expected_rows"] = expected_rows
        variant.pop("expected_sha256", None)
    # Retain exact old AP variants for recognizing/removing installed assets;
    # only "on" is generated for new installs (legacy mode names map to on).
    reference = catalog["variants"]["everything"]
    reference_ids = reference["ids"]
    if not ON_EXCLUDED_FIXED_IDS.issubset(reference_ids):
        raise RuntimeError("RC1 exclusion IDs missing from reference")
    on_ids = [fixed_id for fixed_id in reference_ids if fixed_id not in ON_EXCLUDED_FIXED_IDS]
    if (len(on_ids) != ON_EXPECTED_ROWS or len(set(on_ids)) != ON_EXPECTED_ROWS
            or not set(catalog["vanilla_fixed_ids"]).issubset(on_ids)):
        raise RuntimeError("RC1 Bazaar catalog contract failed")
    catalog["variants"]["on"] = {"mode": 1, "ids": on_ids, "expected_rows": ON_EXPECTED_ROWS}
    return catalog

def load_catalog() -> dict:
    return build_ap_catalog(load_source_catalog())

def normalize_mode(value: str) -> str:
    try:
        number = int(value)
    except ValueError:
        number = None
    if number is not None:
        if number not in MODE_BY_NUMBER:
            raise ValueError(f"unsupported Bazaar mode: {value}")
        return MODE_BY_NUMBER[number]
    value = value.strip().lower()
    aliases = {
        "off": "off",
        "on": "on",
        "true": "on",
        "false": "off",
        "consumables": "on",
        "consumables_ingredients": "on",
        "consumables+ingredients": "on",
        "materials": "on",
        "everything": "on",
    }
    if value not in aliases:
        raise ValueError(f"unsupported Bazaar mode: {value}")
    return aliases[value]

def align16(value: int) -> int:
    return (value + 15) & ~15

def build_item_shop(item_ids: list[int]) -> bytes:
    """Build a complete USR+RSZ ItemShopData file from fixed item IDs."""
    count = len(item_ids)
    chunks: list[bytes] = []

    chunks.append(struct.pack("<4sIIIQQQ", b"USR\0", 0, 0, 0, 48, 48, 48))
    chunks.append(b"\0" * 8)

    instance_count = count + 2
    instance_offset = 52
    data_offset = align16(instance_offset + instance_count * 8)
    chunks.append(struct.pack(
        "<4sIIIIIQQQ",
        b"RSZ\0",
        16,
        1,
        instance_count,
        0,
        0,
        instance_offset,
        data_offset,
        data_offset,
    ))
    chunks.append(struct.pack("<I", count + 1))

    chunks.append(struct.pack("<II", 0, 0))
    for _ in item_ids:
        chunks.append(struct.pack("<II", ROW_HASH, ROW_CRC))
    chunks.append(struct.pack("<II", ROOT_HASH, ROOT_CRC))

    current = 52 + instance_count * 8
    chunks.append(b"\0" * (data_offset - current))

    for index, fixed_id in enumerate(item_ids):
        chunks.append(struct.pack("<iiii", index, int(fixed_id), -1, 1))

    chunks.append(struct.pack("<I", count))
    if count:
        chunks.append(struct.pack("<" + "I" * count, *range(1, count + 1)))

    return b"".join(chunks)

def parse_item_shop(data: bytes) -> list[int]:
    """Read fixed item IDs from the supported ItemShopData shape."""
    if len(data) < 100 or data[:4] != b"USR\0":
        raise ValueError("not a supported USR file")
    data_start = struct.unpack_from("<Q", data, 32)[0]
    if data_start + 52 > len(data) or data[data_start:data_start + 4] != b"RSZ\0":
        raise ValueError("missing embedded RSZ")
    (
        _magic,
        version,
        object_count,
        instance_count,
        userdata_count,
        _reserved,
        instance_offset,
        rsz_data_offset,
        _userdata_offset,
    ) = struct.unpack_from("<4sIIIIIQQQ", data, data_start)
    if version != 16 or object_count != 1 or userdata_count != 0 or instance_offset != 52:
        raise ValueError("unexpected ItemShopData RSZ layout")
    row_count = instance_count - 2
    if row_count < 0:
        raise ValueError("invalid instance count")
    row_start = data_start + rsz_data_offset
    required = row_start + row_count * 16 + 4 + row_count * 4
    if required > len(data):
        raise ValueError("truncated ItemShopData")
    ids: list[int] = []
    for index in range(row_count):
        row_index, fixed_id, story, sale = struct.unpack_from("<iiii", data, row_start + index * 16)
        if row_index != index or story != -1 or sale != 1:
            raise ValueError(f"unexpected row {index}: {(row_index, fixed_id, story, sale)}")
        ids.append(fixed_id)
    return ids

def classify_existing(data: bytes, catalog: dict) -> str | None:
    try:
        ids = parse_item_shop(data)
    except ValueError:
        return None
    for name, variant in catalog["variants"].items():
        if ids == variant["ids"]:
            return name
    return None

def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()

def atomic_write(path: Path, data: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=path.name + ".", suffix=".tmp", dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp_name, path)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise

def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--mode")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--inspect", type=Path)
    parser.add_argument("--force", action="store_true",
                        help="replace an unrecognized existing output file")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    source_catalog = load_source_catalog()
    catalog = build_ap_catalog(source_catalog)

    if args.inspect:
        data = args.inspect.read_bytes()
        variant = classify_existing(data, catalog)
        if variant is None:
            legacy = classify_existing(data, source_catalog)
            if legacy is not None:
                variant = f"legacy_reference:{legacy}"
        print(json.dumps({
            "path": str(args.inspect),
            "bytes": len(data),
            "sha256": sha256(data),
            "variant": variant,
            "rows": len(parse_item_shop(data)) if variant else None,
        }))
        return 0

    if args.mode is None:
        parser.error("--mode is required unless --inspect is used")
    mode = normalize_mode(args.mode)

    if args.output is None:
        parser.error("--output is required unless --inspect is used")

    if mode == "off":
        if not args.output.exists():
            print(json.dumps({"mode": mode, "action": "already_absent", "output": str(args.output)}))
            return 0

        existing = args.output.read_bytes()
        existing_variant = classify_existing(existing, catalog)
        if existing_variant is None:
            legacy = classify_existing(existing, source_catalog)
            if legacy is not None:
                existing_variant = f"legacy_reference:{legacy}"
        if existing_variant is None and not args.force:
            raise RuntimeError(
                "refusing to remove unrecognized ItemShopData.user.3; "
                "disable the conflicting loose-file mod or pass --force explicitly"
            )
        if args.dry_run:
            print(json.dumps({
                "mode": mode,
                "action": "would_remove",
                "previous_variant": existing_variant,
                "previous_sha256": sha256(existing),
                "output": str(args.output),
            }))
            return 0

        args.output.unlink()
        print(json.dumps({
            "mode": mode,
            "action": "remove",
            "previous_variant": existing_variant,
            "previous_sha256": sha256(existing),
            "output": str(args.output),
        }))
        return 0

    variant = catalog["variants"][mode]
    generated = build_item_shop(variant["ids"])
    generated_hash = sha256(generated)
    if len(variant["ids"]) != variant["expected_rows"]:
        raise RuntimeError("catalog row-count contract failed")
    if any(fixed_id in QUEST_SUPPLY_FIXED_IDS for fixed_id in variant["ids"]):
        raise RuntimeError("quest-supply item leaked into AP Bazaar variant")
    if ON_EXCLUDED_FIXED_IDS.intersection(variant["ids"]):
        raise RuntimeError("excluded hunt material leaked into RC1 Bazaar")
    if parse_item_shop(generated) != variant["ids"]:
        raise RuntimeError("generated ItemShopData round-trip contract failed")

    existing_variant = None
    existing_hash = None
    if args.output.exists():
        existing = args.output.read_bytes()
        existing_hash = sha256(existing)
        existing_variant = classify_existing(existing, catalog)
        if existing_variant is None:
            legacy = classify_existing(existing, source_catalog)
            if legacy is not None:
                existing_variant = f"legacy_reference:{legacy}"
        if existing == generated:
            print(json.dumps({
                "mode": mode,
                "action": "already_matching",
                "rows": len(variant["ids"]),
                "bytes": len(generated),
                "sha256": generated_hash,
                "existing_variant": existing_variant,
            }))
            return 0
        if existing_variant is None and not args.force:
            raise RuntimeError(
                "refusing to replace unrecognized ItemShopData.user.3; "
                "disable the conflicting loose-file mod or pass --force explicitly"
            )

    action = "would_write" if args.dry_run else "write"
    if not args.dry_run:
        atomic_write(args.output, generated)

    print(json.dumps({
        "mode": mode,
        "action": action,
        "rows": len(variant["ids"]),
        "bytes": len(generated),
        "sha256": generated_hash,
        "previous_sha256": existing_hash,
        "previous_variant": existing_variant,
        "output": str(args.output),
    }))
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
