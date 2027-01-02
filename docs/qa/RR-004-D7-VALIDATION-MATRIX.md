# RR-004 D7 — Validation Evidence Matrix

**Current status:** Vanguard, Phantom and Cipher owner-supplied local asset packs passed Godot 4.4.1 headless rig checks and D7.5 directional/actual playback checks; rendered visual/device evidence remains open. Source assets are not tracked.
**Automated baseline:** `tests/animation_rig_validation_test.gd` validates graph wiring with empty fixture clips. `tests/animation_production_rig_validator_d7_test.gd` validates the production rig validator against a synthetic Skeleton3D fixture; neither test is visual proof.

**Asset validation tooling:** `game/scripts/characters/animation_rig_validator.gd` checks imported rig ownership, AnimationPlayer root resolution, profile/rig ID compatibility, clip availability/duration, animation track node paths and Skeleton3D bone references.

## Hero asset validation

| Hero | Production rig | Skeleton/retargeting | Required clips | Visual transitions | Result / evidence |
|---|---|---|---|---|---|
| Vanguard | Supplied locally; FBX imported | 70 matching bones; hierarchy/pose track validation passed locally | 22 real clips + move alias | Not tested | D7.2 and D7.5 local 4.4.1 headless pass; visual/licensing pending |
| Phantom | Supplied locally; FBX imported | 67 matching bones; hierarchy/pose track validation passed locally | 22 required + 2 extra real clips + move alias | Not tested | D7.3 and D7.5 local 4.4.1 headless pass; visual/licensing pending |
| Cipher | Supplied locally; FBX imported | 65 target bones; limited rest-relative retargeting of 67-bone reused clips; two explicitly approved source-only eye leaves | 22 required + 2 extra clips + move alias; Phase Shift excluded | Not tested | D7.4 and D7.5 local 4.4.1 headless pass; visual/licensing pending |

## Device validation

| Target | Device / OS | Build commit | Renderer | FPS / frame-time | Memory | Result / evidence |
|---|---|---|---|---|---|---|
| Android low/mid tier | Not recorded | — | — | — | — | Not tested |
| Android high tier | Not recorded | — | — | — | — | Not tested |
| iOS | Not recorded | — | — | — | — | Not tested |

## Required capture notes

For every run, record:
- Device model, SoC/GPU, RAM and OS version.
- Build commit SHA, Godot version, renderer and display refresh rate.
- Average FPS and observed frame-time spikes during idle, directional movement and jump/landing transitions.
- Memory observations and any thermal throttling.
- Missing resources, animation warnings, skeleton/retargeting defects and visual artifacts.
- Link to screenshots/video and tester/date.

## Automated checks versus manual evidence

The D7 CI test validates that the three profiles resolve against a known AnimationPlayer clip library and that their generated state-machine graphs reference available clips. It does not load production assets or simulate a rendered character. Manual hero and device rows must remain open until evidence is attached.

D7.5 adds actual AnimationTree playback tests with animated skeleton fixtures in CI and an explicit owner-only real-pack mode. Local real-pack headless checks passed across all three heroes; see [D7.5 evidence](../backlog/RR-004-D7.5-directional-transitions.md). The preview is not rendered acceptance.
