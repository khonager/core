#!/bin/bash
# Run after flutter build linux --release in apps/core.
set -euo pipefail
umask 077
root=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
app=$root/apps/core
bundle=$app/build/linux/x64/release/bundle
out=${1:-$root/dist}
[[ -x "$bundle/core_app" && -f "$bundle/lib/libapp.so" ]] ||
  { echo "Build Core for Linux x86_64 in apps/core first." >&2; exit 1; }

version=$(awk '/^version: /{print $2; exit}' "$app/pubspec.yaml")
[[ "$version" =~ ^[0-9A-Za-z.+-]+$ ]]
commit=$(git -C "$root" rev-parse HEAD)
epoch=${SOURCE_DATE_EPOCH:-$(git -C "$root" show -s --format=%ct HEAD)}
if [[ -n $(git -C "$root" status --porcelain -- apps/core catalog scripts) ]]; then
  commit+=-dirty
fi
label="Core-$version-${commit:0:12}-Linux-x86_64"
if [[ "$commit" == *-dirty ]]; then label+=-local; fi
mkdir -p -- "$out"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
target=$work/Core-Deck
mkdir -- "$target"
cp -a -- "$bundle"/{core_app,lib,data} "$target/"
install -m755 -- "$root/scripts/install-core-linux.sh" "$target/install.sh"
# CMake can leave absolute build-machine paths in plugin RUNPATH entries.
for plugin in "$target"/lib/*.so; do
  if readelf -d "$plugin" | grep -E '(RUNPATH|RPATH).*\[/' >/dev/null; then
    patchelf --set-rpath "\$ORIGIN" "$plugin"
  fi
done
printf 'Core %s\nSource %s\n' "$version" "$commit" > "$target/VERSION"
if [[ -n ${CORE_OFFLINE_ASSET:-} ]]; then
  [[ -f "$CORE_OFFLINE_ASSET" && ! -L "$CORE_OFFLINE_ASSET" ]] || exit 1
  asset=$(basename -- "$CORE_OFFLINE_ASSET")
  [[ "$asset" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*\.tar\.gz$ ]] || exit 1
  mkdir "$target/offline"
  install -m600 -- "$CORE_OFFLINE_ASSET" "$target/offline/$asset"
  label+=-personal
fi
(
  cd "$target"
  [[ -z $(find . ! -type f ! -type d -print -quit) ]]
  find . -type f ! -path ./SHA256SUMS -print0 |
    LC_ALL=C sort -z | xargs -0 sha256sum > SHA256SUMS
)
tar --sort=name --mtime="@$epoch" --owner=0 --group=0 --numeric-owner \
  -C "$work" -cf - Core-Deck | gzip -n > "$work/$label.tar.gz"
mv -- "$work/$label.tar.gz" "$out/"
(
  cd "$out"
  sha256sum "$label.tar.gz" | tee "$label.tar.gz.sha256"
)
