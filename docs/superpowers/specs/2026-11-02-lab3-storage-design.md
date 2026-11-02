# Lab 3 — A filesystem of its own: partitions, LVM, and a full disk that isn't

Status: design, ready for Bennett's read. A builder check has been run against it and its findings
are folded in; the calls made in response are listed under *Calls made after the builder check* so
they can be overruled while reading.

Supersedes the one-paragraph sketch of lab 3 in the labs 3–5 plan.

## Why this lab, and why here

Lab 2 closed with a `df`/`du` preview and a written promise that lab 3 would be about where the
files actually live. This is that lab.

It also has a second job. Bennett wants Luke moving quickly toward Ansible, Puppet and SLURM, and
the storage vocabulary of real infrastructure is LVM — physical volumes, volume groups, logical
volumes. A SLURM node and a Puppet-managed fleet both assume you can read `pvs`, `vgs` and `lvs`
without flinching. Teaching plain `mkfs` on a loop device would be shorter and would leave him
unable to read the first storage manifest he meets.

The through-line from lab 2 continues: lab 2 taught that **ownership is a number, not a name**.
Lab 3 teaches that **free space is not a property of a directory** — it belongs to a filesystem,
and two directories a centimetre apart in the tree can disagree completely about whether the disk
is full.

## Tone

Carried forward from lab 2 and non-negotiable. Luke is a beginner who is getting better fast. No
privilege-escalation exercises. Nothing that punishes him for not knowing a thing the lab has not
taught. The lab may let him take a wrong turn, but it must tell him *why* it was wrong rather than
just marking him down.

## Learning objectives

By the end Luke can:

1. Read a storage stack from the bottom up: backing device → partition → physical volume → volume
   group → logical volume → filesystem → mountpoint.
2. Build that stack: `losetup`, `parted`, `pvcreate`, `vgcreate`, `lvcreate`, `mkfs.ext4`.
3. Explain why a volume group is worth having — it pools space across devices, and the pool is
   shared while the logical volumes carved from it are not.
4. Make a mount survive a reboot with a systemd `.mount` unit, and check his work with
   `systemd-analyze verify` and `findmnt --verify` before trusting it.
5. Diagnose a filesystem that is full when `du` says it is empty, by finding the deleted file a
   process still holds open — with `lsof +L1`, and with `/proc/<pid>/fd` when there is no `lsof`.
6. Say why growing the volume was the wrong answer even though it worked.

## Premise

The LLWL collector has outgrown living on the root filesystem. Ops has handed over a 256 MB disk
image and told Luke to put the *alpha* and *beta* data sets onto storage of their own, so that one
filling up cannot take the machine down with it.

Then the thing he built fills up, and the obvious explanation is wrong.

## The path: `/srv/llwl-storage`

**Bennett's decision.** Lab 3 gets its own root, `/srv/llwl-storage/{alpha,beta}`, rather than
sharing lab 2's `/srv/llwl-projects`.

The builder check found the hazard that forced this question. Lab 2's `setup.sh` runs
`chown --recursive` and a `find … -exec chmod` over `/srv/llwl-projects`, and its `teardown.sh`
runs `rm -rf` on it. With lab 3 mounted there, lab 2's own scripts would descend into live
filesystems and lab 2's teardown would delete into a mount. The alternatives were to make lab 2's
shipped scripts mount-aware — permanent coupling between labs that are meant to be independent —
or to have lab 3 refuse to plant while lab 2 was present. Bennett chose separation.

Both paths are already covered by the harness glob `/srv/llwl*`.

**Consequence:** lab 2's closing section promises `/srv/llwl-projects` as lab 3's subject. It needs
a one-line edit so the promise matches what lab 3 does. The narrative is "storage of its own for
the collector", not "the tree you built last time".

## Decisions taken (Bennett's, during brainstorming)

- **The defect is a deleted file a process still holds open.** Chosen over a plain full disk
  because it is the one storage bug where the obvious tool lies to you.
- **Self-contained, like lab 2** — and Bennett made this a standing rule for *every* lab, not just
  this one. `exercises/README.md` gains the rule.
- **Both halves: build it, then fix it.** Luke builds the storage stack first and the defect lands
  on what he built.
- **Full LVM, not a thinner version.** On the grounds that Luke absorbs quickly and this is the
  vocabulary he needs next.
- **A longer lab 3** rather than trimming the LVM content.
- **Two logical volumes**, alpha and beta, from one volume group.
- **The break is explicit, not automatic.** The README tells Luke to run the nightly cleanup job
  and watch what happens, rather than wiring it to fire when his mount unit activates. Automatic
  is a better moment and a much worse debugging experience when it misfires.
- **Lab 3 moves to its own path**, above.

## Goals, non-goals, anti-goals

**Goals.** The six learning objectives above. A lab that is long but never confusing.

**Non-goals.** RAID, thin provisioning, snapshots, filesystems other than ext4, quotas, encrypted
volumes. Real disks — everything is loop-backed.

**Anti-goals** — things that would make this a failure even if it technically worked:

- Luke ends up typing commands he does not understand because the README gave him a recipe. Every
  command he runs should be one he could explain afterwards.
- The lab strands his machine at boot. See Safety.
- The lab fills the **root** filesystem. See call 2.
- He fixes the full filesystem by growing the volume, the checker goes green, and he leaves
  believing that was the fix.
- The harness calls the lab clean while LVM state, a loop device or a mount unit is still on the
  machine. See *Harness work this lab requires* — this is currently true and must be fixed.

## What `setup.sh` plants

1. **A backing file**, `/var/lib/llwl-storage.img`, 256 MB, sparse (`truncate`). Covered by the
   harness glob `/var/lib/llwl-*`.
2. **`/srv/llwl-storage/`** with `alpha/` and `beta/` subdirectories holding a couple of seed
   files — so that when Luke mounts a filesystem over `alpha/` he can discover for himself that
   the old contents are still there underneath, hidden. A free lesson, and a classic real mistake.
3. **`llwl-collector.service`** — writes a growing log into `/srv/llwl-storage/alpha/`. Planted
   disabled and stopped. Carries `ConditionPathIsMountPoint=` (call 2).
4. **`llwl-nightly-cleanup.service`** — a oneshot that "frees space" by `rm`-ing the collector's
   log without telling the collector. This is the planted defect, and the README tells Luke to run
   it. Deliberately a plausible script, not a sabotage: deleting a log to reclaim space is what a
   reasonable person does.
5. **No packages.** `setup.sh` must not install anything (standing repo rule). `lvm2`, `parted`
   and `lsof` go in `exercises/lab3/requires.txt` for the harness, and in the README as something
   Luke installs by hand. **This is the first lab to use `requires.txt`.**

## Tiers

### Tier 1 — read the stack that isn't there

`df -h` and `findmnt` show `/srv/llwl-storage` is an ordinary directory on the root filesystem.
`llwl-collector.service` is not running. There is a 256 MB file nobody has done anything with.
Luke installs `lvm2`, `parted` and `lsof` here, at the top, which also buys the settling time
call 6 needs.

### Tier 2 — build it

`losetup --find --show --partscan` for a block device. `parted` for a GPT label and two partitions.
`pvcreate` on both, `pvs`. `vgcreate llwlvg` across both — and `vgs` shows a pool larger than
either partition, which is the entire argument for volume groups. `lvcreate` twice, for `alpha` and
`beta`, **deliberately not consuming the whole group**. `mkfs.ext4` on each.

Checks: two PVs, one VG spanning both, two LVs, two ext4 filesystems, and free extents remaining in
the VG. The free extents are load-bearing — they are what makes tier 4's trap real.

### Tier 3 — mount it, durably, and make it writable

Two systemd `.mount` units under `/etc/systemd/system/`, enabled and started.
`systemd-escape --path --suffix=mount /srv/llwl-storage/alpha` gives the required filename, and the
lab teaches that the name is not a choice. `systemd-analyze verify` on each unit and
`findmnt --verify` before he trusts anything.

Then the step the builder check surfaced: **a freshly made filesystem is `root:root 0755`**, so the
collector's service account cannot write to it and the mount he just made is useless. He has to
`chown` the mountpoint. This is taught, not sprung — see call 3.

Also here: the seed files he saw in tier 1 have vanished under the new mounts. The README asks him
where they went and makes him prove the answer by unmounting.

### Tier 4 — it fills up, and the obvious answer is wrong

He starts the collector, runs the nightly cleanup job, and looks:

- `alpha` at 97%, writes failing.
- `beta`, same disk, same volume group, at 1%.
- `du -sh` on alpha: a few kilobytes.
- `df` on alpha: 81 MB used.

Both are telling the truth. He finds the held-open descriptor with the tool everyone actually
reaches for:

    $ sudo lsof +L1 /srv/llwl-storage/alpha
    COMMAND   PID USER  FD  TYPE DEVICE SIZE/OFF NLINK NODE NAME
    tail    71912 root   3r  REG   0,48  8388608     0 4324 .../big.log (deleted)

`+L1` means "open files with fewer than one link" — which is exactly what a deleted-but-open file
is, and is worth saying out loud, because it explains what deleting a file actually does. The
`NLINK 0` column is the whole lesson in one number.

Then one paragraph, not more, on `/proc/<pid>/fd`: that is where `lsof` is reading from, the kernel
prints `(deleted)` after the path, and it is what you use on a box where you are not allowed to
install anything. Luke should see it once so `lsof` is not magic.

He reclaims the space by restarting the collector. `df` drops to 1% instantly.

**The trap.** There are free extents in the VG, so `lvextend --resizefs` genuinely works and the
symptom genuinely disappears: 97% → 69%, measured. The 80 MB is still wasted and the descriptor is
still held. `check.sh` must fail this and say why.

## The ungameable check

Tier 4's check cannot be "is `df` below some threshold", because growing the volume satisfies that.
It is a conjunction, evaluated at check time:

1. **No process holds a deleted file open** on either LLWL filesystem. `check.sh` measures this
   by walking `/proc/*/fd` rather than by calling `lsof`, deliberately: the README teaches `lsof`
   because it is what people use, but the checker must not depend on a package the learner may not
   have installed yet, and `/proc` is always there. Scoped to the lab's mountpoints so a learner's
   own deleted scratch file elsewhere cannot trip it.
2. **The volume group still has free extents.** Growing alpha to make the symptom go away consumes
   them, so this fails the 2am answer without `check.sh` ever needing to know what size Luke chose.
3. **The collector is running and writing successfully.** Killing the service forever also makes
   `df` healthy, and it is the other tempting non-fix.

Condition 2 is what replaces "record alpha's original size", which `setup.sh` cannot do because
alpha does not exist at plant time.

## Safety

The sharpest risk is **stranding the machine at boot**, and it is the one failure in this course
that costs an evening rather than a reboot. The second sharpest, found by the builder check, is
**filling the root filesystem** — see call 2.

- Mount units are preferred over `/etc/fstab` precisely because a unit is a new file in a new
  location that `teardown.sh` can remove, while `/etc/fstab` is a shared system file the lab must
  edit in place.
- If Luke uses `/etc/fstab` anyway, **`check.sh` fails any LLWL line lacking `nofail`**, and says
  why in one sentence. Not optional, not a warning.
- `check.sh` runs `findmnt --verify` on every invocation as a standing safety check — scoped per
  call 5.
- `teardown.sh` unmounts, disables and removes only its own mount units, deactivates and removes
  only `llwlvg`, detaches only the loop device backed by its own image file, and refuses anything
  else — the allow-list and two-gate pattern from lab 2's teardown. It must never run `vgremove`
  without checking the VG name, never `losetup -D`, and never touch a loop device whose backing
  file is not the lab's.
- `setup.sh` refuses to plant if a volume group named `llwlvg` exists that its own manifest does
  not claim, or if `/srv/llwl-storage` is already a mountpoint it does not own — the
  claim-before-destroy pattern from lab 2.

## Calls made after the builder check

Six questions came back that a sensible builder could settle. Settled as follows, listed so they
can be overruled while reading.

1. **Re-planting over a solved lab re-arms the defect; it does not demolish Luke's stack.**
   `tools/vmtest.sh` step 4 requires `setup.sh` to succeed over a solved lab and `check.sh` to go
   red afterwards. Lab 3 is unlike labs 1 and 2 in that most of the solved state is *learner-built*
   — the LVM stack is his, not the lab's — and a `setup.sh` that tore it down would be a
   `setup.sh` that destroys learner work, against the grain of the whole repo. So a re-plant
   restarts the collector and re-runs the cleanup job, tier 4 goes red, and tiers 1–3 stay green.
   The README and `tools/README.md` must say plainly that re-planting lab 3 restores the *defect*,
   not the bare machine, and that starting over means running `teardown.sh` first.

2. **The collector cannot run before its filesystem exists.** It carries
   `ConditionPathIsMountPoint=/srv/llwl-storage/alpha`, so a curious learner who starts it in tier 1
   gets a no-op rather than an unbounded writer filling the root filesystem. Once the mount is
   there it writes until `ENOSPC`, which is also what makes it fill an alpha of whatever size Luke
   chose (question 5). The unit's condition is itself worth a sentence in the README — a service
   that "starts" and does nothing is a thing he will meet again.

3. **The collector runs as a service account, and the `chown` is taught.** House style from lab 2:
   a system uid with `nologin`. A fresh `mkfs.ext4` mounts `root:root 0755`, so after tier 3's
   mount the collector still cannot write. Rather than let that be an unflagged trap, tier 3 states
   it: making a filesystem does not make it yours. `check.sh` verifies the service account can
   actually write to the mountpoint.

4. **The README gives LV size ranges, not exact sizes.** Enough to keep tier 2's free-extent check
   and tier 4's fill both honest without turning the lab into dictation. The collector writing
   until `ENOSPC` does the rest.

5. **`findmnt --verify` failures are scoped to lines this lab could have caused.** It reads the
   whole of `/etc/fstab`, and a pre-existing unrelated warning on Luke's real machine must never
   make the lab unpassable. LLWL-related problems are `FAIL`; anything else is reported as a note
   and does not affect the verdict.

6. **`solutions/bennett.sh` works around the cold device-mapper flake — and `udevadm settle` is
   NOT the way.** This was measured after the first draft said it would be, and the draft was
   wrong. See *The cold device-mapper flake* below for what actually happens and what the
   reference solution must do.

## Harness work this lab requires

The gate run turned up a genuine blind spot, and it must be closed **with** lab 3 rather than
after it.

1. **Mount units are invisible.** The canonical name for this lab's mount unit is
   `srv-llwl\x2dstorage-alpha.mount`, which does **not** begin with `llwl`. The `unit` source greps
   `^llwl` and the path globs match `/etc/systemd/system/llwl-*`, so neither sees it. Both need
   widening to match `llwl` anywhere in the name.
2. **LVM and loop devices are invisible.** No source covers volume groups, logical volumes or loop
   devices. Lab 3 needs new sources for them, added in note mode and promoted only after a sabotage
   has been seen defeating them — the rule the harness now enforces on itself.
3. A `mount` source was already anticipated for lab 4; it is cheap to add here and lab 4 inherits
   it. The matching line comes off `UNMEASURED` only in the commit that adds it.
4. New source commands must tolerate a machine with no `lvm2` installed, since labs 1 and 2 run on
   one.
5. **Step 0 must clear lab-owned LVM and loop state.** Unlike users and groups, this state is
   global to the Mac and is not destroyed with the machine. Same allow-list rules as teardown:
   only `llwlvg`, only loop devices backed by the lab's own image file.

## The cold device-mapper flake

Measured, after the first draft of this document guessed at a fix and guessed wrong.

The **first** logical volume created after the host kernel's device-mapper has been idle fails:

    # lvcreate --size 100M --name alpha llwlvg
    Failed to open llwlvg/alpha for wiping and zeroing.
    Aborting. Failed to wipe start of new LV.          exit 5

`lvcreate` creates the mapping, then tries to open `/dev/llwlvg/alpha` to zero its first blocks,
and the device node is not there yet. What was tried:

| Attempted fix | Result |
|---|---|
| `udevadm settle` then retry | **fails**, exit 5, identical error |
| `udevadm control --reload-rules` + `udevadm trigger` | inconclusive — test was contaminated, see below |
| plain retry of the same command | **fails** — it failed twice in a row by hand |
| `lvcreate --zero n` | **works**, with `WARNING: Logical volume llwlvg/alpha not zeroed` |
| any `lvcreate` afterwards | **works** — once one device exists, the problem is gone |

So the reference solution must not rely on settling or on retrying alone. It should retry, and
fall back to `--zero n`, treating the warning as acceptable. This is a development-environment
artefact rather than a lesson: Luke is on his own Ubuntu box, where device-mapper is normally warm
from boot, so the README gets a short troubleshooting note and not a tier.

## OrbStack machines share loop devices, device-mapper and LVM

The larger finding, and it was an accident — a second probe machine saw the first machine's volume
group:

    settleprobe2 # vgs
      VG     #PV #LV #SN Attr   VSize   VFree
      llwlvg   2   2   0 wz--n- 248.00m 88.00m

    settleprobe2 # dmsetup ls
      llwlvg-alpha  (252:0)
      llwlvg-beta   (252:1)

Neither the volume group nor those mappings were created on that machine. OrbStack machines share
the host kernel, so loop devices, device-mapper mappings and therefore LVM metadata are **global
to the Mac**, not per-machine. This also invalidated the udev-reload test above, which is why that
row says inconclusive.

Consequences, all for the harness rather than for Luke:

1. **This state survives `orb delete`.** A leaked volume group is not cleaned up by destroying the
   test machine, which is the assumption every other lab has been able to make.
2. **`tools/vmtest.sh` step 0 must clear lab-owned LVM and loop state**, not just `llwl*` users and
   groups, or a leak from one run poisons the baseline of the next.
3. **The new `lvm` and `loop` sources measure host-global state.** Fine for a pre-versus-final
   diff inside one run, and it must be written down, because the sources are not measuring what a
   reader would assume.
4. **Two concurrent `vmtest.sh` runs would collide** on the name `llwlvg`. Out of scope to fix;
   worth a line in `tools/README.md`.
5. **`teardown.sh` removing `llwlvg` affects the whole Mac.** The allow-list discipline carried
   from lab 2 is not ceremony here — a `vgremove` that trusted a corrupted manifest would reach
   past the disposable machine it was running in.

## Verified on real hardware before writing this

Standing rule: measure, do not assert. All of the following ran on a throwaway `llwl-lvmprobe`
machine, which was deleted afterwards.

| Claim | Result |
|---|---|
| LVM and device-mapper work in an OrbStack machine | yes — `/dev/mapper/control` present, `dm_mod` loads |
| loop device with partition scanning | yes — `losetup --partscan` gives `loop0p1`, `loop0p2` |
| PV / VG spanning two partitions / two LVs | yes — VG 248 MB from a 159 MB and a 95 MB partition |
| two independently-sized filesystems | yes — alpha 90 MB, beta 53 MB |
| `df` and `du` disagree on a held-open deleted file | **yes — `df` 97%, `du` 20 K** |
| `lsof +L1` finds it, whole-system and scoped to a path | yes — `NLINK 0`, size, and `(deleted)`, one line; **`lsof` is not on the stock image**, so it joins `requires.txt` |
| the culprit is also findable without `lsof` | yes — `/proc/<pid>/fd/3 -> …big.log (deleted)` |
| closing the descriptor reclaims instantly | yes — 97% → 1% |
| `lvextend --resizefs` makes the symptom vanish | **yes — 97% → 69%, descriptor still held** |
| systemd `.mount` unit, escaped name | yes — `systemd-analyze verify` clean, mounts, `findmnt --verify` clean |
| the whole stack tears down without residue | yes — no VGs, no loop devices, `/dev/mapper` back to `control` only |

The rough edge first seen here — `lvcreate` failing with `device not cleared` — was chased down
afterwards and has its own section above, along with a second finding about shared kernel state
that the chase turned up.

## Deliverables asked of Luke

Unchanged in shape from lab 2: a branch, a PR, `notes/lab3-luke.md` explaining what he found and
why the volume-extend answer was wrong, and `solutions/luke.sh`.

Lab 5 will use `solutions/luke.sh` as the strawman its configuration-management argument is built
against, so the file matters beyond this lab.

## Known gap

The harness cannot reboot the machine, so it cannot prove the mounts survive a reboot. The proxy is
that the mount units are enabled and `systemd-analyze verify` passes. This belongs in
`tools/README.md` as a stated limitation rather than being quietly implied.

## Out of scope, deliberately

Growing a volume group by adding a PV; `vgextend`; migrating data with `pvmove`. All natural
follow-ons, all better as a later exercise than as more of this one.
