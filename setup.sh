#!/usr/bin/env bash
# Sets up the whole lab: monitoring, alerts, disk reporting and the clean-up.
# It is safe to run again.
set -euo pipefail
cd "$(dirname "$0")"

stop() { echo "STOP: $*" >&2; exit 1; }

command -v ansible-playbook > /dev/null || stop "Ansible is not installed."
docker info > /dev/null 2>&1 || stop "Docker is not running here, or your user cannot use it."
docker compose version > /dev/null 2>&1 || stop "Docker Compose is not installed."
[[ -f inventory.ini ]] || stop "Copy inventory.example.ini to inventory.ini and fill it in."
grep -qE 'RUNNER_IP|NOMAD_CLIENT_IP|YOUR_USER' inventory.ini && stop "Fill in the real values in inventory.ini."

LAB_UID="$(id -u)"
LAB_GID="$(id -g)"
export LAB_UID LAB_GID

echo "== 1 of 3: Mattermost"
mkdir -p monitoring/secrets && chmod 700 monitoring/secrets
docker compose -f monitoring/compose.yml up -d mattermost
python3 monitoring/connect-mattermost.py

echo "== 2 of 3: Prometheus and Alertmanager"
ansible-playbook -i inventory.ini targets.yml
docker compose -f monitoring/compose.yml up -d
docker compose -f monitoring/compose.yml restart prometheus alertmanager

echo "== 3 of 3: The machines"
mapfile -t hosts < <(ansible all -i inventory.ini --list-hosts | tail -n +2 | tr -d ' ')
for host in "${hosts[@]}"; do
  echo "Enter the sudo password for: $host"
  ansible-playbook -i inventory.ini site.yml --limit "$host" --ask-become-pass
done

echo
echo "Done."
echo "Prometheus targets: http://localhost:9090/targets"
echo "Mattermost:         http://localhost:8065 (login is in monitoring/secrets/mattermost-login)"
