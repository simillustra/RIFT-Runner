# RR-004 — Animation Framework Technical Design

**Status:** D1-D6 implementation merged; D7 automated validation baseline merged; production rig, visual/device sign-off outstanding  
**Engine:** Godot 4.4.1 · Typed GDScript  
**Dependency:** RR-003 movement state contract

## Decisions

1. Use Godot AnimationTree for runtime blending and AnimationPlayer for clip playback.
2. Use a shared CharacterAnimationController Node for runtime orchestration.
3. Use typed AnimationProfile Resources for semantic clip mappings, rig compatibility identifiers and per-hero tuning.
4. Animation is presentation only. It never applies movement, damage, hit confirmation, cooldowns or authoritative landing.
5. Do not assume a production rig, skeleton hierarchy, retargeting setup or third-party animation pack.
6. Expose movement through a read-only typed contract.
7. Animation is local and deterministic; no network or AI dependencies.

## Runtime scene composition

```text
CharacterActor (CharacterBody3D)
├── CollisionShape3D
├── VisualPlaceholder (or imported VisualRoot)
├── MovementController
└── AnimationIntegration (optional rig adapter)
    └── CharacterAnimationControllerRuntime (created only when rig dependencies exist)
```

The rig's AnimationPlayer and AnimationTree may be siblings under the actor or configured through exported NodePaths. A missing rig is supported, not fatal.

## Component contracts

### CharacterMovementController
Owns authoritative velocity, grounded state, lane/free movement and movement mode. Exposes a detached CharacterAnimationState snapshot.

### CharacterAnimationIntegration
- Resolves MovementController, AnimationTree, AnimationPlayer and AnimationProfile once in _ready().
- If both animation nodes are absent, stays disabled silently; CharacterActor and movement load normally.
- If rig setup is partial or required configuration is missing, emits an actionable warning and remains disabled.
- When configured, creates and owns a CharacterAnimationController and assigns typed references.
- Never mutates CharacterBody3D or movement state.

### CharacterAnimationController
Reads the movement snapshot, converts world planar velocity into actor-local blend coordinates, selects semantic animation states, and writes only AnimationTree parameters/playback.

### AnimationProfile
A typed Resource mapping semantic states to clip identifiers, fallback clip and locomotion/playback tuning. Profiles contain data, not executable gameplay logic.

## Hero profile assets

- `vanguard_profile.tres`
- `phantom_profile.tres`
- `cipher_profile.tres`

Each hero profile shares the same semantic state and graph contract while retaining a distinct profile ID, rig profile ID and independently tunable locomotion parameters. Initial numeric values are balancing placeholders until D7 visual/device review.

Current resources intentionally reference the canonical clip IDs `idle`, `move`, `rising`, `falling`, and `landing`. Production animation clips, production skeletons and retargeting compatibility are not yet verified. The rig profile IDs are compatibility labels, not proof that matching skeletons exist.

## Fallback behavior

- No AnimationTree and no AnimationPlayer: integration remains disabled silently; CharacterActor and movement load normally.
- Partial rig configuration: integration remains disabled with one warning.
- Missing movement provider or profile: integration remains disabled with one warning.
- Missing production Skeleton3D/model: actor remains playable; visual quality is not implied by headless tests.
- No per-frame resource loading, filesystem scans or remote calls.

## Validation strategy

- Resource and graph tests validate profile mappings and centralized graph paths.
- D4 controller tests validate state selection and playback behavior.
- D5 integration tests validate actor loading with and without animation nodes, adapter wiring and movement-state immutability.
- D6 tests load and validate all three hero profile resources and check unique profile/rig identifiers.
- D7 automated asset-contract tests validate each hero profile against an AnimationPlayer fixture and verify generated graph clip references.
- D7 production rig validator checks imported Skeleton3D ownership, AnimationPlayer root, clip duration, animation track paths and bone references.
- D7 manual visual/device evidence is tracked in `docs/qa/RR-004-D7-VALIDATION-MATRIX.md`; empty fixture clips are not visual proof.

## Milestones

| Milestone | Output | Gate |
|---|---|---|
| D1 Interface | Read-only movement snapshot and tests | RR-003 regression tests pass |
| D2 Profile | AnimationProfile and validator | Mapping tests pass |
| D3 Graph | AnimationTree state machine and parameter constants | Fixture paths resolve |
| D4 Controller | Typed controller and locomotion mapping | Headless state tests pass |
| D5 Integration | Animation-ready actor and no-rig fallback | Actor loads with/without rig |
| D6 Hero profiles | Vanguard, Phantom, Cipher profiles | All profiles validate |
| D7 Validation | Asset-contract CI plus production visual/device evidence | RR-004 acceptance checklist satisfied |

## D7.2 production onboarding

The opt-in `VanguardRigBuilder` assembles the base actor from the owner-supplied local rig. It validates the complete source set, copies/remaps skeletal pose tracks, normalizes horizontal hips translation, and installs a production-only profile. Shared graph direction points use explicit mappings when present and the canonical move fallback otherwise. See [D7.2](../backlog/RR-004-D7.2-vanguard-integration.md).

## D7.3 shared hero assembly

`HeroRigBuilder` now owns the same-rig assembly contract used by both hero wrappers. The standard 22 required clip paths and hero-specific optional paths are explicit; duplicate basenames in different directories may map to distinct clip IDs. Vanguard and Phantom keep independent production profiles. See [D7.3](../backlog/RR-004-D7.3-phantom-integration.md).

## D7.4 constrained pose retargeting

Cipher uses the shared hero builder with an explicit rest-relative retarget policy for its 65-bone model and reused 67-bone clips. Only two named source-only eye leaves are permitted; the target hierarchy must otherwise match. The copied pose keys are converted between rest frames, and authoritative movement remains untouched. Vanguard and Phantom preserve same-rig copy behavior. See [D7.4](../backlog/RR-004-D7.4-cipher-integration.md).
