#!/bin/bash
set -euo pipefail
base='https://github.com/khonager/core/releases/download/shadow-strike-arena-0.6.17/ShadowStrikeArena-0.6.17'
curl --proto '=https' --proto-redir '=https' -fLsS --retry 2 -o old.zip "$base-Windows-x86_64.zip"
curl --proto '=https' --proto-redir '=https' -fLsS --retry 2 -o linux.tar.gz "$base-Linux-x86_64.tar.gz"
python3 -B distribution/0.6.18/rebuild.py Linux linux.tar.gz old.zip out
(cd out; sha256sum -c ../distribution/0.6.18/SHA256SUMS)
