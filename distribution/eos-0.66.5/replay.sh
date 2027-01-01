set -euo pipefail
url=https://github.com/khonager/core/releases/download/elemental-0.66.4-dev.1
for file in Elemental-Crossing-v0.66.4-Linux.tar.gz Elemental-Crossing-v0.66.4-Windows.zip; do
  curl --proto '=https' --proto-redir '=https' --fail -sSL --retry 3 "$url/$file" -o "$file"
done
curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 -o "$RUNNER_TEMP/runtime.tar.gz" \
  https://github.com/astral-sh/python-build-standalone/releases/download/20261215/cpython-3.12.16%2B20261215-x86_64-unknown-linux-gnu-install_only_stripped.tar.gz
echo "482ab7e324d42b0701f9ae88a8a86e9591b84a9a89d69e91d760796474609aad  $RUNNER_TEMP/runtime.tar.gz" | sha256sum -c -
tar -xzf "$RUNNER_TEMP/runtime.tar.gz" -C "$RUNNER_TEMP"
"$RUNNER_TEMP/python/bin/python3" -I reproduce.py

sha256sum -c expected.sha256
