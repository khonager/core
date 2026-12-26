#!/usr/bin/env bash
# Inputs are extracted sanitized source folders. The third argument is a new working directory.
set -euo pipefail
old=$(realpath "$1")
new=$(realpath "$2")
here=$(cd "$(dirname "$0")" && pwd)
mkdir "$3"
work=$(realpath "$3")
dsp="$new/android/app/src/main/kotlin/dev/musicrumble"
for name in Dsp Clip Catalog Motor Media Song Quiz Playback Lyrics Trial; do
    cmp "$old/src/dev/musicrumble/$name.kt" "$dsp/$name.kt"
done
make_one() {
    local src=$1 dest=$2
    "${KOTLINC:-kotlinc}" "$src" "$here/Probe.kt" -d "$work/$dest.jar"
    if [[ -n "${KOTLIN_STDLIB:-}" ]]; then
        java -Xmx150m -cp "$work/$dest.jar:$KOTLIN_STDLIB" dev.musicrumble.ProbeKt "$work/$dest"
    else
        kotlin -J-Xmx150m -cp "$work/$dest.jar" dev.musicrumble.ProbeKt "$work/$dest"
    fi
}
make_one "$old/src/dev/musicrumble/Dsp.kt" old
make_one "$dsp/Dsp.kt" build
cmp "$work/old/patterns.bin" "$work/build/patterns.bin"
echo "PASS identical PCM, event timing, strength and tone for 25 patterns"
(cd "$work" && sha256sum build/patterns.bin)
# Run the exact generator in an isolated scratch directory.
mkdir "$work/tools"
cp "$new/tools/fixtures.sh" "$work/tools/"
bash "$work/tools/fixtures.sh"
cp "$work"/build/text/*.lrc "$work/build/fixtures/"
ffmpeg -loglevel error -nostdin -i "$work/build/fixtures/Slate.wav" -t 24 -map_metadata -1 -metadata title=Silver -metadata artist="Signal Lab" -metadata album=Refractions "$work/build/fixtures/Silver.wav"
echo "PASS created six diagnostic files and paired timed labels"
