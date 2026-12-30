#!/bin/sh
set -eu

: "${PHX_HOST:?Set the public hostname}"
: "${SECRET_KEY_BASE:?Supply a persistent signing secret}"

if [ "${LOOM_SNAPSHOT:-}" != /data/argosy.json ] || ! grep -q ' /data ' /proc/self/mountinfo; then
  echo "Argosy requires a mounted volume at /data" >&2
  exit 1
fi

chown nobody:nogroup /data
if [ ! -e "$LOOM_SNAPSHOT" ] && [ -n "${LOOM_INITIAL_SNAPSHOT:-}" ]; then
  printf '%s' "$LOOM_INITIAL_SNAPSHOT" | gosu nobody:nogroup sh -ec '
    umask 077
    base64 -d > "$LOOM_SNAPSHOT.import"
    mv "$LOOM_SNAPSHOT.import" "$LOOM_SNAPSHOT"
  '
fi
unset LOOM_INITIAL_SNAPSHOT
exec gosu nobody:nogroup /app/bin/loom start
