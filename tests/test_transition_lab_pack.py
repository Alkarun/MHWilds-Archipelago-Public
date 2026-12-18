from __future__ import annotations

import hashlib
import re
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts/build_transition_lab_pack.py"
LUA = ROOT / "debug_tools/step16_transition_lab.lua"
PRODUCTION_MANIFEST = ROOT / "release_manifest.json"


def _pack():
    version = re.search(
        r'CLIENT_VERSION\s*=\s*"([^"]+)"',
        (ROOT / "client/MHWildsAP.lua").read_text(encoding="utf-8"),
    )
    assert version
    subprocess.run([sys.executable, str(SCRIPT)], cwd=ROOT, check=True)
    name = f"MHWildsAP-TransitionLab-v{version.group(1)}.zip"
    return ROOT / "dist" / name


def test_transition_lab_pack_builds_and_is_reproducible():
    pack = _pack()
    first = pack.read_bytes()
    _pack()
    assert pack.read_bytes() == first
    checksum_path = pack.with_suffix(".zip.sha256")
    checksum, name = checksum_path.read_text(encoding="utf-8").strip().split("  ")
    assert name == pack.name
    assert checksum == hashlib.sha256(first).hexdigest()


def test_transition_lab_is_explicit_opt_in_and_separate_from_rc1():
    pack = _pack()
    with zipfile.ZipFile(pack) as archive:
        names = set(archive.namelist())
        assert names == {
            "reframework/autorun/MHWildsAP_Step16TransitionLab.lua",
            "reframework/autorun/MHWildsAP_Step16TransitionScout.lua",
            "reframework/autorun/MHWildsAP_Step16TransitionInspector.lua",
            "reframework/autorun/MHWildsAP_Step16StoryRailsLab.lua",
            "TRANSITION_LAB_GUIDE.md",
            "COLLECT_TRANSITION_RESULTS.cmd",
            "COLLECT_TRANSITION_RESULTS.ps1",
        }
        lua = archive.read("reframework/autorun/MHWildsAP_Step16TransitionLab.lua").decode()
        assert 'mode = "observe"' in lua
        assert 'TEST_SECONDS = 30' in lua
        assert 'state.multiplier = (mode == "action"' in lua
        assert 'sdk.float_to_ptr(boosted)' in lua
        assert "automatic_30s_timeout" in lua
        assert "STOP all overrides now" in lua
        assert "app.PlayerCommonAction.cNaviMove" in lua
        assert "app.NpcGoaTreeEvaluators.cCheckStoryMoveSpeed_Param" in lua
        assert "requestSkip" in lua
        assert 'test_active("safe_demo")' in lua
        assert 'test_active("fast_travel")' in lua
        assert "SAFE_DEMO_NAMES" in lua
        assert "SAFE_DEMO_SKIP_REQUEST" in lua
        assert "FAST_TRAVEL_SKIP_REQUEST" in lua
        assert 'getter_diagnostics = state.getter_diagnostics' in lua
        assert "run_samples = state.run_samples" in lua
        inspector = archive.read("reframework/autorun/MHWildsAP_Step16TransitionInspector.lua").decode()
        assert "READ ONLY" in inspector
        assert "sdk.float_to_ptr" not in inspector
        assert "sdk.set_native_field" not in inspector
        assert "requestSkip" not in inspector
        assert "app.PlayerCommonActionComponent.acNavigate" in inspector
        assert "_SpeedLv" in inspector
        assert "app.PlayerCommonAction.cPorterRideNPCGeneral" in inspector
        assert "getMasterPlayer" in inspector
        rails = archive.read("reframework/autorun/MHWildsAP_Step16StoryRailsLab.lua").decode()
        assert 'OUT = "MHWildsAP_step16_story_rails.json"' in rails
        assert 'ARM_SECONDS, RUN_SECONDS = 240, 30' in rails
        assert 'mode = "observe"' in rails
        assert "app.PorterDef.SPEED_LV" in rails
        assert "app.NpcDef.SPEED_LV_Fixed" in rails
        assert "sdk.to_int64(retval)" in rails
        assert "sdk.to_ptr(porter_target)" in rails
        assert "return sdk.float_to_ptr(" not in rails
        assert 'p.obj:set_field("_SpeedLv",p.original)' in rails
        assert "automatic_30s_timeout" in rails
        assert 'app.PlayerCommonSubAction.cPorterRideNPCGeneral' in rails
        assert 'state.armed_mode=="porter"' in rails
        assert 'state.armed_mode=="npc"' in rails
        assert 'start_real("porter",key)' in rails
        assert 'start_real("npc","npc_evaluator")' in rails
        assert "no_matching_controller_in_240s" in rails
        assert 'state.mode~="porter"' in rails
        assert "before >= porter_target" in rails
        assert 'if before==nil or before>=npc_target' in rails
        assert 'arm("porter")' in rails and 'arm("npc")' in rails
        assert "ARM A: next forced Seikret" in rails
        assert "ARM B: next NPC speed evaluation" in rails
        assert '"both"' not in rails
        assert "requestSkip" not in rails
        assert "LocationChecks" not in rails
        assert "LocationChecks" not in lua
    assert '"debug_tools/step16_transition_lab.lua"' not in PRODUCTION_MANIFEST.read_text(encoding="utf-8")


def test_transition_lab_local_updater_has_opt_in_and_default_cleanup():
    text = (ROOT / "scripts/update_local_test.ps1").read_text(encoding="utf-8")
    assert "[switch]$InstallStep16TransitionLab" in text
    assert '"MHWildsAP_Step16TransitionLab.lua"' in text
    assert '"MHWildsAP_Step16TransitionInspector.lua"' in text
    assert "debug_tools\\step16_transition_lab.lua" in text
    assert "if ($InstallStep16TransitionLab)" in text


def test_transition_lab_documentation_tracks_real_historical_limitations():
    doc = (ROOT / "docs/TRANSITION_LAB.md").read_text(encoding="utf-8")
    assert "2026-09-30" in doc
    assert "no perceptible speed-up" in doc
    assert "30 seconds" in doc
    assert "no new Archipelago" in doc.lower() or "No new Archipelago" in doc
