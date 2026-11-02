# Lab 3 — Where the Files Actually Live: Volumes, Mounts, and a Disk That Is Full of Nothing

**Skills:** `losetup`, `parted`, `pvcreate`, `vgcreate`, `lvcreate`, `mkfs.ext4`, `systemd-escape`,
`.mount` units, `df`, `du`, `lsof`, `/proc/<pid>/fd`

## The situation

Two projects are about to start writing real data onto this machine, and the plan is that neither
of them gets to fill the disk for the other. Lab 2 ended on that question: you had built a tree for
two teams and then asked where it actually lives. This time you build the answer.

You are given a 256 MB disk image at `/var/lib/llwl-storage.img`. It is a plain file, sparse, and
nobody has done anything with it. Your job is to turn it into storage:

- the image becomes a **block device** (a loop device),
- the device is cut into **two partitions**,
- both partitions go into one **LVM volume group**, `llwlvg`,
- two **logical volumes**, `alpha` and `beta`, are carved out of the group,
- each gets an **ext4 filesystem**, and each is **mounted** at `/srv/llwl-storage/alpha` and
  `/srv/llwl-storage/beta` by a systemd `.mount` unit, so that it is still there after a reboot.

There is a service on this machine already, `llwl-collector`, running as the service account
`llwlcollect`. It appends samples to `/srv/llwl-storage/alpha/collector.log`. It is supposed to
write onto the volume you are about to build.

And there is a second job, `llwl-nightly-cleanup`, which somebody wrote because alpha kept filling
up. It deletes the collector's log. Keep that in mind. You will meet it in tier 4.

The volume names, the group name and the mount paths are fixed, for the same reason as lab 2's
usernames: `teardown.sh` has to know exactly what it is allowed to take apart, and "the names the
lab gave" is the only safe answer to that. The sizes are yours, within limits.

## Before you start

**Install the tools first:**

```bash
sudo apt install lvm2 parted lsof
./check.sh 1
```

That is all of tier 1, and doing it before anything else buys you something besides a green tier:
a freshly booted machine's device-mapper is cold, and the first `lvcreate` you run on it can fail
for reasons that have nothing to do with you (see **If `lvcreate` fails** below). A few minutes
spent installing and reading is a few minutes of warm-up.

```bash
sudo ./setup.sh        # plants the lab (safe to re-run; see below)
./check.sh             # see where you stand
```

- **Take a Timeshift snapshot first**, the first time. `setup.sh` only creates new files, accounts
  and units and never touches anything that already existed, and `sudo ./teardown.sh` removes all of
  it. But this lab, unlike the last one, makes block devices and edits how your machine mounts
  things, and a snapshot is two minutes against an evening.
- Work as **yourself**, and `sudo` only the command that needs it. `./check.sh` is run as yourself
  too, and asks for your password once.
- **`setup.sh` does not undo your work.** Re-running it on a solved lab puts the *defect* back — tier
  4 goes red again and tiers 1 to 3 stay green — because a script that tore down your volume group
  to reset the lab would be destroying exactly the thing you built. To start from the bare machine,
  run `sudo ./teardown.sh` first.
- **Loop devices and volume groups belong to the kernel, not to a directory.** A reboot discards
  the loop device (the image file stays), and the volume group disappears from view until the loop
  device is attached again. That is expected, and it is why tier 3 matters.

## Where things live

| Path | What it is |
|---|---|
| `/var/lib/llwl-storage.img` | the 256 MB disk image. Sparse: it costs almost nothing until written |
| `/srv/llwl-storage/alpha/` | where alpha's volume is to be mounted |
| `/srv/llwl-storage/beta/` | where beta's volume is to be mounted |
| `/srv/llwl-storage/collector.sh` | the collector's program (working; not your problem) |
| `/srv/llwl-storage/nightly-cleanup.sh` | the cleanup job's program |
| `/etc/systemd/system/llwl-collector.service` | the collector. See the note below |
| `/etc/systemd/system/llwl-nightly-cleanup.service` | the cleanup job |

**Do not run `systemctl enable llwl-collector`.** It has no `[Install]` section on purpose: it is
`static`, which means something else starts it and it is not meant to be enabled. The only units
you enable in this lab are your own mount units.

## Tier 1 — the tools

Install `lvm2`, `parted` and `lsof`, as above. `./check.sh 1` confirms them.

Why those three: `parted` writes partition tables, `lvm2` is the volume manager, and `lsof` is what
you will need in tier 4. `setup.sh` installs none of them, because it is not allowed to install
packages on your machine; you do, because it is yours.

**Verify:** `./check.sh 1`

## Tier 2 — the volume group

Why a volume manager at all: a partition has a size fixed at the moment you cut it, and the
moment alpha needs more room than it was given, the only options are to move things around or start
again. LVM puts a layer between the disk and the filesystem so that "how big is alpha" becomes
a number you can change later without touching the disk.

The distinction to hold onto is this. **The volume group is a pool of space, and it is shared; the
logical volumes are carved out of it, and they are not.** A logical volume has its own size and its
own filesystem, so filling one does not touch the other — but the pool underneath is what decides
how much there is to hand out, and any space you have not carved off is still in the pool.

The order of the layers, bottom to top:

1. Attach the image as a block device, with partition support:
   `sudo losetup --find --show --partscan /var/lib/llwl-storage.img` prints the device it chose.
2. Write a partition table and **two** partitions with `parted`. The checker wants the group to span
   two physical volumes, and cutting two partitions is the way to get them.
3. Mark each partition for LVM and build the group on them: `pvcreate`, then `vgcreate llwlvg`.
4. Carve out `alpha` and `beta` with `lvcreate`.
5. Put ext4 on each: `mkfs.ext4`.

Sizes are a **range**, not a number, and on purpose:

- `alpha` between **80 and 120 MB**,
- `beta` between **40 and 80 MB**,
- and, whatever you pick, **leave free extents in the group**. `check.sh` fails if `vgs` shows none.

You will see in tier 4 why the room matters. For now: a volume group with nothing left in it
cannot grow a volume later, however much you want it to. Look at what is free with `sudo vgs` (the
`VFree` column) and `sudo pvs`.

**If `lvcreate` fails.** On a freshly booted machine `lvcreate` can print `device not cleared`, or
`Failed to wipe start of new LV`, and exit non-zero. **Retry it.** That is a cold device-mapper
race and not a mistake you made; the second attempt almost always works. If it keeps failing
after a few tries, then it is something else, and the error message is where to start.

**Worth reading:** `man losetup` (`--partscan`, `--find`), `man parted` and the `mkpart`
command, `man pvcreate`, `man vgcreate`, `man lvcreate` (`--size`, `--name`), `man vgs` and
`man lvs`.

**Verify:** `./check.sh 2`

## Tier 3 — mounted, and usable

A filesystem that is not mounted is not reachable, and one that is mounted by hand is gone at the
next reboot. You will make both mounts permanent with systemd mount units, which is how this machine
already manages everything else.

Here is the part that surprises people. **A mount unit's name is not a choice.** systemd derives
it from the path it mounts, and a unit whose name does not match its `Where=` is refused. There is
a tool to compute the name:

```bash
systemd-escape --path --suffix=mount /srv/llwl-storage/alpha
```

Run it, and look at what it prints. The slashes became dashes, and the dash in `llwl-storage` had
to be escaped as `\x2d` so that it could not be mistaken for a slash. That output, to the character,
is the file you create in `/etc/systemd/system/`. `man systemd.mount` says why.

A mount unit has a `[Unit]` section, a `[Mount]` section (`What=`, `Where=`, `Type=`, `Options=`),
and an `[Install]` section saying what pulls it in at boot. When you have written both, reload
systemd, then **enable and start** them. `systemctl enable --now <unit>` does both.

Then a second surprise. **A freshly made ext4 filesystem mounts as `root:root` with mode `0755`.**
Making a filesystem does not make it yours. Mount alpha and look:

```bash
ls -ld /srv/llwl-storage/alpha
sudo -u llwlcollect touch /srv/llwl-storage/alpha/probe
```

The collector runs as `llwlcollect`, and it cannot write there. You need to `chown` the mounted
directory to the account that is going to use it (`man chown`). Do it on the *mounted* directory,
not on the empty mount point underneath: once something is mounted there, the underlying directory
is hidden, and the permissions you can see are the filesystem's own.

**If you would rather use `/etc/fstab`:** you can, but one rule is not optional. **Every line
you add for these volumes must carry `nofail`.** Without it, a missing device (and a loop device is
missing after every reboot) stops the machine booting and drops it into emergency mode. And
**remove that line before you run `teardown.sh`**: it refuses to run while `/etc/fstab` names this
lab's storage, because tearing down the device and leaving the line behind is exactly how a machine
ends up unbootable. A `.mount` unit has none of this danger, and it is what `check.sh` verifies.

`check.sh` cannot reboot your machine, so it checks the next best thing: each mount is active, each
unit is **enabled**, and `systemd-analyze verify` has nothing to say about it. Run that last one
yourself:

```bash
sudo systemd-analyze verify srv-llwl\\x2dstorage-alpha.mount
```

Silence is the answer you want.

**Worth reading:** `man systemd.mount`, `man systemd-escape`, `man systemd-analyze` (`verify`),
`man 5 fstab` for the `nofail` option.

**Verify:** `./check.sh 3`

## Tier 4 — the disk that is full of nothing

Everything is built. Now look at it, because the collector has been running, and something is off.

```bash
df -h /srv/llwl-storage/alpha
sudo du -sh /srv/llwl-storage/alpha
```

Here is the puzzle, stated before it is explained. **`df` says alpha is filling up. `du` says it
is nearly empty.** The two tools are asking the same filesystem how much space is used, and they are
giving different answers by an enormous margin. They cannot both be right, and each of them is
measuring something real. The question is what each one is measuring, and what is in the gap.

Think about it for a minute before reading on. `du` walks the directory tree and adds up the
sizes of the files it finds. `df` asks the filesystem how many blocks are allocated. What kind of
file takes blocks and does not appear in the tree?

**A file that has been deleted while a process still has it open.** Deleting a file removes its
*name*; the data stays on disk until nobody holds the file open any more. Here, the nightly cleanup
job ran `rm` on `collector.log` and the collector, which opened the log at startup and has never let
go, goes on writing to it. The name is gone, so `du` cannot see it. The blocks are still allocated,
so `df` can. Every sample the collector writes is space nobody can find a path to.

The tool for this is `lsof`, with one flag that does the whole job:

```bash
sudo lsof +L1 /srv/llwl-storage/alpha
```

`+L1` means "open files with fewer than one link". A *link* is a name for a file; the link count
is how many names point at it, and a file is removed only when that count is zero and no process has
it open. A deleted-but-open file is exactly a file whose link count is zero. Here is what it prints:

```
COMMAND    PID        USER   FD   TYPE DEVICE SIZE/OFF NLINK NODE NAME
bash    270096 llwlcollect    3w   REG  252,0 10864314     0   12 /srv/llwl-storage/alpha/collector.log (deleted)
sleep   270168 llwlcollect    3w   REG  252,0 10864314     0   12 /srv/llwl-storage/alpha/collector.log (deleted)
```

Read the `NLINK` column: `0`. That is the lesson in one column. `SIZE/OFF` is the file's size, ten
megabytes of data you cannot `ls`. `FD` is the file descriptor number, and `3w` means descriptor 3,
open for writing. `NAME` ends in `(deleted)`, which is `lsof`'s own flag for what you are looking at.
(Two lines because the collector is a shell script and its `sleep` child inherited the descriptor.
Ignore the child; the parent is the process to deal with.)

Where does `lsof` get this? From `/proc/<pid>/fd`, which is a directory of symlinks, one per open
file, that the kernel keeps for every process. `ls -l /proc/<pid>/fd` shows the same `(deleted)`
marker, and it is what you use on a machine where you cannot install `lsof`. On a box with nothing
but a shell it is the whole investigation.

Now fix it, and read this before you do. There are two answers that make `df` look better, and
only one of them is right.

**The trap.** You have free extents in the volume group, so `sudo lvextend --resizefs --size +...
llwlvg/alpha` will make alpha bigger and `df` will look healthy at once. That works, and it is
still wrong. Nothing has been fixed: the deleted log is still open and still growing, and the
extents you just spent are extents you no longer have for the next problem. The room in the group
is the thing you keep for when a volume genuinely needs more space. `check.sh` checks that the
free extents are still there for exactly this reason.

**The fix** is to make the collector let go of the deleted file. A process releases a descriptor
when it exits or closes it; the simplest way here is to restart the service, so it opens a fresh
log. And then the question that makes it a fix rather than a patch: **what stops the cleanup job
from doing this again tomorrow night?** `check.sh` does not ask you that one. Your notes should
answer it.

**Worth reading:** `man lsof` — read the `+L` option under OPTIONS, and the `NLINK` entry in the
output description. `man 5 proc` for `/proc/[pid]/fd`. `man unlink` (the system call), which says
precisely when the data goes away. `man lvextend` so that you know what you are choosing not to do.

**Verify:** `./check.sh 4`, and then `./check.sh` for all four.

## Deliverables

Once `./check.sh` is all green:

1. **`solutions/luke.sh`** — your fix as a script that can be re-run from scratch. Prove it:

   ```bash
   sudo ./teardown.sh && sudo ./setup.sh
   sudo ./solutions/luke.sh
   ./check.sh                   # all green, from nothing, in one shot
   ```

   Remember the `lvcreate` race: a script that fails the first time on a cold machine and passes
   the second is a script worth making retry.

2. **`../../notes/lab3-luke.md`** — in your own words:

   - What you found in tier 4, and how: what `df` said, what `du` said, and what `lsof` showed.
   - **Why growing the volume was the wrong answer**, even though it makes `df` look healthy.
   - What a volume group is, what a logical volume is, and which of the two is shared.
   - Why a mount unit's name is not a choice, and what the name would be for `/srv/llwl-storage/beta`.
   - Why a freshly made filesystem is `root`'s and what you had to do about it.
   - What stops the cleanup job from deleting a file somebody still holds open tomorrow night.
   - What you would type first if someone said "the disk is full but I can't find anything big."

3. Read `solutions/bennett.sh` afterwards and argue with it.

Then commit, push, and open the PR — see `../README.md` for the flow.

## What's next

Everything in this lab was storage that lives on the machine it is used from. The next question is
what happens when it does not: **storage that lives on another machine.** Lab 4 is NFS, a
filesystem that appears local and is not, and where "the disk is full" can mean the network is down.

## When you're finished

```bash
sudo ./teardown.sh
```

That removes the collector, the cleanup job, the service account, the lab directories, your
volume group and the loop device, and leaves the machine as it was. It will refuse to run while
`/etc/fstab` names this lab's storage, and it tells you which line.

Or leave the lab planted and break it on purpose — `sudo ./setup.sh` puts the defect back without
touching what you built.
