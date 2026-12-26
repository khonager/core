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
changes=$(git -C "$root" status --porcelain -- apps/core catalog scripts)
if [[ -n "$changes" ]]; then
  commit+=-dirty
fi
label="Core-$version-${commit:0:12}-Linux-x86_64"
if [[ "$commit" == *-dirty ]]; then label+=-local; fi
# Only CI's clean, generic build gets a release version.
if [[ -n ${CORE_LINUX_RUN_NUMBER:-} ]]; then
  [[ "$CORE_LINUX_RUN_NUMBER" =~ ^[1-9][0-9]*$ && "$version" =~ ^[0-9]+[.][0-9]+[.][0-9]+[+][0-9]+$ &&
     "$commit" =~ ^[0-9a-f]{40}$ && "$commit" == "${GITHUB_SHA:-}" &&
     -z ${CORE_OFFLINE_ASSET:-} && -z ${CORE_OFFLINE_DIR:-} ]] ||
    { echo "Refusing to package an unverified or personal CI build." >&2; exit 1; }
  version="${version%%+*}-dev.$CORE_LINUX_RUN_NUMBER"
  label="Core-$version-Linux-x86_64"
fi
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
fi
if [[ -n ${CORE_OFFLINE_DIR:-} ]]; then
  # Check the catalog in the actual Flutter bundle, even if the checkout moved on.
  python3 -I - "$CORE_OFFLINE_DIR" "$target" <<'PYTHON'
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import sys

source, target = map(Path, sys.argv[1:])
if any(p.is_symlink() for p in (source, *source.parents)):
    sys.exit("Offline directory paths cannot contain symlinks.")
catalog = target / "data/flutter_assets/assets/catalog.json"
allowed = {}
for project in json.loads(catalog.read_text(encoding="utf-8")):
    spec = project.get("linuxX64")
    if not isinstance(spec, dict) or spec.get("schema") != 1:
        continue
    entries = []
    if "iconDigest" in spec and re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_-]*", project["id"]):
        entries.append((project["id"] + ".png", None, spec["iconDigest"]))
    native = spec.get("nativeZip")
    if isinstance(native, dict) and "localDigest" in native:
        name, size = native["name"], native.get("localSize", native["size"])
        if not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_.-]*-Linux-x86_64\.zip", name) or type(size) is not int or size <= 0:
            sys.exit("Invalid offline ZIP specification.")
        entries.append((name, size, native["localDigest"]))
    for name, size, digest in entries:
        if name in allowed or not re.fullmatch(r"sha256:[0-9a-f]{64}", digest):
            sys.exit("Ambiguous or invalid offline asset specification.")
        allowed[name] = size, digest

dest = target / "offline"
dest.mkdir(exist_ok=True)
directory = os.open(source, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
names = os.listdir(directory)
if not names:
    sys.exit("Offline asset directory is empty.")
for name in names:
    if name not in allowed or not stat.S_ISREG(os.stat(name, dir_fd=directory, follow_symlinks=False).st_mode):
        sys.exit(f"Unapproved offline entry {name!r}.")
    size, digest = allowed[name]
    fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=directory)
    with os.fdopen(fd, "rb") as src, (dest / name).open("xb") as out:
        info = os.fstat(fd)
        expected = info.st_size if size is None else size
        if not stat.S_ISREG(info.st_mode) or info.st_size != expected or (size is None and not 0 < expected <= 256 * 1024):
            sys.exit(f"Invalid offline asset size for {name!r}.")
        sha = hashlib.sha256()
        while chunk := src.read(1024 * 1024):
            if out.tell() + len(chunk) > expected:
                sys.exit(f"Offline asset changed during packaging {name!r}.")
            sha.update(chunk)
            out.write(chunk)
        if out.tell() != expected or "sha256:" + sha.hexdigest() != digest:
            sys.exit(f"Offline asset mismatch for {name!r}.")
os.close(directory)
PYTHON
fi
if [[ -d "$target/offline" ]]; then label+=-personal; fi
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
