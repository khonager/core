#!/usr/bin/env bash
# No musical source needed. FilesKt emits deterministic 120 BPM calibration signals.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/fixtures build/text
ffmpeg -hide_banner -loglevel error -y -f lavfi -i smptebars=size=320x320 -frames:v 1 -threads 1 build/calibration.png
for name in Slate.wav Ember.flac Frost.mp3 Moss.wav Quartz.mp3; do
  extra=()
  if [ "$name" = Frost.mp3 ]; then
    extra=(-i build/calibration.png -map 0:a -map 1:v -codec:v copy -disposition:v attached_pic -metadata:s:v comment="Cover (front)")
  fi
  title="${name%.*}"
  ffmpeg -loglevel error -y -stream_loop 8 -f s16le -ar 16000 -i "build/$title.raw" "${extra[@]}" -ac 2 -ar 44100 \
     -metadata title="$title" -metadata artist="Signal Lab" -metadata album="Refractions" "build/fixtures/$name"
done
printf '[00:00.00]Low pulse\n[00:04.00]Twin taps\n[00:08.00]Return to center\n[00:16.00]Four beats\n[00:36.00]High pulse\n' > build/text/Original.lrc
printf '[00:00.20]Impuls tief\n[00:04.05]Doppelimpuls\n[00:08.10]Zur Mitte\n[00:16.10]Vier Schläge\n[00:36.00]Impuls hoch\n' > build/text/Translation.lrc
