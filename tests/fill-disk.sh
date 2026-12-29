#!/usr/bin/env bash
# Fills the disk with Docker images on purpose, to show the alerts and the clean-up.
# LAB ONLY. Usage: fill-disk.sh --lab-only [PERCENT]     default 92, highest 95
set -euo pipefail
[[ "${1:-}" == "--lab-only" ]] || { echo "Lab only. Run with --lab-only." >&2; exit 2; }
[[ $EUID -eq 0 ]] || { echo "Run as root." >&2; exit 2; }
target="${2:-92}"
if ! [[ "$target" =~ ^[0-9]{1,2}$ ]] || (( target > 95 )); then
  echo "Choose 95 or less." >&2
  exit 2
fi
base="${BASE_IMAGE:-python:3.12-slim}"

# shellcheck source=/dev/null
source /etc/disk-cleanup.conf
cd /

d() {
  if [[ -n "$DOCKER_USER" ]]; then
    runuser -u "$DOCKER_USER" -- env \
      HOME="$(getent passwd "$DOCKER_USER" | cut -d: -f6)" \
      DOCKER_HOST="unix:///run/user/$(id -u "$DOCKER_USER")/docker.sock" docker "$@"
  else
    docker "$@"
  fi
}
used() { df --output=pcent / | tail -1 | tr -dc '0-9'; }

n=0
while (( $(used) < target )); do
  n=$((n + 1))
  printf 'FROM %s\nRUN echo %s && head -c 300M /dev/urandom > /filler\n' "$base" "$n-$RANDOM" \
    | d build -q -t "disk-filler:$n" - > /dev/null
  echo "Image $n built. Disk is $(used)% full."
done
echo "Reached $(used)%."
