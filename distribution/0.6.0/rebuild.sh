#!/bin/bash
set -eu -o pipefail
umask 022
d="$PWD/distribution/0.6.0"
base="$1"
out="$PWD/out"
folder=ShadowStrikeArena-Linux
release=ShadowStrikeArena-0.6.0-Linux-x86_64.tar.gz
echo "a679d057f502332e7dc8c7068f0d14d1e7de15afb43adc98994c8819e5439064  $base" | sha256sum -c -
(cd "$d";echo '3d2df0da2258d5518171ddf7e27bfe87ccb7060507bc78876c60386c8e709ff0  companions.zst
8ce2433cb39682516fc9a2ef0d4b31c081b2f01f55905fd84e4fd3c895298978  pack.zst'|sha256sum -c -)
mkdir "$out"
tar -Oxzf "$base" "$folder/ShadowStrikeArena.pck" > "$out/base.pck"
tar --zstd -xf "$d/companions.zst" -C "$out"
tar -xzf "$base" -C "$out" "$folder/ShadowStrikeArena.x86_64"
zstd -q -d --patch-from="$out/base.pck" --long=26 "$d/pack.zst" -o "$out/$folder/ShadowStrikeArena.pck"
chmod 0644 "$out/$folder/ShadowStrikeArena.pck"
chmod 0755 "$out/$folder/ShadowStrikeArena.x86_64"
(cd "$out";sha256sum -c "$d/files.sha256";test "$(find "$folder" -type f|wc -l)" -eq 16)
bash "$d/pack.sh" "$out" "$out/$release"
echo "9d3100d7a60a0830458041ecc35b172ff1edc620ddea5c43117b8ad99e758588  $out/$release" | sha256sum -c -
test "$(stat -c %s "$out/$release")" -eq 40637610
