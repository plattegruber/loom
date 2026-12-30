#!/bin/sh
set -eu

: "${PHX_HOST:?Set the public hostname}"
: "${SECRET_KEY_BASE:?Supply a persistent signing secret}"

if [ "${LOOM_SNAPSHOT:-}" != /data/argosy.json ] || ! grep -q ' /data ' /proc/self/mountinfo; then
  echo "Argosy requires a mounted volume at /data" >&2
  exit 1
fi

chown nobody:nogroup /data
exec gosu nobody:nogroup /app/bin/loom start
