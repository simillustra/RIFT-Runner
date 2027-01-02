# iOS Release
**Status:** Not configured/validated for release.

Requires macOS/Xcode, matching Godot export templates, Apple signing assets and provisioning profiles. Configure bundle ID, version/build number, capabilities and privacy strings. Validate archive/export, physical-device install, lifecycle, touch and performance. Keep certificates/profiles/private keys out of Git. Slice goal is project/export validation; release readiness needs sign-off.

**D7.6 internal QA:** See [mobile QA runbook](../qa/RR-004-D7.6-MOBILE-QA.md) for staging and authorized Xcode development build. No Apple credentials assumed; no iOS export or device run performed.
