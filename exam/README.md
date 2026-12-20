# The exam

A quiz you take on your own machine, to **find the gaps, not to get a grade**. A wrong answer is
the most useful thing it can give you: it shows us what to talk about next.

Questions come in three kinds: multiple choice, hands-on tasks (something on your machine is
broken, you fix it, a script checks it), and written questions (spoken aloud with me, `live` only).

## `taught` and `new`

Every question is labelled when you see it, like `[networking · mc · new]`.

- **`taught`**: the labs covered it.
- **`new`**: they did not, yet. It is here to show you where to grow next.

The two are scored **separately**. `new` never lowers your `taught` score. Getting `new` wrong
just means you have not met it yet.

## Taking it

Run everything from the repo root.

```bash
exam/exam.sh --mode open              # alone, notes allowed, feedback after every answer
exam/exam.sh --mode closed            # alone, no notes, feedback only at the end
exam/exam.sh --mode live              # with me on a call
exam/exam.sh -h                       # the flag list
```

| Mode | Who | While you answer | At the end |
|---|---|---|---|
| `open` (the default) | you, notes allowed | right or wrong, why, the tempting mistake, links | score |
| `closed` | you, no notes | nothing | score, then every question reviewed |
| `live` | you and me | tasks show PASS or FAIL at once; multiple choice waits | score, then `exam.sh review` replays your misses |

Written questions only appear in `live`. You talk, I judge, and we type `p` (pass) or `d` (discuss).

Before each multiple choice answer you rate your **confidence, 1 to 3** (1 = guessing, 3 = sure).
Be honest: it feeds the calibration part of the report.

More to try:

```bash
exam/exam.sh --mode open --count 10                    # a short one
exam/exam.sh --topics networking,storage               # only these topics
exam/exam.sh --scope new                               # only what is new to you
exam/exam.sh --type task                               # only hands-on tasks (Linux only)
exam/exam.sh --seed 42                                 # the same draw again (the seed is printed at the start)
exam/exam.sh --missed                                  # quiz yourself on what you got wrong before
exam/exam.sh review exam/results/2026-12-20-live-9.tsv # replay the misses of one run (use one of your files)
```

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
| `-h`, `--help` | print the flag list | | |

Each mode also caps hands-on tasks: `open` at most 4, `closed` at most 3, `live` at most 2.
`--count` changes the count only, not that cap. If fewer questions match than you asked for, you
get the ones that exist and it says `drew N of M requested`. If none match, it stops with a message.

`live` uses questions you have not answered yet (nothing in `exam/results/`) first, and repeats only
when it runs out. The start banner shows the seed and an estimate of the time.

Hit Ctrl-C, or close the input, and what you have done is saved; the questions you had not reached
count as `unanswered`, which is a miss. A bad answer at a prompt (blank, or a letter that is not on
offer) gets three tries in all, then it is recorded as `unanswered`.

## Topics

| Topic | What is in it |
|---|---|
| `auth-identity` | sudo, PAM, SSH, and how LDAP, SSSD and Kerberos fit together |
| `containers` | images versus containers, Dockerfiles, container networks |
| `core-linux` | permissions, users and groups, processes, the shell |
| `hardware` | GPUs, BMCs and IPMI (questions only) |
| `hpc-slurm` | Slurm ideas (questions only) |
| `monitoring-backups` | journald and logs, rsync, backups |
| `networking` | addresses, subnets, DNS, ports, routing, firewalls, NFS exports |
| `rhel-concepts` | SELinux, dnf and rpm, firewalld (questions only) |
| `storage` | filesystems, LVM, mounts and fstab, `df` versus `du`, ZFS and Lustre ideas |
| `systemd-boot-kernel` | units, the boot process, sysctl, kernel messages |

## Reading the report

At the end you get a report (also saved, see below). From the top:

- **score by scope**: `taught` and `new` as two separate scores, plus a `written` line (how many
  were asked, passed, to discuss; written questions are never scored).
- **by topic** and **by difficulty**: right out of total. The weak spots show up here.
- **calibration**: how well your confidence matched reality, as three counts.
  - `confidently wrong`: you said 3 and were wrong. **This is the one to talk about**: it is a
    belief that needs replacing, and the review shows the mistake that makes each wrong answer tempting.
  - `lucky guesses`: you said 1 and were right. Right, but not yet yours.
  - `solid`: you said 3 and were right.

Skipped tasks (see below) are left out of every total.

## Where results go

Every run writes two files in `exam/results/`, named `<date>-<mode>-<seed>.tsv` and `.md`
(for example `2026-12-20-open-42.tsv`). The `.tsv` is the raw record (one row per question) and
the `.md` is the report plus the list of questions you missed, ready to read or paste into `notes/`.
Two runs on the same day with the same seed do not overwrite each other.

Commit them and open a PR, the same way as a lab (see `exercises/README.md`):

```bash
git switch -c exam-luke
git add exam/results/
git commit -m "exam: open run, <one line on what surprised you>"
git push -u origin exam-luke
gh pr create --fill        # or open it in the browser
```

## Hands-on tasks

A task plants something broken on your machine, tells you what is wrong in a few sentences, waits
while you work, and then checks the result when you press Enter. The check tests that the thing
**works**, so there is no number to edit your way past it.

Be clear on what it will touch:

- Everything a task creates is named `llwl-exam-...` or lives in `/var/lib/llwl-exam/`.
  It is written down in a manifest in that directory, and teardown removes only what the manifest lists.
- It never touches anything of yours. A few tasks go near shared things, and each puts them back:
  `sto-t01` adds two lines to `/etc/fstab` and takes out exactly those lines; `sys-t02` changes the
  running `vm.swappiness` and sets the old value back; `net-t02` starts the NFS server if it was
  stopped and stops it again afterwards; the Docker tasks label their containers and networks
  and remove only those. An image you build in `con-t01` is **kept**: teardown names it and prints
  the command to remove it, which is yours to run.
- If something with the same name is already there, the task says so and is skipped. It never adopts it.
- Teardown runs on **every** way out: finishing, an error, Ctrl-C.
- Setup and teardown use `sudo`, so it asks for your password the first time a task comes up. A few
  checks (`auth-t01`, the Docker ones) may ask once more. The checks themselves run as you.
- The runner **refuses to run as root**: start it as yourself, never with `sudo exam/exam.sh`.

### What a task needs

The runner never installs or downloads anything. A task whose packages are missing is **skipped**:
you see `skipped (needs docker.io): con-t01` and the exam carries on without it.

| Task | What it is | Needs |
|---|---|---|
| `con-t01`, `con-t02` | Dockerfile, container networks | `docker.io`, docker running, and the image pulled: `sudo docker pull alpine:3` |
| `net-t01` | a service that cannot get its port | `python3`, `curl` |
| `net-t02` | a wrong NFS export | `nfs-kernel-server` |
| `sto-t02` | a full logical volume | `lvm2` |
| `auth-t01`, `core-t01`, `core-t02`, `mon-t01`, `sto-t01`, `sys-t01`, `sys-t02` | sudo, permissions, deleted files, journals, fstab, systemd, sysctl | nothing beyond stock Ubuntu |

Without the image, `con-t01` and `con-t02` say `sudo docker pull alpine:3` and are skipped.
To get everything:

```bash
sudo apt install docker.io lvm2 nfs-kernel-server python3 curl
sudo systemctl enable --now docker
sudo docker pull alpine:3
```

Tasks need Linux; anywhere else the runner drops them and says so.

## Adding a question

A question is two files in `exam/bank/<topic>/`: `<id>.q` and `<id>.key`.

```
id: net-015                 # the same as the file name
topic: networking           # the same as the directory
type: mc                    # mc | task | written
scope: taught               # taught | new
difficulty: 2               # 1-3
modes: open,closed,live     # written questions list only: live
links: man ss(8) | https://example.org/page
---
The question text, then exactly four choices:
a) ...
```

The `.key` holds `answer: b`, `why: ...`, and a `miss-a: ...` line for every wrong choice saying
what someone would have to believe to pick it. Copy any existing pair and change it. Then check your work:

```bash
tools/lint-bank.sh               # structure check; ends with "no problems" when clean
tools/lint-bank.sh --check-links # also fetches every https link (needs the network)
```

Hands-on tasks are more work: see "Adding a lab" in `exercises/README.md`.

## One honest note

The answer key sits in the repo, in plain text. You could read it. That is fine: this is a tool
for finding out where you are, not a test you can fail, and not a hiring gate. It only helps if you
answer for yourself.
