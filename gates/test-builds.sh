#!/usr/bin/env bash
# CI only. Work on the extracted, transient copies inside an isolated job.
set -euo pipefail
test "${GITHUB_ACTIONS:-}" = true
test "${GITHUB_REF:-}" = refs/heads/qa/rumble-host-check
sdk="$ANDROID_HOME/build-tools/36.0.0"
base="$PWD"
old="$base/Music-Rumble-v0.2"
new="$base/Music-Rumble-v0.3"
# AGP 8 infers the namespace from Gradle.
sed -i 's/ package="dev.musicrumble"//' "$old/AndroidManifest.xml"
# Match Kotlin's JVM 17 bytecode in this extracted AGP 8 test project.
cat >> "$old/build.gradle.kts" <<'CONFIG'

android.compileOptions {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}
CONFIG
curl -fsSL --retry 2 https://services.gradle.org/distributions/gradle-8.13-bin.zip -o "$RUNNER_TEMP/gradle.zip"
sum=$(curl -fsSL https://services.gradle.org/distributions/gradle-8.13-bin.zip.sha256)
echo "$sum  $RUNNER_TEMP/gradle.zip" |sha256sum -c -
unzip -q "$RUNNER_TEMP/gradle.zip" -d "$RUNNER_TEMP"
"$RUNNER_TEMP/gradle-8.13/bin/gradle" --no-daemon --max-workers 2 -p "$old" assembleRelease &
old_build=$!
# This Flutter template disables built-in Kotlin, so apply its declared Android plugin in CI.
sed -i '/^    id("com.android.application")/a\    id("org.jetbrains.kotlin.android")' "$new/android/app/build.gradle.kts"
sed -i 's/-Xmx8G/-Xmx4G/' "$new/android/gradle.properties"
(cd "$new";chmod +x android/gradlew;flutter pub get;flutter test --no-pub --reporter expanded;flutter build apk --release --no-pub --target-platform android-x64)
wait "$old_build"
old_apk=$(find "$old/build/outputs/apk/release" -name '*.apk' |head -n1)
new_apk=$(find "$new/build/app/outputs/apk/release" -name '*.apk' |head -n1)
# Build an independent permission-free reader for the transient UI test profile.
reader="$RUNNER_TEMP/probe"
jar="$ANDROID_HOME/platforms/android-36/android.jar"
mkdir -p "$reader/classes"
cat > "$reader/AndroidManifest.xml" <<'END'
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="qa.rumble">
    <uses-sdk android:minSdkVersion="30" android:targetSdkVersion="30"/>
    <application android:testOnly="true" android:allowBackup="false"/>
    <instrumentation android:name="qa.rumble.Observe" android:targetPackage="qa.rumble"/>
</manifest>
END
javac --release 11 -cp "$jar" -d "$reader/classes" gates/Observe.java
"$sdk/d8" --lib "$jar" --min-api 30 --output "$reader" "$reader/classes/qa/rumble/Observe.class"
"$sdk/aapt2" link -I "$jar" --manifest "$reader/AndroidManifest.xml" -o "$reader/probe.apk"
(cd "$reader" && zip -q probe.apk classes.dex)
# Single-job signing key, no repository secrets or release keystore.
umask 077
keys=$(mktemp -d)
trap 'rm -rf -- "$keys"' EXIT
export QA_PASS
QA_PASS=$(openssl rand -hex 24)
keytool -genkeypair -keystore "$keys/temp.p12" -storepass:env QA_PASS -keypass:env QA_PASS -alias test \
    -dname 'CN=Ephemeral Android UI Test' -validity 2 -keyalg RSA -keysize 2048 >/dev/null
sign_one() {
    "$sdk/apksigner" sign --ks "$keys/temp.p12" --ks-pass env:QA_PASS --v4-signing-enabled false --out "$RUNNER_TEMP/$1.apk" "$2"
}
sign_one old "$old_apk"
sign_one new "$new_apk"
sign_one observer "$reader/probe.apk"
unset QA_PASS
