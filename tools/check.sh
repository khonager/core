#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
SDK=${RUMBLE_SDK:?Set RUMBLE_SDK to compiler directory}
mkdir -p build/fixtures
"$SDK/kotlinc" src/dev/musicrumble/{Dsp,Media,Trial,Quiz,Lyrics,Playback,Song}.kt tests/*.kt tests/player/*.kt -d build/tests.jar
for entry in dev.musicrumble.QueueTestKt dev.musicrumble.QuizTestKt dev.musicrumble.LyricsTestKt dev.musicrumble.DspTestKt dev.musicrumble.TrialTestKt MediaTestKt dev.musicrumble.FilesKt; do
    java -Xmx150m -cp "build/tests.jar:$SDK/android.jar:$SDK/compiler/kotlin-stdlib-2.1.21.jar" "$entry"
done
tools/fixtures.sh
