#!/bin/bash
# From apps/core: bash tool/dmg/build.sh /absolute/Core.app /absolute/Core.dmg
# Requires macOS, Xcode command line tools, and Python 3.12 on PATH.
set -euo pipefail
if [[ $# != 2 || $1 != /*/Core.app || ! -d $1 || -L $1 || $2 != /*.dmg || -e $2 || -L $2 ]]; then
  echo 'Expected absolute paths to a real Core.app and a new output.dmg' >&2
  exit 2
fi
app=$1
output=$2
here=$(cd "$(dirname "$0")" && pwd -P)
[[ $(uname -s) == Darwin ]] || { echo 'macOS is required' >&2; exit 2; }
python3 -c 'import sys; sys.exit(0 if sys.version_info[:2] == (3,12) else "Use Python 3.12")'
work=$(mktemp -d "${TMPDIR:-/tmp}/core-dmg.XXXXXXXX")
work=$(cd "$work" && pwd -P)
volume="$work/mounted"
mkdir "$volume"
mounted=false
detach() {
  if [[ $mounted == true ]]; then
    hdiutil detach "$volume" || return 1
    mounted=false
  fi
}
trap detach EXIT

python3 -m venv "$work/python"
python="$work/python/bin/python"
"$python" -m pip install --disable-pip-version-check --require-hashes --only-binary=:all: \
  --no-deps -r "$here/requirements.txt"
check() { "$python" -I "$here/layout.py" "$@" "$work"; }
check source "$app"
xcrun swift "$here/background.swift" "$work"
tiffutil -cathidpicheck "$work/background.tiff" "$work/background@2x.tiff" \
  -out "$work/Core.tiff"

# Assign Finder's background alias on the image itself, retaining its catalog IDs.
hdiutil create -size 192m -fs HFS+ -volname 'Install Core' -format UDRW "$work/edit.dmg"
hdiutil attach -nobrowse -noautoopen -readwrite -mountpoint "$volume" "$work/edit.dmg"
mounted=true
ditto "$app" "$volume/Core.app"
ln -s /Applications "$volume/Applications"
mkdir "$volume/.background"
cp "$work/Core.tiff" "$volume/.background/Core.tiff"
check layout "$volume"
detach
hdiutil convert "$work/edit.dmg" -format UDZO -imagekey zlib-level=9 -o "$work/checked.dmg"
hdiutil verify "$work/checked.dmg"
mkdir -p "$volume"
hdiutil attach -nobrowse -noautoopen -readonly -mountpoint "$volume" "$work/checked.dmg"
mounted=true
check verify "$volume"
detach
# Publish only a verified image and never overwrite another release.
"$python" -I - "$work/checked.dmg" "$output" <<'PY'
import hashlib, shutil, sys
from pathlib import Path
source, output = map(Path, sys.argv[1:])
with source.open("rb") as src, output.open("xb") as dst:
    shutil.copyfileobj(src, dst)
if source.read_bytes() != output.read_bytes():
    raise SystemExit("Output differs from the verified disk image")
print(hashlib.sha256(output.read_bytes()).hexdigest(), output)
PY
