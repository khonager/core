#!/bin/bash
# Disposable macOS runner only. Never replace an installed app.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && $(uname -s) == Darwin && $# == 1 ]] || exit 64
image=$1
mount=$(mktemp -d "${RUNNER_TEMP:?}/core-test.XXXXXXXX")
hdiutil verify "$image"
hdiutil attach -nobrowse -noautoopen -readonly -mountpoint "$mount" "$image"
trap 'hdiutil detach "$mount"' EXIT
[[ $(readlink "$mount/Applications") == /Applications ]]
[[ -d "$mount/Core.app" && ! -L "$mount/Core.app" ]]
mkdir -p "$HOME/Applications"
for dest in /Applications "$HOME/Applications"; do
  [[ -w $dest && ! -L $dest && ! -e "$dest/Core.app" && ! -L "$dest/Core.app" ]]
  ditto "$mount/Core.app" "$dest/Core.app"
  diff -qr "$mount/Core.app" "$dest/Core.app"
  bash tool/dmg/launch.sh "$dest/Core.app"
done
