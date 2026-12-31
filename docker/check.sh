#!/usr/bin/env bash
set -euo pipefail

export PHX_HOST=control.loom.voyage PORT=8080 LOOM_SNAPSHOT=/data/argosy.json
export RELEASE_DISTRIBUTION=none
SECRET_KEY_BASE=$(openssl rand -hex 64)
export SECRET_KEY_BASE
env_args=(-e PHX_HOST -e PORT -e LOOM_SNAPSHOT -e RELEASE_DISTRIBUTION -e SECRET_KEY_BASE)

if timeout 15 docker run --rm "${env_args[@]}" loom:check > /tmp/no-volume.log 2>&1; then
  echo 'The release started without persistent storage' >&2
  exit 1
fi
grep -q 'requires a mounted volume' /tmp/no-volume.log

volume=$(docker volume create)
target=$(docker volume create)
trap 'docker logs watch || true; docker rm -f watch; docker volume rm "$volume" "$target"' EXIT

start_watch() {
  docker run -d --name watch "${env_args[@]}" -e LOOM_INITIAL_SNAPSHOT \
    -v "$1:/data" -p 127.0.0.1:8080:8080 loom:check
}

check_watch() {
  curl -fsS --retry 15 --retry-delay 1 --retry-all-errors --max-time 4 \
    http://127.0.0.1:8080/healthz -o /tmp/health
  grep -qx ok /tmp/health
  curl -fsS http://127.0.0.1:8080/ -o /tmp/quay.html
  grep -q 'Loom Mission Control' /tmp/quay.html
  curl -fsS http://127.0.0.1:8080/ashgrove -o /tmp/ashgrove.html
  grep -q 'id="freight-link"' /tmp/ashgrove.html
  curl -fsS 'http://127.0.0.1:8080/ashgrove?view=freight' -o /tmp/freight.html
  grep -q 'id="ring-pad-7"' /tmp/freight.html
  curl -fsS 'http://127.0.0.1:8080/ashgrove?view=pickup' -o /tmp/replay.html
  grep -q 'id="ring-film"' /tmp/replay.html
  curl -fsS -r 0-63 http://127.0.0.1:8080/art/ring-pickup.mp4 -o /dev/null
  curl -fsS http://127.0.0.1:8080/vendor/phoenix_live_view.min.js -o /dev/null
  docker exec watch cat /data/argosy.json | jq -er '.world.radio | map(.at) | min' > "$1"
}

start_watch "$volume"
check_watch /tmp/first
docker restart watch
check_watch /tmp/restored
cmp /tmp/first /tmp/restored

docker stop watch
docker cp watch:/data/argosy.json /tmp/argosy.json
docker rm watch
LOOM_INITIAL_SNAPSHOT=$(base64 -w0 /tmp/argosy.json)
export LOOM_INITIAL_SNAPSHOT
start_watch "$target"
check_watch /tmp/imported
cmp /tmp/first /tmp/imported

# A replacement Machine must prefer the volume over any leftover launch secret.
docker stop watch
docker rm watch
export LOOM_INITIAL_SNAPSHOT=invalid
start_watch "$target"
check_watch /tmp/replaced
cmp /tmp/first /tmp/replaced
