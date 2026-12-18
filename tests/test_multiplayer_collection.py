"""Contract checks for two-PC test-archive provenance and version diagnostics."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def test_collector_records_client_versions_and_log_timestamps():
    code = (ROOT / "scripts" / "collect_multi_results.ps1").read_text(encoding="utf-8")
    for field in (
        '"TEST_PACK_VERSION.txt"',
        "MHWildsAP_MULTI_COLLECTION_INFO.json",
        "log_client_version",
        "installed_test_pack_version",
        "client_pack_version_mismatch",
        "log_first_timestamp",
        "log_last_timestamp",
        "log_age_minutes",
        "connected_slot_in_log",
        "multiplayer_scout_event_count",
        "collected_files",
        "missing_files",
    ):
        assert field in code


def test_collector_is_read_only_for_journals():
    code = (ROOT / "scripts" / "collect_multi_results.ps1").read_text(encoding="utf-8")
    assert "ConvertFrom-Json" in code
    assert "Compress-Archive" in code
    assert "Remove-Item" not in code
    assert "MHWildsAP_items.json" in code
    assert "MHWildsAP_quest_checks.json" in code


def test_player2_pack_contains_collector_and_consistency_instructions():
    code = (ROOT / "scripts" / "build_multiplayer_test_pack.py").read_text(encoding="utf-8")
    assert '"scripts" / "collect_multi_results.ps1"' in code
    assert "MHWildsAP_MULTI_COLLECTION_INFO.json" in code
    assert "BOTH runtime versions match" in code
