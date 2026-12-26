#!/usr/bin/env bash
# A separate package for blind UI tests only. Never distribute the simulator.
set -euo pipefail
cd "$(dirname "$0")/.."
dest=build/simulator
mkdir -p "$dest"/{src/dev/musicrumble,tools}
cp -r res "$dest/"
cp tools/build.sh "$dest/tools/"
cp src/dev/musicrumble/*.kt "$dest/src/dev/musicrumble/"
cp tests/SimulatedMotor.kt.fake "$dest/src/dev/musicrumble/Motor.kt"
sed -i 's/"Blind test"/"Blind test · SIM"/g; s/"Music Rumble"/"Rumble · SIM"/g' "$dest/src/dev/musicrumble/GameActivity.kt"
sed -i '/^        stop()$/a\        android.util.Log.i("RumbleSim", "audio preview requested")' "$dest/src/dev/musicrumble/Media.kt"
sed 's/package="dev.musicrumble"/package="dev.musicrumble.sim"/;s/android:name="\.MainActivity"/android:name="dev.musicrumble.MainActivity"/;s/android:name="\.GameActivity"/android:name="dev.musicrumble.GameActivity"/;s/android:name="\.Playback"/android:name="dev.musicrumble.Playback"/;s/android:label="Music Rumble"/android:label="Rumble Simulator"/' AndroidManifest.xml > "$dest/AndroidManifest.xml"
"$dest/tools/build.sh"
mv "$dest/build/pilot/Music-Rumble.apk" build/Simulator-DO-NOT-DISTRIBUTE.apk
