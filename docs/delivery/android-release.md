# Android Release
**Status:** Not configured/validated for release.

Pin Android SDK, build-tools and JDK compatible with Godot; install matching export templates; define package ID, version, orientation, permissions and ABIs. Store keystore/password in secure CI secrets. Install on device matrix and validate launch, resume, touch, audio and performance. Review Play policies, privacy disclosures and store assets. Never commit keystores.

**D7.6 internal QA:** See [mobile QA runbook](../qa/RR-004-D7.6-MOBILE-QA.md). Private debug preset and isolated staging implemented; actual APK export remains blocked on local SDK/template setup. No release preset or signing material configured.
