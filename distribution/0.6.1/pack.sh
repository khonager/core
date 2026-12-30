#!/bin/bash
set -eu -o pipefail
export LC_ALL=C TZ=UTC
(cd "$1";tar --format=ustar --sort=name --mtime='2026-01-01 UTC' --owner=0 --group=0 --numeric-owner -cf - ShadowStrikeArena-Linux) |gzip -n -6 > "$2"
