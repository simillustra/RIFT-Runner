# RR-004 D7 — Godot 4.4.1 CI remediation

PR #48 CI #217 failed at the Vanguard onboarding contract: assigning a
preloaded hero resource to typed CharacterActor.definition raised an invalid
assignment, followed by a nil actor dereference. The step did not reach
quit() and was cancelled almost six hours later. PRs #49 and #50 reached
the same blocking test.

Load actor scenes, CharacterDefinition and AnimationProfile resources at
runtime with checked casts, after global classes are registered. Do not
preload the scripted hero resources while compiling the builder. Never
dereference a failed actor or profile load; return diagnostics and fail
headless checks explicitly.

All Godot CI invocations run via a 90-second process watchdog, reject runtime
script errors/parse errors/failing assertions even when the engine returns
zero, and have an Actions step timeout of two minutes. The job has a 15-minute
limit; new runs supersede earlier runs for the same ref. Intentional
gameplay validation errors that are not script errors or failed assertions
remain allowed. Existing test coverage and target Godot 4.4.1 are retained.

Check the exact new commit in Actions; a pending/cancelled/failed run cannot
be reported as accepted. Source-only CI still does not test owner FBXs or
visual/device quality.
