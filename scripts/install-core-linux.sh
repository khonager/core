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
if [[ -d "$version" ]]; then
  if ! cmp -s SHA256SUMS "$version/SHA256SUMS" || ! (cd "$version" && sha256sum --quiet -c SHA256SUMS); then
    fail 'An existing Core installation has been modified.'
  fi
else
  mv -T -- "$stage/app" "$version"
fi
ln -s -- "versions/$id" "$stage/current"
# Steam keeps the same shortcut even after later installs.
cat > "$stage/launch" <<'EOF'
#!/bin/sh
# Installed by Core Deck
exec "$HOME/.local/share/khonager/core-deck/current/core_app" "$@"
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
mv -Tf -- "$stage/current" "$base/current"
cat "$version/VERSION"
echo "Installed. Add $launcher as a non-Steam game in Desktop Mode."
