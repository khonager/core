#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C TZ=UTC
version=1.7.0-dev.1
linux=OddShift-$version-Linux-x86_64.tar.gz
windows=OddShift-$version-Windows-x86_64.zip
tarball=OddShift-1.6.0-Linux-x86_64.tar.gz
zipfile=OddShift-1.6.0-Windows-x86_64.zip
mkdir -p out
sha256sum -c <<'CHECK'
a196b43e4af7b9a03db6b1046ae285d401f81a887b2e366c8ce819c8231a5b46  OddShift-1.6.0-Linux-x86_64.tar.gz
ecd2be25fa20302960cd228f2d4ffd4ca62ac7cbac69bdb848946f23561d1b6d  OddShift-1.6.0-Windows-x86_64.zip
bf514b69ff47994a21478e24c957a6e8afbab4fcb98d6f36a4bad37e6e4036d6  distribution/odd-17.tar.zst
CHECK
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
gzip -dc "$tarball" > "$work/base.tar"
zstd -dq --long=28 --patch-from="$work/base.tar" distribution/odd-17.tar.zst -o "$work/new.tar"
gzip -nc -6 "$work/new.tar" > "out/$linux"
echo "f28aad50921a057f76fd0162763bfe0d2d98b788467fc1fba542539fd25b1a3a  out/$linux" | sha256sum -c -
tar -xf "$work/new.tar" -C "$work"
unzip -q "$zipfile" 'OddShift-Windows/OddShift.exe' -d "$work"
dest="$PWD/out/$windows"
(
  cd "$work"
  files=(OddShift.pck README.md Godot-License.txt Godot-Notices.txt OFL-Barlow.txt OFL-Montserrat.txt)
  for file in "${files[@]}"; do cp "OddShift-Linux/$file" OddShift-Windows/; done
  cd OddShift-Windows
  echo "f248b012f279b31e37153ec3e81b1905501889dec55edcc25ccb51726de39eb6  OddShift.pck" | sha256sum -c -
  chmod 644 OddShift.exe "${files[@]}"
  touch -d '2026-12-30 03:37:56 UTC' OddShift.exe "${files[@]}"
  cd ..
  zip -X -q -6 "$dest" OddShift-Windows/{OddShift.exe,OddShift.pck,README.md,Godot-License.txt,Godot-Notices.txt,OFL-Barlow.txt,OFL-Montserrat.txt}
)
(cd out && sha256sum -c ../distribution/odd-17.sha256)
