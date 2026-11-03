# Lab 4 — Containers, addresses, and a filesystem from somewhere else: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship `exercises/lab4/`, in which Luke edits a Dockerfile, brings up two containers on a network he creates, discovers what subnet they landed on, and mounts an NFS share after fixing two defects — a missing NFS client and an export that permits the wrong subnet.

**Architecture:** Four scripts in the shape of `exercises/lab3/`, plus `README.md`, `requires.txt`, and a reference Dockerfile that `setup.sh` copies to a working path it owns. Two new harness sources (`export`, `container`) land first, under the same note-then-promote discipline every other source has been through. Docker objects are machine-local — measured — so unlike lab 3 nothing here is global to the Mac.

**Tech Stack:** bash (bash 5 in the lab, bash 3.2 on the macOS host for `tools/`), Docker, NFSv4, systemd, OrbStack for testing.

**Spec:** `docs/superpowers/specs/2026-11-03-lab4-containers-networking-design.md`

## Global Constraints

- Lab root **`/srv/llwl-share`** (the exported directory) and **`/srv/llwl-build`** (the working copy of the Dockerfile). Lab 4 reuses nothing from lab 3.
- Export drop-in **`/etc/exports.d/llwl-share.exports`**. `/etc/exports` is never touched. `/etc/exports.d/` is created if absent — it does not exist on stock Ubuntu.
- Image **`llwl-node:lab4`**, containers **`llwl-node1`** and **`llwl-node2`**, network **`llwl-net`**, all carrying **`--label llwl.lab=4`**. Mount point inside containers: **`/mnt/share`**.
- `LAB_STATE=/var/lib/llwl-labs`, `MANIFEST=$LAB_STATE/lab4.manifest`.
- **NFSv4 only: `mount -t nfs -o vers=4`.** Measured: v3 emits two lines of `rpc.statd` noise above the real error recommending `-o nolock`, which is a wrong lead for a beginner. `vers=4` gives exactly `mount.nfs: access denied by server while mounting ...`, exit 32.
- **The planted export is wrong on purpose: `10.99.0.0/24`.** Docker allocates from `172.17.0.0/16` upward (measured: `172.18.0.0/16`), so it can never accidentally match.
- **The share is owned by `$SUDO_USER`** — Luke. `setup.sh` creates no account and teardown deletes none.
- **Never promise the string `ubuntu`** in the README, and **`check.sh` must never assert a username** — only that the owning uid on the server equals the uid seen in the container. uid 1000 does not exist on an OrbStack machine (default user is uid 501), so the name differs between Luke's box and the harness.
- **`setup.sh` installs no packages** and only creates paths it owns. It does **not** activate the export or start `nfs-server`; the README has Luke install and start it.
- **Luke is never added to the `docker` group.** `sudo docker` throughout.
- **No `image` manifest kind, ever. No `docker ... prune`, in any form.**
- Every probe touching a mountpoint — including `docker exec` ones — runs under `timeout`.
- `set -euo pipefail`, source `../lib/common.sh`, tab-indented, repo-wide shellcheck clean with no disabled warnings. Gender-neutral pronouns.

## Review Focus

Five things the spec implies that no happy path exercises. Each gets a test in the task that owns it.

1. **Widening the export to `0.0.0.0/0` or `*` must FAIL**, with a message saying why. It makes `access denied` go away, it works, and it is the one habit this lab must not teach. Task 6.
2. **A bind mount must not satisfy tier 4.** `docker run -v /srv/llwl-share:/mnt` makes the seed file readable without a packet crossing the network; the filesystem type must be `nfs4`. Task 6.
3. **`check.sh` must not hang** when a container is gone, the server is stopped, or a mount is stale. Every probe under `timeout`, and a dead probe is a FAIL, never a pass. Task 6.
4. **`setup.sh` must refuse a machine that is already an NFS server** — any non-comment line in `/etc/exports`, or an unclaimed drop-in in `/etc/exports.d/`. A running `nfs-server` with no exports is not a refusal. Task 4.
5. **Teardown must not delete the account owning the share**, because that account is Luke and the lab never created it. Task 5.

---

## File Structure

| File | Responsibility |
|---|---|
| `tools/vmtest.sh` | `export` and `container` sources; two sabotages; promotion |
| `exercises/lab4/requires.txt` | `docker.io`, `nfs-kernel-server` |
| `exercises/lab4/node/Dockerfile` | tracked reference image, missing the NFS client on purpose |
| `exercises/lab4/setup.sh` | plants share, wrong export, Dockerfile copy, manifest |
| `exercises/lab4/teardown.sh` | allow-listed removal of containers, network, export, paths |
| `exercises/lab4/check.sh` | four checks plus a standing export-safety section |
| `exercises/lab4/solutions/bennett.sh` | reference solution |
| `exercises/lab4/README.md` | the lab as Luke reads it |
| `README.md`, `exercises/README.md` | ladder row, Docker conventions |

---

### Task 1: `export` source

**Files:** Modify `tools/vmtest.sh`

**Interfaces:** Produces source `export`; sabotage `leak-export`.

- [ ] **Step 1: Add the source in `note` mode**

```
'export|note|exportfs -s 2>/dev/null | sort'
```

Must print nothing and exit 0 where `nfs-kernel-server` is absent — labs 1–3 run on exactly that machine. Verify explicitly.

- [ ] **Step 2: Add a `leak-export` sabotage, with cleanup**

Creates a directory and exports it to a host-only CIDR via a drop-in whose name is **not** `llwl-*` — otherwise `LEFTOVER_GLOBS` catches it and the sabotage proves the glob. Cleanup un-exports that entry only, removes the drop-in and the directory. Never `exportfs -ua`.

- [ ] **Step 3: Watch it red** — `LLWL_SELFTEST=leak-export tools/vmtest.sh lab2` → exit 1 with a `NOTE  source export` line. Commit the red.

- [ ] **Step 4: Promote to `fail`, re-run** → exit 0, `SELFTEST PASS`. Then `lab1`, `lab2`, `lab3` green.

- [ ] **Step 5: Commit**

---

### Task 2: `container` source

**Files:** Modify `tools/vmtest.sh`

**Interfaces:** Produces source `container`; sabotage `leak-container`.

- [ ] **Step 1: Add the source in `note` mode**

One source covering containers and networks; **images are never listed for removal** and are out of scope here. Shape:

```
'container|note|{ docker ps --all --format "ctr {{.Names}}"; docker network ls --format "net {{.Name}}"; } 2>/dev/null | sort'
```

Must print nothing and exit 0 where Docker is absent. **Measured fact to carry in a comment:** Docker objects are machine-local, not host-global — a second OrbStack machine sees no bridge and no daemon. This source is therefore unlike `loop` and `lvm`.

Filter out Docker's three built-in networks (`bridge`, `host`, `none`) or they appear as a permanent diff.

- [ ] **Step 2: Add `leak-container`, with cleanup** — leaves a stopped container from a stock image behind. Cleanup `docker rm -f`s it by name. **No `prune`.**

- [ ] **Step 3: Watch it red.** Needs a lab with Docker installed, so run against `lab4` once Task 4 exists — until then run against a machine where you have installed `docker.io` by hand, and say so in the report. Commit the red.

- [ ] **Step 4: Promote to `fail`, re-run, regression over labs 1–3**

- [ ] **Step 5: Commit**

---

### Task 3: The reference Dockerfile and `requires.txt`

**Files:** Create `exercises/lab4/node/Dockerfile`, `exercises/lab4/requires.txt`

- [ ] **Step 1: Write `requires.txt`** — `docker.io` and `nfs-kernel-server`, with the comment that it is the harness's copy of what the README asks Luke to install.

- [ ] **Step 2: Write the Dockerfile**

`FROM ubuntu:24.04`, `LABEL llwl.lab=4`, an apt layer installing **`iproute2` and `iputils-ping`** (he needs `ip addr` and `ping` in Part 2) but **not `nfs-common`** — that omission is defect one. `CMD ["sleep", "infinity"]`.

A comment block at the top addressed to Luke, in lab 3's register, saying what an image is and that he will be editing this file.

**The spec left open which edits he makes. Decided here: exactly one — adding the NFS client.** Setting a user, a uid or a label were each considered and dropped. One edit keeps defect one sharp — the mount fails, the cause is a missing package, the fix is a single line — and keeps Part 1 short so the networking parts get the room. The label is baked into the reference file rather than typed by him, so `check.sh` can rely on it surviving his edits.

- [ ] **Step 3: Verify it builds and that the omission bites**

Build it; run a container; confirm `mount -t nfs -o vers=4` fails for want of the client, and capture the real error. That error text goes in the README, so it must be verbatim.

- [ ] **Step 4: Commit**

---

### Task 4: `setup.sh`

**Files:** Create `exercises/lab4/setup.sh`

**Interfaces:** Produces manifest `/var/lib/llwl-labs/lab4.manifest` with kinds `path`, `note` only — no `user` (none created), no `vg`/`loop`/`mount`.

- [ ] **Step 1: Write it**

Plants `/srv/llwl-share` with a seed file owned by `$SUDO_USER`; `/etc/exports.d/llwl-share.exports` permitting `10.99.0.0/24`; `/srv/llwl-build/Dockerfile` copied from the tracked reference.

Section 0 refusals, before anything is created: the machine is already an NFS server (Review Focus 4); `/srv/llwl-share` exists unclaimed; a `llwl-node*` container or `llwl-net` exists that this lab's manifest does not claim.

Re-plant restores the defect: re-copy the Dockerfile over the learner's edited copy, and rewrite the export back to `10.99.0.0/24`. Unlike lab 3, a re-plant here *does* overwrite learner-edited files — that is correct, because those files are copies in a path the lab owns, and it is what makes harness step 4 work. Say so in a comment.

- [ ] **Step 2: Verify by hand** — plant; confirm the three objects; confirm `exportfs -s` shows nothing yet because the server is not running; confirm a second `setup.sh` succeeds and restores an edited Dockerfile.

- [ ] **Step 3: Test the Review Focus 4 refusals** — add a line to `/etc/exports`, confirm refusal and that nothing was created; remove it, add a foreign drop-in, confirm refusal.

- [ ] **Step 4: shellcheck, commit**

---

### Task 5: `teardown.sh`

Built before `check.sh` so later tasks can iterate without hand-cleaning Docker state.

**Files:** Create `exercises/lab4/teardown.sh`

- [ ] **Step 1: Write it**

Allow-lists as literal arrays, lab 3's pattern. Order: remove containers by `label=llwl.lab=4` then by literal name → remove the network the same way → un-export only its own drop-in and remove it → remove `/srv/llwl-share` and `/srv/llwl-build` → report any image carrying `llwl.lab=4` **without removing it**.

Never `exportfs -ua`. Never `docker ... prune`. Never `docker rmi`. **Never delete the account owning the share** (Review Focus 5) — the lab did not create it.

Follow lab 3's honest-exit rule: if anything was refused, name it and exit non-zero.

- [ ] **Step 2: Test the refusal path first** — a hand-edited manifest naming `path /etc` and a foreign container; confirm each is refused by name and nothing is removed.

- [ ] **Step 3: Test the happy path** — after a solved lab, confirm no containers, no network, no export, no paths, and that the account still exists.

- [ ] **Step 4: shellcheck, commit**

---

### Task 6: `check.sh`

**Files:** Create `exercises/lab4/check.sh`

- [ ] **Step 1: Standing export-safety section**

Runs before any check, every invocation. FAILs on any export permitting `0.0.0.0/0`, a bare `*`, or any CIDR broader than the container subnet (Review Focus 1), with a message saying why widening is the wrong fix. FAILs on `no_root_squash`. If `exportfs` is missing, FAIL saying which package is needed and exit 1 — never exit 127, which the harness reads as a crashed lab.

- [ ] **Step 2: The four checks**

1. Image `llwl-node:lab4` exists, carries `LABEL llwl.lab=4`, and contains the NFS client.
2. Both containers running, on `llwl-net`, and each can ping the other.
3. The export is active and permits the containers and nothing wider. Accept the container subnet's CIDR or per-IP entries covering both.
4. `/mnt/share` is mounted in both containers, **filesystem type `nfs4`** (Review Focus 2), and the seed file reads through it.

Every probe under `timeout`; a timed-out probe is a FAIL with a message saying what did not answer (Review Focus 3).

- [ ] **Step 3: Verify it fails on a planted lab** — exit exactly 1, at least one line starting `FAIL`.

- [ ] **Step 4: Verify each Review Focus case by hand** — export widened to `0.0.0.0/0` → FAIL; a bind mount in place of NFS → FAIL; a stopped container → FAIL rather than hang; `exportfs` absent → exit 1 not 127.

- [ ] **Step 5: shellcheck, commit**

---

### Task 7: `solutions/bennett.sh`, and the first green `vmtest.sh lab4`

**Files:** Create `exercises/lab4/solutions/bennett.sh`

- [ ] **Step 1: Write it**

Installs nothing. Edits `/srv/llwl-build/Dockerfile` to add the NFS client; builds `llwl-node:lab4`; creates `llwl-net` with **no `--subnet`**; runs both containers with the label and `--cap-add SYS_ADMIN --security-opt apparmor=unconfined`; reads the assigned subnet from `docker network inspect`; rewrites the export to that subnet; `exportfs -ra`; mounts `-o vers=4` in both containers.

It must derive the subnet rather than hard-code it — the whole lab turns on that number not being known in advance.

- [ ] **Step 2: `tools/vmtest.sh lab4` green** — exit 0, `PASS  lab4 is well-formed`. This is the deliverable.

- [ ] **Step 3: Confirm no leak** — no containers, no network, no export, and `llwl-test` unchanged.

- [ ] **Step 4: shellcheck, commit**

---

### Task 8: `README.md` and the docs sweep

**Files:** Create `exercises/lab4/README.md`; modify `README.md`, `exercises/README.md`

- [ ] **Step 1: Write the lab README**

Lab 3's register. Five parts matching the spec. Must contain: install `docker.io` and `nfs-kernel-server` and start `nfs-server`; why `sudo docker` and never the `docker` group, in three sentences; the capability pair given as boilerplate with its reason; the `docker network create` line **without** `--subnet`; `docker network inspect` and `ip addr` as the way to discover what he got; a port explained as a concept with the honest note that nothing listens until lab 5; the verbatim defect-one error; the three-row error table (`Connection refused` / `No route to host` / `access denied`); the verbatim defect-two error; `-o vers=4` on every mount command; the `ls -l` observation worded to promise **no** username; a troubleshooting line for a filtered port 2049; and the deliverables in lab 3's wording.

- [ ] **Step 2: Solve the lab by hand from the README alone**

As a non-root user, without opening `solutions/`. Every place you stop, guess, or reach for the solution is a README bug. This is the step that caught the worst bug in lab 2.

- [ ] **Step 3: Docs sweep** — `README.md` ladder row 4 becomes **"Two machines that can reach each other"**, knowledge column naming containers, IP addresses, subnets, ports and mounting across a network. `exercises/README.md` gains the Docker conventions: label-first identification, no `image` manifest kind, no `prune`, `sudo docker` always.

- [ ] **Step 4: Final verification** — repo-wide shellcheck; `vmtest.sh` green on labs 1–4; every sabotage exit 0; no Docker or export residue.

- [ ] **Step 5: Commit**
