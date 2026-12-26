#!/bin/bash
# Install the extracted bundle in user space. Re-run to switch builds.
set -euo pipefail
umask 077
fail() { printf '%s\n' "$*" >&2; exit 1; }
[[ "$(uname -sm)" == 'Linux x86_64' ]] || fail 'Core Deck requires x86_64 Linux.'
[[ "$HOME" == /* && "$HOME" != *[[:cntrl:]]* ]] || fail 'Invalid home directory.'
cd -- "$(dirname -- "$0")"
[[ ! -L SHA256SUMS && -f SHA256SUMS ]] || fail 'Missing Core checksums.'

base=$HOME/.local/share/khonager/core-deck
bin=$HOME/.local/bin
apps=${XDG_DATA_HOME:-$HOME/.local/share}/applications
launcher=$bin/core-deck
desktop=$apps/dev.khonager.core.deck.desktop
marker='Installed by Core Deck'
for file in "$launcher" "$desktop"; do
  if [[ -e "$file" || -L "$file" ]]; then
    if [[ ! -f "$file" || -L "$file" ]] || ! grep -Fxq "# $marker" "$file"; then
      fail "An unrelated file exists at $file. Rename it before installing."
    fi
  fi
done
mkdir -p -- "$base/versions" "$bin" "$apps"
[[ ! -L "$base" && ! -L "$base/versions" ]] || fail 'Unsafe Core profile.'
exec 9<"$base"
flock -n 9 || fail 'Close Core before installing.'
stage=$(mktemp -d "$base/.staging.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
mkdir "$stage/app"
cp -a -- core_app lib data VERSION SHA256SUMS install.sh "$stage/app/"
if [[ -d offline ]]; then cp -a -- offline "$stage/app/"; fi
(
  cd "$stage/app"
  [[ -z $(find . ! -type f ! -type d -print -quit) ]] || fail 'Unsupported Core archive entry.'
  find . -type f ! -path ./SHA256SUMS -print0 |
    LC_ALL=C sort -z | xargs -0 sha256sum | cmp -s - SHA256SUMS || fail 'Incomplete Core download.'
  chmod u+x core_app
  dependencies=$(ldd ./core_app 2>&1) || fail "$dependencies"
  if [[ "$dependencies" == *"not found"* ]]; then
    printf '%s\n' "$dependencies" | grep 'not found' >&2
    fail 'This system needs a compatible Linux desktop with GTK 3 and libsecret.'
  fi
)
id=$(sha256sum SHA256SUMS)
id=${id%% *}
version=$base/versions/$id
[[ ! -L "$version" ]] || fail 'Unsafe Core version folder.'
if [[ -d "$version" ]]; then
  if ! cmp -s SHA256SUMS "$version/SHA256SUMS" || ! (cd "$version" && sha256sum --quiet -c SHA256SUMS); then
    fail 'An existing Core installation has been modified.'
  fi
else
  mv -T -- "$stage/app" "$version"
fi
# A generic manual upgrade can also enable updates on an older personal
# installation. Keep the existing packaged game archives and icons.
if [[ ! -e "$version/offline" && -d "$base/current/offline" ]]; then
  old=$(readlink -- "$base/current")
  [[ "$old" =~ ^versions/[0-9a-f]{64}$ && ! -L "$base/$old" &&
     ! -L "$base/current/offline" && ! -L "$version/offline" ]] ||
    fail 'Unsafe offline folder.'
  [[ -z $(find "$base/current/offline" ! -type f ! -type d -print -quit) ]] ||
    fail 'Unsafe offline asset.'
  cp -al -- "$base/current/offline" "$stage/offline"
  mv -T -- "$stage/offline" "$version/offline"
fi
printf '%s\n' "$marker" > "$stage/profile"
ln -s -- "versions/$id" "$stage/current"
# Steam keeps the same shortcut even after later installs.
cat > "$stage/launch" <<'EOF'
#!/bin/bash
# Installed by Core Deck
set -eu
base=$HOME/.local/share/khonager/core-deck
exec 9<"$base"
flock -n 9 || exit 0
# A previous trial interrupted by power loss never displaced current.
if [[ -L "$base/trial" ]]; then unlink -- "$base/trial"; fi
if [[ -L "$base/pending" ]]; then
  mv -T -- "$base/pending" "$base/trial"
  candidate=$(readlink -- "$base/trial")
  dir=$base/$candidate
  if [[ "$candidate" =~ ^versions/[0-9a-f]{64}$ &&
        ! -L "$base/versions" && ! -L "$dir" &&
        -f "$dir/core_app" && ! -L "$dir/core_app" && -x "$dir/core_app" &&
        -f "$dir/SHA256SUMS" && ! -L "$dir/SHA256SUMS" ]] &&
     [[ $(head -c 4 -- "$dir/core_app") == $'\x7fELF' ]] &&
     (cd "$dir" && sha256sum --quiet --strict -c SHA256SUMS); then
    "$dir/core_app" "$@" 9<&- &
    child=$!
    trap 'kill "$child" 2>/dev/null || true; exit 143' HUP TERM INT
    # Core renames trial over current on its first frame. A hang, early
    # exit or load failure must not prevent the working version starting.
    for ((i=0; i<300; i++)); do
      if [[ ! -L "$base/trial" ]] || ! kill -0 "$child" 2>/dev/null; then break; fi
      sleep 0.2
    done
    if [[ -L "$base/trial" ]]; then
      kill -KILL "$child" 2>/dev/null || true
    fi
    status=0
    wait "$child" || status=$?
    trap - HUP TERM INT
    if [[ $(readlink -- "$base/current") == "$candidate" ]]; then exit "$status"; fi
  fi
  if [[ -L "$base/trial" ]]; then unlink -- "$base/trial"; fi
fi
exec "$base/current/core_app" "$@" 9<&-
EOF
chmod 755 "$stage/launch"
# Escape desktop-entry string and Exec field syntax separately.
exec_path=$(printf %s "$launcher" | sed 's/["\x60$\\]/\\&/g;s/\\/\\\\/g;s/%/%%/g')
icon_path=$(printf %s "$base/current/data/flutter_assets/assets/icons/core.png" | sed 's/\\/\\\\/g')
cat > "$stage/menu" <<EOF
[Desktop Entry]
# $marker
Type=Application
Name=Core Deck
Comment=Install and play games in Core
Exec="$exec_path"
Icon=$icon_path
Terminal=false
Categories=Game;
StartupWMClass=dev.khonager.core.dev
EOF
mv -Tf -- "$stage/launch" "$launcher"
mv -Tf -- "$stage/menu" "$desktop"
for file in "$base/pending" "$base/trial"; do
  if [[ -L "$file" ]]; then unlink -- "$file"; fi
done
mv -Tf -- "$stage/current" "$base/current"
mv -Tf -- "$stage/profile" "$base/self-update-v1"
cat "$version/VERSION"
echo "Installed. Add $launcher as a non-Steam game in Desktop Mode."
