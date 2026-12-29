#!/usr/bin/env bash
# Proves that the clean-up removes images and build cache but keeps volumes.
# LAB ONLY: it deletes every unused image and all build cache on the machine.
set -euo pipefail
[[ "${1:-}" == "--lab-only" ]] || { echo "Lab only. Run with --lab-only." >&2; exit 2; }
[[ $EUID -eq 0 ]] || { echo "Run as root." >&2; exit 2; }

# shellcheck source=/dev/null
source /etc/disk-cleanup.conf
work="$(mktemp -d)"
chmod 755 "$work"
cd "$work"

d() {
  if [[ -n "$DOCKER_USER" ]]; then
    runuser -u "$DOCKER_USER" -- env \
      HOME="$(getent passwd "$DOCKER_USER" | cut -d: -f6)" \
      DOCKER_HOST="unix:///run/user/$(id -u "$DOCKER_USER")/docker.sock" docker "$@"
  else
    docker "$@"
  fi
}
tidy() {
  d rm -f cleanup-test > /dev/null 2>&1 || true
  d volume rm cleanup-test-volume > /dev/null 2>&1 || true
  d image rm -f cleanup-test-image > /dev/null 2>&1 || true
  rm -rf "$work"
}
trap tidy EXIT
fail() { echo "FAIL: $*"; exit 1; }

build() {
  head -c 20M /dev/urandom > filler
  echo "precious data" > marker
  printf 'FROM scratch\nCOPY filler /filler\nCMD ["/none"]\n' > Dockerfile
  chmod 644 filler marker Dockerfile
  d build -q -t cleanup-test-image . > /dev/null
}

echo "1. Build an image, and put a file in a volume that no container uses"
build
d volume create cleanup-test-volume > /dev/null
d create --name cleanup-test -v cleanup-test-volume:/data cleanup-test-image > /dev/null
d cp marker cleanup-test:/data/marker
d rm cleanup-test > /dev/null
sleep 3

echo "2. Run the clean-up"
/usr/local/sbin/disk-cleanup --max-age 1s

echo "3. Check the result"
d image inspect cleanup-test-image > /dev/null 2>&1 && fail "the image is still there"
echo "PASS: the image was removed"
[[ "$(d system df --format '{{.Type}} {{.TotalCount}}' | awk '/^Build Cache/ {print $3}')" == "0" ]] \
  || fail "build cache is still there"
echo "PASS: the build cache was removed"
d volume inspect cleanup-test-volume > /dev/null 2>&1 || fail "the volume was deleted"
build
d create --name cleanup-test -v cleanup-test-volume:/data cleanup-test-image > /dev/null
[[ "$(d cp cleanup-test:/data/marker - | tar -xO)" == "precious data" ]] || fail "the data changed"
echo "PASS: the volume and its data are untouched"
