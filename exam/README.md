# The exam

A quiz you take on your own machine, to **find the gaps, not to get a grade**. A wrong answer is
the most useful thing it can give you: it shows us what to talk about next.

Three kinds of question: multiple choice, hands-on tasks (something on your machine is broken, you
fix it, a script checks it), and written questions (spoken aloud with me, `live` only).

## `taught` and `new`

Every question is labelled when you see it, like `[networking · mc · new]`. **`taught`**: the labs
covered it. **`new`**: they did not, yet, so it shows you where to grow next. The two are scored
**separately**, and `new` never lowers your `taught` score.

## Taking it

Run everything from the repo root. First run? Try `exam/exam.sh --scope taught`: most of the bank
is `new` on purpose, and the `taught` questions are the ones the labs prepared you for.

```bash
exam/exam.sh --mode open              # alone, notes allowed, feedback after every answer
exam/exam.sh --mode closed            # alone, no notes, feedback only at the end
exam/exam.sh --mode live              # with me on a call
exam/exam.sh -h                       # the flag list
exam/exam.sh --count 10 --topics networking,storage    # a short one; add --scope new, --seed 42, ...
exam/exam.sh --missed                                  # quiz yourself on what you got wrong before
exam/exam.sh review exam/results/2026-12-20-live-9.tsv # replay one run's misses (use your own file)
exam/exam.sh cleanup                                   # undo hands-on tasks an unfinished exam left set up
```

| Mode | Who | While you answer | At the end |
|---|---|---|---|
| `open` (the default) | you, notes allowed | right or wrong, why, the tempting mistake, links | score |
| `closed` | you, no notes | nothing | score, then every question reviewed |
| `live` | you and me | tasks show PASS or FAIL at once; multiple choice waits | score, then `exam.sh review` replays your misses |

Written questions only appear in `live`: you talk, I judge, and we type `p` (pass) or `d` (discuss).
Before each multiple choice answer you rate your **confidence, 1 to 3** (1 = guessing, 3 = sure).
Be honest: it feeds the calibration part of the report.

## The flags

| Flag | Meaning | Default | Example |
|---|---|---|---|
| `--mode open\|closed\|live` | how the exam runs (above) | `open` | `--mode closed` |
| `--count N` | how many questions | `open` 25, `closed` 20, `live` 15 | `--count 10` |
| `--topics a,b` | only these topics (list below) | all | `--topics networking,storage` |
| `--scope taught\|new` | only questions the labs taught, or only new ones | both | `--scope new` |
| `--difficulty 1\|2\|3` | only this difficulty | any | `--difficulty 3` |
| `--type mc,task,written` | only these kinds | all the mode allows | `--type mc,task` |
| `--seed N` | repeat an earlier draw | random | `--seed 42` |
| `--missed` | draw from questions you got wrong in `exam/results/` | off | `--missed --count 5` |

Each mode also caps hands-on tasks: `open` at most 4, `closed` at most 3, `live` at most 2, whatever
`--count` says. If fewer questions match than you asked for you get the ones that exist (`drew N of M
requested`); if none match it stops with a message. `live` uses questions you have not answered yet
(nothing in `exam/results/`) first. The start banner shows the seed and a time estimate.

Ctrl-C or closing the input saves what you have done. Multiple-choice questions you had not reached
count as `unanswered` (a miss), tasks you had not reached are skipped, and written questions are
`asked-discuss`. A bad answer at a prompt (blank, or a letter not on offer) gets three tries, then
counts as `unanswered`.

## Topics

- `auth-identity`: sudo, PAM, SSH, and how LDAP, SSSD and Kerberos fit together
- `containers`: images versus containers, Dockerfiles, container networks
- `core-linux`: permissions, users and groups, processes, the shell
- `hardware`: GPUs, BMCs and IPMI (questions only)
- `hpc-slurm`: Slurm ideas (questions only)
- `monitoring-backups`: journald and logs, rsync, backups
- `networking`: addresses, subnets, DNS, ports, routing, firewalls, NFS exports
- `rhel-concepts`: SELinux, dnf and rpm, firewalld (questions only)
- `storage`: filesystems, LVM, mounts and fstab, `df` versus `du`, ZFS and Lustre ideas
- `systemd-boot-kernel`: units, the boot process, sysctl, kernel messages

## Reading the report

At the end you get a report (also saved, see below). From the top:
- **score by scope**: `taught` and `new` as two separate scores (the `new` line is marked "here is
  where to grow next"), plus a `written` line (asked, passed, to discuss; written questions are
  never scored).
- **by topic** and **by difficulty**: right out of total, so the weak spots show up.
- **calibration**: how well your confidence matched reality. First a table: for each confidence
  (1, 2, 3), how many answers were right and how many wrong. Then three counts pulled out of it:
  - `confidently wrong`: you said 3 and were wrong. **The one to talk about**: a belief that needs
    replacing, and the review shows what makes each wrong answer tempting.
  - `lucky guesses`: you said 1 and were right. Right, but not yet yours.
  - `solid`: you said 3 and were right.

  A confidence of 2 shows up in the table only. Only multiple-choice questions you answered count
  toward calibration. Skipped tasks (see below) are left out of every total.

## Where results go

Every run writes two files in `exam/results/`, named `<date>-<mode>-<seed>.tsv` and `.md` (for
example `2026-12-20-open-42.tsv`). The `.tsv` is the raw record. The `.md` is the report, the questions
you missed, and a "To discuss" list (written questions marked `d`), ready to paste into `notes/`.
Commit them and open a PR, the same way as a lab (see `exercises/README.md`):

```bash
git switch -c exam-luke
git add exam/results/
git commit -m "exam: open run, <one line on what surprised you>"
git push -u origin exam-luke
gh pr create --fill        # or open it in the browser
```

## Hands-on tasks

Tested on Ubuntu 24.04. Anywhere else the exam warns before the first task: the tasks may behave
differently (newer Ubuntu releases ship `sudo-rs` in place of `sudo`, for example).

A task plants something broken, tells you what is wrong, and waits. Open a second terminal to do the
work; the exam waits in the first. When you press Enter it runs **one** check, which tests that the
thing **works**, so there is no number to edit your way past it. What it touches:

- **Take a Timeshift snapshot first, or use a VM.** Tasks change real system files on purpose, and a
  snapshot means a mistake costs you a reboot instead of an evening.
- Almost everything a task creates is named `llwl-exam-...` (accounts, groups, systemd units, files in
  `/etc` and `/srv`, Docker containers and networks) or lives in `/var/lib/llwl-exam/`. The one
  exception is `sto-t02`'s throwaway volume group `llwlexamvg`, which sits on a loop device backed by
  a file in that directory. All of it is written down in a manifest, and teardown removes only what
  the manifest lists.
- Some tasks go near things that are not just new files. Teardown puts each back:
  - `sto-t01` adds two lines to `/etc/fstab`. Teardown takes out those lines (and your fixed version
    of the entry) and leaves the rest of the file alone.
  - `sys-t02` changes the running `vm.swappiness`. Teardown sets the old value back.
  - `sto-t02` makes a loop device and the volume group `llwlexamvg` (volume `data`), mounted at
    `/mnt/llwl-exam-data`. Teardown unmounts and removes all of it.
  - `auth-t01` plants a deliberately broken rule in `/etc/sudoers.d/llwl-exam-ops`. Until you fix it,
    every `sudo` prints a complaint. Setup checks that `sudo` still works, and removes the rule if not.
  - `net-t02` adds a file in `/etc/exports.d/` and an entry in the kernel's NFS export table, and starts
    the NFS server if it was stopped. Teardown removes both and stops only the NFS units it started.
  - The Docker tasks label what they create (`llwl.exam=<id>`) and remove only that. An image you
    build in `con-t01` is **kept**: teardown prints the `sudo docker rmi` command, yours to run.
- If something with the same name is already there, the task says so and is skipped; it never adopts it.
  If an earlier exam did not finish, the message points you at `exam/exam.sh cleanup` (below).
  Each task is torn down as soon as it has its verdict (in `live`, after you have talked it through),
  so nothing it planted stays for the rest of the exam. If that teardown fails, or the exam stops
  first (you finish, hit an error or press Ctrl-C), it runs again when the exam ends.
- Setup and teardown use `sudo`, so the first task asks for your password. Most checks need `sudo` too
  (to look at other accounts, units or Docker) and ask again if your ticket has expired. The checks
  still run as you. The runner **refuses to run as root**: never use `sudo exam/exam.sh`.

If the machine died mid-exam (a crash, power lost, `kill -9`, or the terminal closed while teardown
waited for your password), the next exam cleans up when it reaches its first hands-on task: it says
`An exam that did not finish (session N) left <tasks> set up; cleaning that up first.` and tears
those tasks down. To do just that step, run:

```bash
exam/exam.sh cleanup        # as your normal user, like the exam
```

If it cannot finish, it says which manifest it kept, and why. Then run each task's teardown against
that manifest by hand (or ask me):

```bash
sudo cat /var/lib/llwl-exam/session-<number>.manifest   # the first word of each line is a task id
sudo env EXAM_STATE_DIR=/var/lib/llwl-exam EXAM_MANIFEST=/var/lib/llwl-exam/session-<number>.manifest \
  EXAM_TASK_ID=<id> bash exam/bank/<topic>/<id>.d/teardown.sh
```

If the machine stops in **emergency mode** at boot after an exam (an `/etc/fstab` line from
`sto-t01` was left behind, for a disk that does not exist). **This recovery has not been tested.**
At the GRUB menu, press `e` on the Ubuntu entry, add `fstab=no rw` to the end of the line that starts
with `linux`, and press Ctrl-X to boot once without `/etc/fstab`. Log in, run `exam/exam.sh cleanup`
from the repo, then reboot.

### What a task needs

The runner never installs or downloads anything, and tasks need Linux. A task is **skipped** if its
packages are missing (`skipped (needs docker.io): con-t01`) or if setup finds the machine is not
suitable. The exam carries on without it.

| Task | What it is | Needs |
|---|---|---|
| `con-t01`, `con-t02` | Dockerfile, container networks | `docker.io`, docker running, and the image pulled: `sudo docker pull alpine:3` |
| `net-t01` | a service that cannot get its port | `python3`, `curl` |
| `net-t02` | a wrong NFS export | `nfs-kernel-server` |
| `sto-t02` | a full logical volume | `lvm2` |
| `auth-t01`, `core-t01`, `core-t02`, `mon-t01`, `sto-t01`, `sys-t01`, `sys-t02` | sudo, permissions, deleted files, journals, fstab, systemd, sysctl | nothing beyond stock Ubuntu |

Without the image, `con-t01` and `con-t02` say `sudo docker pull alpine:3` and are skipped. To get
everything (this leaves Docker and an NFS server running on your machine):

```bash
sudo apt install docker.io lvm2 nfs-kernel-server python3 curl
sudo systemctl enable --now docker && sudo docker pull alpine:3
```

## Adding a question

A question is two files in `exam/bank/<topic>/`, `<id>.q` and `<id>.key`:

```
id: net-015
topic: networking
type: mc
scope: taught
difficulty: 2
modes: open,closed,live
links: man ss(8) | https://example.org/page
---
The question text.
a) ...
b) ...
c) ...
d) ...
```

`id` is the file name, `topic` is the directory, `type` is `mc`, `task` or `written`, `scope` is
`taught` or `new`, `difficulty` is 1-3, and written questions use `modes: live` only. The `.key` is
`answer: b`, `why: ...`, and a `miss-a: ...` line per wrong choice (what someone would have to believe
to pick it). Copy a pair, change it, then check your work (hands-on tasks are more work: see
"Adding a lab" in `exercises/README.md`):

```bash
tools/lint-bank.sh               # structure check; ends with "no problems" when clean
tools/lint-bank.sh --check-links # also fetches every https link (needs the network)
```

The answer key sits in the repo in plain text, so you could read it. That is fine: this is a tool for
finding out where you are, not a test you can fail and not a hiring gate. It only helps if you answer
for yourself.
