#!/usr/bin/env bash
# Standalone path for the pilot, without Gradle. See README for the required SDK layout.
set -euo pipefail
cd "$(dirname "$0")/.."
SDK=${RUMBLE_SDK:?Set RUMBLE_SDK to your local compiler directory}
BT="$SDK/bt"
OUT=build/pilot
mkdir -p "$OUT/dex"
"$BT/aapt2" compile --dir res -o "$OUT/res.zip"
"$BT/aapt2" link -I "$SDK/android.jar" --manifest AndroidManifest.xml -o "$OUT/base.apk" "$OUT/res.zip"
"$SDK/kotlinc" src/dev/musicrumble/*.kt -d "$OUT/main.jar"
java -Xmx420m -cp "$SDK/r8.jar" com.android.tools.r8.D8 --min-api 26 --thread-count 2 --lib "$SDK/android.jar" --output "$OUT/dex" "$OUT/main.jar" "$SDK/compiler/kotlin-stdlib-2.1.21.jar"
(cd "$OUT/dex" && zip -q -0 ../base.apk classes.dex)
"$BT/zipalign" -f -p 4 "$OUT/base.apk" "$OUT/aligned.apk"
# Bring a signer outside the source tree, or keep the aligned build unsigned.
if [[ -z "${RUMBLE_KEYSTORE:-}" ]]; then
    echo "Unsigned APK at $OUT/aligned.apk"
    exit 0
fi
"$BT/apksigner" sign --ks "$RUMBLE_KEYSTORE" --ks-key-alias "${RUMBLE_KEY_ALIAS:?Specify your alias}" \
    --ks-pass "file:${RUMBLE_PASSWORD_FILE:?Supply a private password file}" \
    --out "$OUT/Music-Rumble.apk" "$OUT/aligned.apk"
"$BT/apksigner" verify --verbose --print-certs "$OUT/Music-Rumble.apk"
"$BT/aapt" dump permissions "$OUT/Music-Rumble.apk"
