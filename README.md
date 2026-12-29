# Disk alerts and automatic clean-up

Sends a Mattermost message before a disk fills up, and removes old Docker files from CI runners every day.

## How it works

1. **node exporter** on each machine reports how full its disks are.
2. **Prometheus** collects the numbers and checks them against the rules.
3. **Alertmanager** sends a message to Mattermost when a rule is broken, and another when it is fixed.
4. On CI runners, a **systemd timer** runs the clean-up every day.

| Alert | When it is sent |
|---|---|
| `DiskWarning` | A disk has been over 80% full for 5 minutes |
| `DiskCritical` | A disk has been over 90% full for 2 minutes |
| `DiskFullWithin24Hours` | At its current speed, a disk will be full within 24 hours |
| `DiskNotReported` | A machine has sent no disk numbers for 5 minutes |

| The clean-up removes | It never removes |
|---|---|
| Unused images created more than 7 days ago | **Volumes**, because they hold real data |
| Build cache not used for 7 days | Images used by a container |
| System logs above 200 MB, oldest first | Newer images and build cache |

It waits for a running GitHub job to finish before it starts. If the job is still running after an hour, it does nothing and reports a failure.

Docker counts an image's age from when it was **built**, not when it was downloaded. An old public image can therefore be removed soon after download. The next job downloads it again.

## What you need

- A control node with Ansible, Python 3, Docker and Docker Compose.
- One or more Ubuntu 24.04 machines, reachable from the control node with an SSH key, and a user who can use `sudo`.
- On each CI runner, Docker and a GitHub Actions runner.

## Set up the lab

Copy the example inventory and fill in your own addresses and username. Git ignores your copy.

```bash
cp inventory.example.ini inventory.ini
```

Set everything up with one command. It asks for each machine's `sudo` password.

```bash
./setup.sh
```

- Prometheus: http://localhost:9090/targets
- Mattermost: http://localhost:8065. The login is in `monitoring/secrets/mattermost-login`.

These pages can be opened only from the control node.

## Test it

Check the alert rules:

```bash
docker run --rm -v "$PWD:/repo:ro" --entrypoint promtool prom/prometheus:v3.13.7 test rules /repo/tests/disk-alerts-test.yml
```

Prove that the clean-up keeps volumes. **Lab only:** it deletes every unused image and all build cache on the runner.

```bash
ansible ci_runners -i inventory.ini -m ansible.builtin.script -a "tests/test-cleanup.sh --lab-only" --become --ask-become-pass
```

Break it on purpose. **Lab only:** this fills the runner's disk to 92%, and the alerts arrive in Mattermost.

```bash
ansible ci_runners -i inventory.ini -m ansible.builtin.script -a "tests/fill-disk.sh --lab-only 92" --become --ask-become-pass
```

Fix it. The new files are not 7 days old, so this run uses a shorter age.

```bash
ansible ci_runners -i inventory.ini -m ansible.builtin.command -a "/usr/local/sbin/disk-cleanup --max-age 1m" --become --ask-become-pass
```

## Settings

The clean-up settings are in `roles/disk_cleanup/defaults/main.yml`: the Docker user, the age limit, the log size and the schedule. The alert limits are in `monitoring/disk-alerts.yml`.

To apply this to real servers, follow `RUNBOOK.md`. To see what was filling the disks, read `FINDINGS.md`.
