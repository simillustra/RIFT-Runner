# RR-004 Animation Design

**Status:** Technical design baseline; implementation not yet complete  
**Engine:** Godot 4.4.1  
**Primary reference:** [RR-004 Technical Design](../architecture/RR-004-TECHNICAL-DESIGN.md)

## Principles

- Animation is presentation, never gameplay authority.
- CharacterMovementController owns physical movement and exposes read-only state.
- CharacterAnimationController consumes that state and drives AnimationTree.
- AnimationProfile Resources map semantic states to hero-specific clips and tuning.
- Missing optional rig assets must not block offline gameplay.
- Animation markers may notify audio/VFX but cannot cause damage, jump success, landing or ability execution.

## Semantic states

Idle, Start, Move, Stop, JumpStart, Rising, Falling, Landing and HitReact are the initial states. Sprint is an extension point only; RR-003 does not currently expose authoritative sprint state.

## Blend convention

The locomotion BlendSpace2D uses actor-local planar velocity. X negative/positive means left/right; Y positive/negative means forward/backward. Actual velocity, not raw input intent, drives blending so collisions and braking are represented.

## Hero profiles

Vanguard, Phantom and Cipher use the shared controller and separate AnimationProfile resources. Separate production profiles map supplied directional clips. Source asset rights and rendered quality remain pending.

## Validation

See the technical design for movement contract, state graph, fallback rules, test matrix and milestones. Supplied local rig packs have been verified headlessly; their source files are intentionally not committed. Rendered and device evidence remains required.

## D7.5 directional playback

Runtime Move blends in the five-point diamond: velocity magnitude relative to reference speed weights idle versus locomotion, diagonals preserve their component ratio, and actual Tree playback is advanced at the bounded profile rate. Normal transitions crossfade; a newly authoritative state can interrupt an in-flight fade to avoid stale state playback. See [D7.5 implementation and evidence](../backlog/RR-004-D7.5-directional-transitions.md) for the preview and limitations.
