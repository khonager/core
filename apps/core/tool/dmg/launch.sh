#!/bin/bash
# Run on a fresh macOS CI runner after copying the mounted DMG's app with ditto.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && $(uname -s) == Darwin && $# == 1 ]] || exit 64
app=$1
[[ "$app" == /Applications/Core.app || "$app" == "$HOME/Applications/Core.app" ]] || exit 64
[[ -d "$app" && ! -L "$app" && -x "$app/Contents/MacOS/Core" ]]
attributes=$(/usr/bin/xattr "$app")
if grep -qx com.apple.quarantine <<<"$attributes"; then
  echo "Unexpected quarantined install. Refusing to launch." >&2
  exit 1
fi
/usr/bin/codesign --verify --strict --deep --all-architectures "$app"
/usr/bin/lipo "$app/Contents/MacOS/Core" -verify_arch arm64 x86_64
[[ $(/usr/sbin/sysctl -in sysctl.proc_translated || true) != 1 ]] || exit 1
tmp=$(mktemp -d "${RUNNER_TEMP:?}/core-launch.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc -swift-version 5 "$(dirname "$0")/Launch.swift" -o "$tmp/check"
touch "$tmp/frame.log"
"$tmp/check" "$app" "$tmp/frame.log"

# Record distribution policy separately. Never open or remove quarantine on this copy.
clone="$tmp/Core.app"
/usr/bin/ditto "$app" "$clone"
/usr/bin/xattr -w com.apple.quarantine "0083;$(printf '%x' "$(date +%s)");CoreQA;$(uuidgen)" "$clone"
/usr/bin/codesign --verify --strict --deep --all-architectures "$clone"
status=0
/usr/sbin/spctl --assess --type execute --verbose=4 --ignore-cache --no-cache "$clone" || status=$?
case "$status" in
  0) echo 'Gatekeeper accepted the assessment copy on this runner.' ;;
  3) echo '::warning::Gatekeeper rejected the assessment copy. Ad hoc preview, no notarization.' ;;
  *) echo "Gatekeeper assessment failed (exit $status)." >&2; exit "$status" ;;
esac
