# What fills the disk

Measured on two lab VMs, each with an 18 GB disk: one CI runner and one Nomad client.

## CI runner

Three small test builds, each adding 100 MB of new data:

| | Before | After 3 builds |
|---|---|---|
| Disk used | 8.5 GB (51%) | 9.6 GB (57%) |
| Docker images | under 1 MB | 807 MB |
| Docker build cache | 0 | 807 MB |

- **Docker is what grows.** Three builds used 1.1 GB, and none of it was removed when they finished. At that pace, about 20 more builds would fill the disk.
- Images and build cache share most of their files, so the two sizes must not be added together.
- Docker runs as the runner's own user here, so these files are in that user's home folder, not in `/var/lib/docker`.

| Also on the disk | Size | Grows quickly? |
|---|---|---|
| `/var/log`, including the journal | 61 MB | Not in this test |
| Docker volumes | 0 | Not used here. They hold real data and must never be cleaned automatically |

An older runner VM, with a 10 GB disk and more tools installed, had reached **96%** without anyone noticing. That is the problem these alerts solve.

## Nomad client

One test app that writes a 200 MB file and a log line every second:

| | Disk used | The app's alloc dir |
|---|---|---|
| Before | 6.3 GB (38%) | none |
| Running | 6.6 GB (39%) | 201 MB |
| After stopping it | 6.6 GB (39%) | 201 MB |

- **Stopping an app does not free its space straight away.** Nomad keeps the alloc dir for a while so its logs can be read, and removes it later.
- An app that keeps failing and being placed again can leave several alloc dirs behind.

## What this means

| Problem | What this project adds |
|---|---|
| Nobody notices a disk filling up | Alerts at 80%, at 90%, and when it will be full within 24 hours, on both kinds of machine |
| Old images and build cache pile up on runners | Daily clean-up of anything unused for 7 days |
| Logs could grow over time | The clean-up trims the journal to 200 MB on runners |
| Volumes hold real data | The clean-up never touches them, and a test proves it |
