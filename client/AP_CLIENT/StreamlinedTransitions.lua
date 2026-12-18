-- Monster Hunter Wilds Archipelago - RETIRED optional feature (2026-12-16)
-- The user has closed the transition-skip experiments for the first release.
-- Keep this no-op module in the production manifest so installing RC1 OVER an
-- old v0.0.105 safely overwrites the old hook implementation.
-- Existing APWorld 0.0.24 seeds may still set streamlined_transitions=true:
-- this legacy option is intentionally accepted but IGNORED. Do not reinstall
-- Demo, fast-travel, hunt-complete or unsafe enum/float locomotion hooks.
--
-- Full implementation and findings are archived in:
--   research/transition_skip_2026_12_16/StreamlinedTransitions_legacy.lua
--   docs/TRANSITION_ARCHIVE.md
local StreamlinedTransitions = {
    installed = false,
    retired = true,
}

function StreamlinedTransitions.initialize(_ap_core)
    log.info("[MHWildsAP Transitions] RETIRED disabled=true legacy_yaml_ignored=true hooks=0")
end

function StreamlinedTransitions.update()
    -- Deliberate no-op: no runtime hooks, no story/save changes.
end

function StreamlinedTransitions.draw_ui()
    imgui.text("Transitions: disabled (feature retired for this release)")
end

return StreamlinedTransitions
