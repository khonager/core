# Android upgrade verification

The APKs and signing key are deliberately absent. A successful source build alone cannot qualify the frozen 0.3 candidate for distribution.

## Local test of the frozen APKs

Use Linux with KVM, FFmpeg, Python 3.10+, a JDK, Kotlin CLI and an Android SDK with the command-line tools, platform tools, emulator and Build Tools 36. Use a fresh English AOSP profile with no personal data. Set ANDROID_HOME to the local SDK and put sdkmanager on PATH. Run the following from the unpacked kit. Supply private paths to the two exact APKs via OLD_APK and NEW_APK. The verifier never reads a keystore.

```sh
set -eu
test -r "$OLD_APK" && test -r "$NEW_APK"
sha256sum -c sources.sha256
unzip -q Music-Rumble-v0.2-Source.zip
unzip -q Music-Rumble-v0.3-Source.zip
(cd gates && python3 -m unittest -v test_harness)
bash gates/fixtures.sh Music-Rumble-v0.2 Music-Rumble-v0.3 probes
sdkmanager 'platform-tools' 'build-tools;36.0.0' 'emulator' 'system-images;android-30;default;x86_64'
bash gates/emulator.sh --old "$OLD_APK" --new "$NEW_APK" \
    --fixtures probes/build/fixtures --out evidence
```

For a second run choose an unused evidence directory. The launcher creates its own temporary AVD, checks the serial and stops only its own process. Set RUMBLE_EMULATOR_PORT to an unused even emulator port if 5592 is in use. For a standalone fresh test AVD use the command below instead of emulator.sh. Do not use a personal or shared emulator.

```sh
python3 gates/gate.py --serial "$TEST_EMULATOR_SERIAL" --tools "$ANDROID_HOME/build-tools/36.0.0" \
    --old "$OLD_APK" --new "$NEW_APK" --fixtures probes/build/fixtures --out evidence
```

The driver refuses a phone, an existing Music Rumble installation or nonempty Downloads. It sets animation and screen timeout settings on the throwaway emulator. It installs 0.2, drives the picker twice, saves an ordered playlist, verifies five actual lab clips, adjusts strength and confirms a cold start. It then installs 0.3 with adb install -r, checks the UID, opens the Flutter launcher, verifies playback and seek, attaches two local LRC files, tests queue jump, background and locked media transport, resumes and imports a sixth file in Flutter. It checks the old lab and calibration, validates six-second timelines, prepares a playlist twice, and when a vibrator is reported, attempts a blind choice followed by explicit audio playback and anonymous export. It uses UIAutomator, media session and audio activity checks. Navigation assumptions require a 720 × 1560 English AOSP screen at 320 dpi with an unlocked profile.

## Interpreting a result

- Exit 0 plus `releaseGate: true` in evidence/gate.json applies only to the checksum-pinned release pair. Inspect captures before deciding to distribute.
- Exit 3 records a missing vibrator after checking the disabled test controls. This does not pass the scored path. Android virtual devices can expose no vibration service. A device reporting support still cannot measure a human's perception or confirm physical motion.
- Every other nonzero exit is a failed or incomplete check. The last completed step and a private screenshot aid diagnosis. Android image revisions can change picker labels and accessibility output. Inspect failures instead of suppressing assertions.
- A run with `--test-signed` verifies a separate pair of test builds and cannot mark the release gate true. No runner stores the temporary signing key. The real signing identity stays outside the kit.

## Optional Actions smoke test

Coordinate branch ownership with the Core maintainer first. The workflow in this kit accepts a push only to `qa/rumble-host-check` and requests read-only repository access on a standard public Ubuntu runner. Use an isolated tree containing only the kit. Never paste the candidate APK, a private key or test captures into that branch. Do not merge the workflow into any release branch. Its only outputs are runner checks and a JSON summary. It has no publish step and uploads no executable, screenshots or device logs. A hosted run is optional and requires a public repository approved for this use with free standard Actions minutes.

The hosted path compiles 0.2 and 0.3 from the two sanitized source archives. It removes the old manifest package attribute for Android Gradle Plugin 8, aligns the old Java target with Kotlin (17), and enables the Kotlin plugin already declared in the Flutter template, only in temporary CI copies. The runner creates one temporary test key for both APKs. Even a successful hosted job does not validate the frozen signatures or binaries.

## Baseline evidence

The local run compiled both signal processors from the independently extracted archives. It checked full PCM and every pulse time, duration, strength and tone for 25 patterns. Its serialized SHA-256 was `b4568c4d323448110546e6b357799e7825c179d9e4e8bd410bf04829bd28ce19`. All five generated audio fixtures and both timed text files were byte-identical to the previous local probes. The original APK fingerprints and signatures were checked separately. No device or Actions run is claimed by this kit.

The Actions-only, test-signed observer uses Android Instrumentation to read
the active test UI during playback. It runs after the clean-emulator check,
requests no app permissions, and belongs to a separate test application.
Its in-memory frames are local to the disposable runner. No capture is uploaded.
The frozen APK pair is never an input to this public workflow.
