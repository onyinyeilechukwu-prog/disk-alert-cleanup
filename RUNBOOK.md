# Runbook: roll out disk alerts and automatic clean-up

For the engineer applying this to real servers. Run every command on the control node, in this repo's folder.

`setup.sh` is for the lab only. It starts its own Prometheus and Mattermost.

## Before you start

1. Copy `inventory.example.ini` to `inventory.ini` and list the real machines. Do not commit it.
2. Find out how Docker runs on the CI runners:
   - **As the runner's own user (rootless):** set `disk_cleanup_docker_user` to that user in `roles/disk_cleanup/defaults/main.yml`.
   - **As root (the usual setup):** set `disk_cleanup_docker_user: ""`.
3. Check that nobody relies on unused images older than 7 days. To keep them longer, raise `disk_cleanup_max_age`.
4. Find the address your Prometheus server connects from. The commands below call it `PROMETHEUS_IP`.

## Roll out

### 1. Preview the changes on one runner

```bash
ansible-playbook -i inventory.ini site.yml --limit ONE_RUNNER -e node_exporter_allowed_ip=PROMETHEUS_IP --check --diff --ask-become-pass
```

This shows what would change without changing anything. On a new machine it may stop at a "Start" step, because the package is not installed yet.

### 2. Apply it to that runner

```bash
ansible-playbook -i inventory.ini site.yml --limit ONE_RUNNER -e node_exporter_allowed_ip=PROMETHEUS_IP --ask-become-pass
```

This installs the disk reporter and the daily clean-up.

### 3. Run the clean-up once and read the result

```bash
ansible ONE_RUNNER -i inventory.ini -m ansible.builtin.command -a "/usr/local/sbin/disk-cleanup" --become --ask-become-pass
```

It prints disk use before and after. Check that the next GitHub job on that runner passes.

### 4. Turn on the alerts

1. Add `monitoring/disk-alerts.yml` to your Prometheus rule files.
2. Add the machines as a scrape job named `node`, on port 9100. `DiskNotReported` depends on that name.
3. In Alertmanager, add the inhibit rule and the Mattermost receiver from `monitoring/alertmanager.yml`. Keep the webhook address in a secret file, never in Git.
4. Reload Prometheus and Alertmanager. Check that each machine shows `UP` on the Prometheus targets page.

If the servers already run node exporter, do not install it again. Remove the "Report disk use" play from `site.yml` and use the existing one.

### 5. Apply it to the rest

```bash
ansible-playbook -i inventory.ini site.yml -e node_exporter_allowed_ip=PROMETHEUS_IP --ask-become-pass
```

The clean-up goes to one runner first, then 10%, then 25% at a time. It stops at the first failure.

## Check it later

```bash
ansible ci_runners -i inventory.ini -m ansible.builtin.command -a "systemctl list-timers disk-cleanup.timer --no-pager"
```

This shows the last and next run on each runner.

```bash
ansible ci_runners -i inventory.ini -m ansible.builtin.command -a "journalctl -u disk-cleanup -n 30 --no-pager" --become --ask-become-pass
```

This shows what the last run removed.

## Roll back

### Pause only the clean-up

```bash
ansible ci_runners -i inventory.ini -m ansible.builtin.command -a "systemctl disable --now disk-cleanup.timer" --become --ask-become-pass
```

This stops the schedule and changes nothing else.

### Remove everything

```bash
ansible-playbook -i inventory.ini rollback.yml --ask-become-pass
```

This removes the timer, the clean-up script and node exporter. If a server had node exporter before this rollout, delete the second play in `rollback.yml` first.

Then remove `disk-alerts.yml` and the scrape job from Prometheus, and the receiver and inhibit rule from Alertmanager, and reload both.

Images and cache that were already removed do not come back, but the next builds create them again. Volumes are never touched, so no data needs restoring.
