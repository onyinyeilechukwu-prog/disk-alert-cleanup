#!/usr/bin/env python3
"""Prepare the lab Mattermost: one admin, one team, one channel and one webhook.

The password and the webhook address are saved in monitoring/secrets/,
which only you can read and which Git ignores.
"""
import json
import os
import secrets
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

URL = "http://127.0.0.1:8065"
FOLDER = Path(__file__).parent / "secrets"
LOGIN = FOLDER / "mattermost-login"
WEBHOOK = FOLDER / "webhook-url"


def call(method, path, data=None, token=None):
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    body = json.dumps(data).encode() if data is not None else None
    request = urllib.request.Request(URL + path, body, headers, method=method)
    with urllib.request.urlopen(request, timeout=15) as reply:
        text = reply.read().decode()
        return (json.loads(text) if text[:1] in "{[" else text), reply.headers


def save(path, text):
    path.touch(mode=0o600)
    path.chmod(0o600)
    path.write_text(text)


def wait_until_ready():
    for _ in range(90):
        try:
            call("GET", "/api/v4/system/ping")
            return
        except OSError:
            time.sleep(2)
    sys.exit("Mattermost did not start within 3 minutes.")


def get_or_create(find, create, data, token):
    try:
        return call("GET", find, token=token)[0]
    except urllib.error.HTTPError as error:
        if error.code != 404:
            raise
    return call("POST", create, data, token)[0]


def main():
    os.umask(0o077)
    FOLDER.mkdir(exist_ok=True)
    wait_until_ready()

    # Keep the current webhook if it still works.
    if WEBHOOK.exists():
        hook = WEBHOOK.read_text().strip().rsplit("/", 1)[-1]
        try:
            call("POST", f"/hooks/{hook}", {"text": "Disk alerts are connected."})
            print("Mattermost is already connected.")
            return
        except urllib.error.HTTPError:
            pass

    if not LOGIN.exists():
        save(LOGIN, f"labadmin\n{secrets.token_urlsafe(18)}aA1!\n")
    name, password = LOGIN.read_text().split()

    account = {"login_id": name, "password": password}
    try:
        _, headers = call("POST", "/api/v4/users/login", account)
    except urllib.error.HTTPError:
        # The first account on a new Mattermost becomes its administrator.
        call("POST", "/api/v4/users",
             {"email": "labadmin@example.com", "username": name, "password": password})
        _, headers = call("POST", "/api/v4/users/login", account)
    token = headers["Token"]

    team = get_or_create("/api/v4/teams/name/lab", "/api/v4/teams",
                         {"name": "lab", "display_name": "Lab", "type": "I"}, token)
    channel = get_or_create(
        f"/api/v4/teams/{team['id']}/channels/name/disk-alerts", "/api/v4/channels",
        {"team_id": team["id"], "name": "disk-alerts", "display_name": "Disk alerts", "type": "O"},
        token)
    hook = call("POST", "/api/v4/hooks/incoming",
                {"channel_id": channel["id"], "display_name": "Disk alerts", "channel_locked": True},
                token)[0]

    save(WEBHOOK, f"http://mattermost:8065/hooks/{hook['id']}")
    call("POST", f"/hooks/{hook['id']}", {"text": "Disk alerts are connected."})
    print("Mattermost is connected.")


if __name__ == "__main__":
    main()
