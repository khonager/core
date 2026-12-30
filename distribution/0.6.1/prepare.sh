#!/bin/bash
set -euo pipefail
base='https://github.com/khonager/core/releases/download'
curl --proto '=https' --proto-redir '=https' -fLsS --retry 2 -o old.zip "$base/shadow-strike-arena-0.5.10/ShadowStrikeArena-0.5.10-Windows-x86_64.zip"
curl --proto '=https' --proto-redir '=https' -fLsS --retry 2 -o linux.tar.gz "$base/shadow-strike-arena-0.6.0/ShadowStrikeArena-0.6.0-Linux-x86_64.tar.gz"
python3 -B distribution/0.6.1/rebuild.py Linux linux.tar.gz old.zip out
echo 'df28c8365a6865f5238765da1e5417c2e22b62cdb5a1f5a94f1a7d19aa0dec6b  out/ShadowStrikeArena-0.6.1-Linux-x86_64.tar.gz
82b673e3719459fa250a31c0bd0b5dbd57e3f78851f236502766dc8621288411  out/ShadowStrikeArena-0.6.1-Windows-x86_64.zip' |sha256sum -c -
