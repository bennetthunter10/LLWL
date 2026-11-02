# Lab 3 — Storage, LVM and a full disk that isn't: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship `exercises/lab3/`, in which Luke builds a loop → partition → LVM → filesystem →
mount-unit stack and then diagnoses a filesystem that is full while `du` says it is empty.

**Architecture:** Four scripts in the shape of `exercises/lab2/` (`setup.sh`, `check.sh`,
`teardown.sh`, `solutions/bennett.sh`) plus `README.md` and the repo's first `requires.txt`.
Three new harness sources (`loop`, `lvm`, `mount`) and a widened unit-name match land first,
because the lab is invisible to today's harness. Every new assertion is seen red via
`LLWL_SELFTEST` before it is trusted — the rule the harness now enforces on itself.

**Tech Stack:** bash (targets bash 5 in the lab, bash 3.2 on the macOS host for `tools/`),
systemd mount units, LVM2, ext4, OrbStack for testing.

**Spec:** `docs/superpowers/specs/2026-11-02-lab3-storage-design.md`

## Global Constraints

- Lab root is **`/srv/llwl-storage`**, never `/srv/llwl-projects` — that belongs to lab 2.
- Backing file `/var/lib/llwl-storage.img`, 256 MB, sparse. Volume group **`llwlvg`**. Logical
  volumes **`alpha`** and **`beta`**. Mountpoints `/srv/llwl-storage/{alpha,beta}`.
- `LAB_STATE=/var/lib/llwl-labs`, `MANIFEST=$LAB_STATE/lab3.manifest` — same as lab 2.
- Service account **`llwlcollect`**, system uid, `/usr/sbin/nologin`. Units
  **`llwl-collector.service`** and **`llwl-nightly-cleanup.service`**. Collector log
  `/srv/llwl-storage/alpha/collector.log`.
- `requires.txt` contains exactly: `lvm2`, `parted`, `lsof`.
- `setup.sh` installs no packages, ever. It only creates; it never deletes a path it does not own.
- Every script: `set -euo pipefail`, sources `../lib/common.sh`, tab-indented, shellcheck clean
  under `shellcheck -x --source-path=SCRIPTDIR`. No warning is disabled to make it pass.
- `check.sh` exits exactly 1 and prints at least one `FAIL` line on a planted lab; it never fixes.
- `teardown.sh` checks every manifest entry against an allow-list written into the script before
  acting. It must never `vgremove` a group other than `llwlvg`, never `losetup -D`, and never
  detach a loop device whose backing file is not `/var/lib/llwl-storage.img`.
- **Loop devices, device-mapper and LVM are global to the Mac**, shared across OrbStack machines
  and surviving `orb delete`. Anything that leaks must be cleaned by hand or by step 0.
- No privilege-escalation exercises. No `docker` group. Gender-neutral pronouns in comments.

## Review Focus

Five things the spec implies that no single task's happy path exercises. Each has a test added to
the task that owns the code.

1. **An `/etc/fstab` line for a lab mount without `nofail`** must `FAIL`, because this is the one
   failure that costs an evening rather than a reboot. Owned by Task 7.
2. **A pre-existing, unrelated `/etc/fstab` warning** must *not* fail the lab — otherwise
   `check.sh` is unpassable on Luke's real machine and unfixable from inside the lab. Task 7.
3. **Solving by `lvextend --resizefs`** must `FAIL`, with a message saying why it was wrong. It is
   the most likely wrong answer and it genuinely makes the symptom disappear. Task 7.
4. **Solving by stopping the collector** must `FAIL`. It also makes `df` healthy and is the other
   tempting non-fix. Task 7.
5. **Running `check.sh` before `lvm2` is installed** must report missing tooling and exit 1, not
   crash with `command not found` (exit 127), which the harness treats as a broken lab. Task 7.

---

## File Structure

| File | Responsibility |
|---|---|
| `tools/vmtest.sh` | widened unit match; `loop`, `lvm`, `mount` sources; four new sabotages; step 0 clears LVM/loop |
| `exercises/lib/common.sh` | storage probes shared by `check.sh` and `teardown.sh` |
| `exercises/lab3/requires.txt` | `lvm2`, `parted`, `lsof` |
| `exercises/lab3/setup.sh` | plants image, tree, seed files, account, two units, manifest |
| `exercises/lab3/teardown.sh` | allow-listed removal of mounts, LVs, VG, PVs, loop, paths, account, units |
| `exercises/lab3/check.sh` | four tiers plus a standing safety section |
| `exercises/lab3/solutions/bennett.sh` | reference solution, resilient to the cold-dm flake |
| `exercises/lab3/README.md` | the lab as Luke reads it |
| `README.md`, `exercises/README.md`, `tools/README.md`, `exercises/lab2/README.md` | ladder, conventions, limitations, corrected promise |

---

### Task 1: Harness sees `llwl` anywhere in a unit name

Lab 3's mount unit is `srv-llwl\x2dstorage-alpha.mount`, which does not *begin* with `llwl`.

**Files:**
- Modify: `tools/vmtest.sh` (`LEFTOVER_GLOBS`, the `unit` source, `SELFTEST_CATALOGUE`,
  `selftest_cleanup`, `fire_sabotage`)

**Interfaces:**
- Produces: sabotage name `leak-mountunit`, fired at `after-teardown`.

- [ ] **Step 1: Add the `leak-mountunit` sabotage, catalogue entry, implementation and cleanup**

Implementation writes an inert file (not a valid mount, never started) at
`/etc/systemd/system/srv-llwl\x2dstorage-alpha.mount` and cleanup `rm -f`s it. Catalogue text must
say it is invisible to the current glob because the name does not start with `llwl`.

- [ ] **Step 2: Run it and watch it go red**

Run: `LLWL_SELFTEST=leak-mountunit tools/vmtest.sh lab2`
Expected: exit 1, `SELFTEST FAIL  the lifecycle went green with sabotage "leak-mountunit" applied`

- [ ] **Step 3: Widen both matchers**

In `LEFTOVER_GLOBS` replace `/etc/systemd/system/llwl-*` and `/etc/systemd/system/*/llwl-*` with
`/etc/systemd/system/*llwl*` and `/etc/systemd/system/*/*llwl*`. In the `unit` source replace
`grep "^llwl"` with `grep "llwl"`. Comment why: a unit's filename is derived from its mountpoint,
so the lab's name lands in the middle.

- [ ] **Step 4: Verify caught, and nothing else broke**

Run: `LLWL_SELFTEST=leak-mountunit tools/vmtest.sh lab2` → exit 0, `SELFTEST PASS`
Run: `tools/vmtest.sh lab1 && tools/vmtest.sh lab2` → both exit 0
Run every existing sabotage (`leak-unit leak-group leak-account leak-masked leak-sudoers
leak-setuid widen-group`) → all exit 0

- [ ] **Step 5: Commit**

---

### Task 2: `loop` and `mount` sources

Both can be exercised against lab 2, because neither needs `lvm2`.

**Files:**
- Modify: `tools/vmtest.sh`

**Interfaces:**
- Produces: sources `loop` and `mount`; sabotages `leak-loop`, `leak-mount`.

- [ ] **Step 1: Add both sources in `note` mode**

```
'loop|note|losetup --list --noheadings --output NAME,BACK-FILE 2>/dev/null | sed "s/^ *//" | tr -s " " | sort'
'mount|note|findmnt --noheadings --raw --output TARGET,SOURCE,FSTYPE 2>/dev/null | grep llwl | sort'
```

Both must exit 0 on a machine with nothing to report — `grep` with no match is mid-pipeline, so
`sort` sets the status. Add a comment that `loop` reports **host-global** state: OrbStack machines
share the kernel, so this is not confined to the test machine.

- [ ] **Step 2: Add `leak-loop` and `leak-mount` sabotages, with cleanup**

`leak-loop`: `truncate --size=1M /var/lib/llwl-selftest.img` then `losetup --find` it. Cleanup
detaches **only** that device, found by backing file, and removes the image.
`leak-mount`: `mkdir -p /srv/llwl-selftest-mnt` and mount a tmpfs on it. Cleanup unmounts then
removes the directory.

- [ ] **Step 3: Watch both red**

Run: `LLWL_SELFTEST=leak-loop tools/vmtest.sh lab2` and `LLWL_SELFTEST=leak-mount tools/vmtest.sh lab2`
Expected: each exits 1, each prints a `NOTE  source <name> is REPORTED ONLY` line naming the leak.
The note proves the measurement works; the exit 1 proves the verdict is missing.

- [ ] **Step 4: Promote both to `fail`, re-run, and check the labs**

Expected: both sabotages exit 0 with `SELFTEST PASS`; `lab1` and `lab2` still exit 0 with no notes.

- [ ] **Step 5: Delete `'NFS exports, and anything mounted'` from `UNMEASURED` and commit**

---

### Task 3: `lvm` source, and step 0 clears global storage state

The `lvm` source cannot be promoted yet — no lab installs `lvm2`, so no sabotage can create a
volume group. It ships in `note` mode and Task 9 promotes it.

**Files:**
- Modify: `tools/vmtest.sh`

**Interfaces:**
- Produces: source `lvm` (note mode); step 0 clears `llwlvg` and lab-owned loop devices.

- [ ] **Step 1: Add the `lvm` source in `note` mode**

```
'lvm|note|{ vgs --noheadings --options vg_name 2>/dev/null; lvs --noheadings --options vg_name,lv_name 2>/dev/null; } | sed "s/^ *//" | tr -s " " | sort'
```

Must produce empty output and exit 0 on a machine with no `lvm2` — verify this explicitly, since
labs 1 and 2 run on exactly that machine.

- [ ] **Step 2: Extend step 0 to clear lab-owned LVM and loop state**

Deactivate and remove **only** a volume group named `llwlvg`; detach **only** loop devices whose
backing file is `/var/lib/llwl-storage.img`; remove that image. Every removal printed, same as the
user and group sweep. Guard the whole block on `command -v vgs`. This exists because the state is
global and is *not* destroyed by `orb delete`, which every other lab could assume.

- [ ] **Step 3: Verify**

Run: `tools/vmtest.sh lab1 && tools/vmtest.sh lab2` → both exit 0, `lvm` appears in the banner as
`REPORTED ONLY`, no notes printed.

- [ ] **Step 4: Commit**

---

### Task 4: Storage probes in `common.sh`

**Files:**
- Modify: `exercises/lib/common.sh`
- Test: `tools/test-common.sh`

**Interfaces:**
- Produces, all returning 1 for "no" and safe when the thing is absent, callable inside `if`:
  - `vg_exists <vg>`
  - `lv_exists <vg> <lv>`
  - `vg_free_extents <vg>` → prints an integer, `0` if absent
  - `loop_device_for <backing-file>` → prints device path or nothing
  - `is_mountpoint <path>`
  - `fs_of <path>` → prints the source device backing the filesystem holding `path`
  - `deleted_files_held_open <mountpoint>` → prints `pid command path` per held-open deleted file
  - `fstab_lines_missing_nofail <pattern>` → prints offending `/etc/fstab` lines
  - `have_lvm` → 1 when `vgs`/`lvs` are not installed

`deleted_files_held_open` walks `/proc/*/fd` and does **not** call `lsof`: the README teaches
`lsof` because that is what people use, but the checker must work before Luke has installed it.

- [ ] **Step 1: Add unit tests to `tools/test-common.sh`**

Cover: `have_lvm` false on a stock machine; `is_mountpoint` true for `/` and false for `/etc`;
`deleted_files_held_open` finds a file held by a `systemd-run` holder after `rm` and finds nothing
once it is stopped; `fstab_lines_missing_nofail` flags a line without `nofail` and ignores one with
it; `vg_free_extents` prints `0` for a nonexistent VG.

- [ ] **Step 2: Run them and watch them fail**

Run: `orb -m llwl-test sudo /tmp/llwl/tools/test-common.sh` (after a `tools/vmtest.sh lab2 --keep`
to sync the repo in). Expected: failures naming the undefined functions.

- [ ] **Step 3: Implement the probes**

- [ ] **Step 4: Run the tests to green, then shellcheck, then commit**

---

### Task 5: `setup.sh` and `requires.txt`

**Files:**
- Create: `exercises/lab3/setup.sh`, `exercises/lab3/requires.txt`

**Interfaces:**
- Consumes: `common.sh` probes from Task 4.
- Produces: manifest `/var/lib/llwl-labs/lab3.manifest` with kinds `path`, `unit`, `user`, `note`,
  and three new kinds **`vg`**, **`loop`**, **`mount`** that Task 6 consumes.

- [ ] **Step 1: Write `requires.txt`** — `lvm2`, `parted`, `lsof`, one per line, with a comment
  line explaining it is the harness's copy of what the README asks Luke to install.

- [ ] **Step 2: Write `setup.sh`**

Plants, in order: `/var/lib/llwl-storage.img` (256 MB sparse, `truncate`);
`/srv/llwl-storage/{alpha,beta}` each holding a seed file whose contents say it will be hidden by a
mount; the `llwlcollect` system account; `llwl-collector.service`; `llwl-nightly-cleanup.service`;
the manifest.

`llwl-collector.service` **must** carry `ConditionPathIsMountPoint=/srv/llwl-storage/alpha` — the
one line stopping a curious learner from pointing an unbounded writer at the root filesystem. It
runs as `llwlcollect`, appends to `collector.log` until `ENOSPC`, and is planted disabled and
stopped.

`llwl-nightly-cleanup.service` is a oneshot that `rm`s `collector.log` and does not signal the
collector. It must read as a plausible script someone wrote, not as sabotage.

Section 0, before anything is written: refuse to plant if `llwlvg` exists and the manifest does not
claim it, or if `/srv/llwl-storage` is a mountpoint this lab does not own. Claim-before-destroy,
exactly as lab 2's section 0.

Re-planting over a solved lab **re-arms the defect and does not touch Luke's LVM stack**: restart
the collector, run the cleanup oneshot. Say so in a comment, because it differs from labs 1 and 2.

- [ ] **Step 3: Plant it and check by hand**

Run `sudo ./setup.sh` in `llwl-test`; confirm the image, tree, seed files, account and both units
exist; confirm the collector is `inactive` and that `systemctl start llwl-collector` is a no-op
that does **not** write to `/`; confirm a second `sudo ./setup.sh` succeeds.

- [ ] **Step 4: shellcheck, then commit**

---

### Task 6: `teardown.sh`

Built before `check.sh` so later tasks can iterate without hand-cleaning global storage state.

**Files:**
- Create: `exercises/lab3/teardown.sh`

**Interfaces:**
- Consumes: the manifest from Task 5; `common.sh` probes from Task 4.

- [ ] **Step 1: Write it**

Allow-lists as literal arrays, lab 2's pattern: `ALLOWED` paths, `ALLOWED_UNITS`, `ALLOWED_USERS`,
and new `ALLOWED_VGS=(llwlvg)` and `ALLOWED_LOOP_BACKING=(/var/lib/llwl-storage.img)`. Order:
stop units → unmount lab mountpoints → remove lab mount units and `daemon-reload` → `lvremove`,
`vgremove`, `pvremove` for `llwlvg` only → detach only loop devices whose backing file is on the
allow-list → remove paths → delete the account.

A manifest entry naming anything off the allow-list gets a refusal printed and is skipped — it must
never `vgremove` an unknown VG, and never `losetup -D`.

- [ ] **Step 2: Test the refusal path first**

Hand-edit a copy of the manifest to say `vg rootvg` and `loop /dev/loop7`, run teardown, and
confirm both are refused by name and nothing is removed. This is the test that matters most: the
state it operates on is global to the Mac.

- [ ] **Step 3: Test the happy path**

After `setup.sh` plus a hand-built stack, run teardown and confirm `vgs`, `losetup --list` and
`dmsetup ls` are clean and the paths are gone.

- [ ] **Step 4: shellcheck, then commit**

---

### Task 7: `check.sh`

**Files:**
- Create: `exercises/lab3/check.sh`

**Interfaces:**
- Consumes: `common.sh` probes from Task 4.

- [ ] **Step 1: Write the standing safety section**

Runs on every invocation before any tier. Fails on any `/etc/fstab` line referring to a lab path or
`llwlvg` that lacks `nofail` (Review Focus 1). Runs `findmnt --verify`; LLWL-related problems
`FAIL`, everything else is a `note` and does not affect the verdict (Review Focus 2). If `have_lvm`
is false, print a `FAIL` saying which packages are missing and exit 1 rather than letting `vgs`
produce exit 127 (Review Focus 5).

- [ ] **Step 2: Write the four tiers**

Tier 1: `lvm2`, `parted`, `lsof` installed. Tier 2: two PVs, one VG spanning both, both LVs, both
ext4, **and free extents remain**. Tier 3: both mounted, both mount units enabled,
`systemd-analyze verify` clean on each, and the `llwlcollect` account can actually write to
`/srv/llwl-storage/alpha` — the `chown` step. Tier 4: the conjunction from the spec — no deleted
file held open under either mountpoint, free extents still remain (Review Focus 3), and the
collector is active and writing (Review Focus 4).

Each failure says what is wrong in one sentence and does not say how to fix it, except tier 4's
`lvextend` case, which must explain why growing the volume was the wrong answer.

- [ ] **Step 3: Verify it fails correctly on a planted lab**

Run `./check.sh` after `setup.sh`. Expected: exit exactly 1, at least one line starting `FAIL`.

- [ ] **Step 4: Verify each Review Focus case by hand**

Add an fstab line without `nofail` → FAIL; with `nofail` → not that FAIL. Solve, then `lvextend
--resizefs` → FAIL naming the volume group. Solve, then `systemctl stop llwl-collector` → FAIL.
Uninstall `lvm2` → FAIL with exit 1, not 127.

- [ ] **Step 5: shellcheck, then commit**

---

### Task 8: `solutions/bennett.sh`, and the first green `vmtest.sh lab3`

**Files:**
- Create: `exercises/lab3/solutions/bennett.sh`

- [ ] **Step 1: Write it**

Builds the whole stack, then fixes the defect by restarting the collector. Must survive the cold
device-mapper flake: wrap `lvcreate` in a helper that tries plainly, and on failure retries once
and then falls back to `--zero n`. Comment that this is an OrbStack shared-kernel artefact, not a
lesson, and that `udevadm settle` was measured and does **not** fix it.

- [ ] **Step 2: Run the full lifecycle**

Run: `tools/vmtest.sh lab3`
Expected: exit 0, `PASS  lab3 is well-formed`. This is the task's real test and the first time all
four scripts are exercised together, including the re-plant-over-solved step.

- [ ] **Step 3: Confirm nothing leaked globally**

Run `orb -m llwl-test sudo vgs`, `losetup --list`, `dmsetup ls` → all empty. The harness's own
sources should already have caught a leak; this is the independent check, because the state is
host-global.

- [ ] **Step 4: shellcheck, then commit**

---

### Task 9: Promote the `lvm` source

Now possible: lab 3 installs `lvm2`, so a sabotage can make a volume group.

**Files:**
- Modify: `tools/vmtest.sh`

- [ ] **Step 1: Add a `leak-lvm` sabotage**

Creates a small image, loop-mounts it, `pvcreate` and `vgcreate llwlselftestvg` on it. A distinct
VG name, not `llwlvg`, so it cannot collide with the lab or with teardown's allow-list. Cleanup
removes the VG, detaches the device and deletes the image.

- [ ] **Step 2: Watch it red in note mode**

Run: `LLWL_SELFTEST=leak-lvm tools/vmtest.sh lab3` → exit 1 with a `NOTE  source lvm` line.

- [ ] **Step 3: Promote `lvm` to `fail`, re-run**

Expected: exit 0, `SELFTEST PASS`. Then `tools/vmtest.sh lab1`, `lab2`, `lab3` all exit 0.

- [ ] **Step 4: Commit**

---

### Task 10: `exercises/lab3/README.md`

**Files:**
- Create: `exercises/lab3/README.md`

- [ ] **Step 1: Write it**

Lab 2's register and structure. Opens with what to install. Four parts matching the tiers, each
explaining *why* before *what*. Contains: the volume-group-versus-logical-volume distinction in
two sentences; `systemd-escape --path --suffix=mount` and the fact that the unit's name is not a
choice; the `df`-versus-`du` contradiction stated as a puzzle before it is explained;
`sudo lsof +L1 /srv/llwl-storage/alpha` with its real output and a sentence on what `+L1` means;
one paragraph on `/proc/<pid>/fd` as where `lsof` reads from and what to use when you cannot
install anything; and the `lvextend` trap named explicitly as a thing that works and is still
wrong. Closes with a forward pointer to lab 4.

A troubleshooting section carries the `lvcreate` cold-dm error text verbatim and says to retry.

Closes with the deliverables, in lab 2's wording: a branch, a PR, `notes/lab3-luke.md` saying what
he found and why growing the volume was the wrong answer, and `solutions/luke.sh`. Note in a
comment that lab 5 builds its argument against `solutions/luke.sh`, so that file matters later.

LV sizes are given as a **range**, not exact values, so tier 2's free-extent check and tier 4's
fill both stay honest without the lab becoming dictation.

- [ ] **Step 2: Solve the lab by hand from the README alone**

As a non-root user in a fresh machine, without opening `solutions/`. Every place you stop, guess or
reach for the solution is a README bug — this is the step that caught the worst bug in lab 2. Fix
and repeat.

- [ ] **Step 3: Commit**

---

### Task 11: Documentation sweep

**Files:**
- Modify: `README.md`, `exercises/README.md`, `tools/README.md`, `exercises/lab2/README.md`

- [ ] **Step 1: `README.md`** — rewrite the ladder to the ten rows from the labs 3–5 plan, with
  lab 3 as "where the files actually live".

- [ ] **Step 2: `exercises/README.md`** — add Bennett's standing rule that **every lab is
  self-contained** and may not assume a previous lab's state survives; document the new manifest
  kinds `vg`, `loop` and `mount` and their allow-list requirements; note that `check.sh` may read
  `/proc` but must not depend on packages the learner has not installed yet.

- [ ] **Step 3: `exercises/lab2/README.md`** — correct the closing promise, which currently points
  at `/srv/llwl-projects` as lab 3's subject. Lab 3 uses its own storage; the sentence should
  survive as a forward pointer without promising the same path.

- [ ] **Step 4: `tools/README.md`** — document the `loop`/`lvm`/`mount` sources; state plainly that
  this state is **host-global and survives `orb delete`**, that two concurrent `vmtest.sh` runs
  would collide on `llwlvg`, and that the harness cannot reboot the machine so reboot survival is
  proven only by proxy (units enabled, `systemd-analyze verify` clean).

- [ ] **Step 5: Final verification**

Run: `shellcheck -x --source-path=SCRIPTDIR exercises/lab*/*.sh exercises/lab*/solutions/*.sh exercises/lib/common.sh tools/*.sh`
Run: `tools/vmtest.sh lab1`, `lab2`, `lab3` → all exit 0
Run: every sabotage in the catalogue → all exit 0
Run: `orb -m llwl-test sudo vgs; losetup --list; dmsetup ls` → clean

- [ ] **Step 6: Commit**
