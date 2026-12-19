# Exam module — a question bank and a quiz runner for Learning Linux With Luke

## Context

Bennett wants a test for Luke, pitched at a **Linux/HPC SysAdmin 2** (2–3 years' experience). It has two
parts:

- **Open-book, solo.** Luke takes it alone, with notes and links. Nobody is there, so every answer must be
  **graded automatically**, including the hands-on tasks.
- **Closed-book, live.** Over a phone/screen share with Bennett, who walks him through misses or watches
  him get it right. Luke also gets a **closed-note, no-review** mode he can take alone as a self-check.
  `open` and `closed` are therefore fully auto-graded: written questions appear only in `live`.

Most of it covers what Luke already knows (Labs 1–4); some of it deliberately does not (`new`).
Questions are multiple choice, **hands-on tasks graded by a script**, and short written answers (live only). They
are drawn at random from a tagged bank, with a chosen count and chosen subjects, and each question carries
learning links. Luke learns best through **discussion and doing projects**, not reading, so the design
favours scenarios, hands-on tasks and material for conversation.

Fits the repo as it is (`/Users/bennetthunter/gitrepos/LLWL`): bash-only, shellcheck-clean, helpers in
`exercises/lib/common.sh`, the lab contract (`setup.sh` / `check.sh` / `teardown.sh` / solution), manifest and
allow-list teardown rules, and the `tools/vmtest.sh` verification harness. Git: local `main` == `origin/main`
at `27a2925` (checked read-only); re-verify with `git pull --ff-only` before the first edit.

**Assumption to confirm:** this is a readiness and teaching tool, not a pass/fail hiring gate. That is why
the answer key is honour-system rather than tamper-proof.

## Goals / non-goals / anti-goals

**Goals**
- One bash runner, `exam/exam.sh`, with `--mode open|closed|live`, `--count N`, `--topics a,b`,
  `--scope taught|new`, `--difficulty 1-3`, `--type mc,task,written`, `--seed N`, `--missed`.
- Sensible defaults for length: `open` 25 questions with at most 4 tasks; `closed` 20 with at most 3 tasks;
  `live` 15 with at most 2 tasks (~45 minutes). Each task carries `minutes:` so the draw respects the cap.
- A plain-text bank of ~100 questions that Luke can read, and later write himself.
- A per-question **links** field shown after answering (`open`) or at the end (`closed`).
- Hands-on questions graded **behaviourally** by scripts, each verified by a reference solution.
- Results saved as a plain file Luke commits and PRs, matching the course's PR-review flow.

**Non-goals (v1)**
- No tamper-proof answer key or proctoring, and no separate private live bank (Bennett chose "prefer unseen
  questions" instead). No web UI, TUI menus, Python or YAML.
- No AI grading and no network calls from the runner: written questions are live-only and Bennett judges them.
- No hands-on SLURM (waits for Lab 5), no hands-on RHEL (SELinux, dnf, firewalld) and no hands-on Lustre or
  ZFS. These are concept questions only.
- No facilitator card for live mode (Bennett declined it for now). The `.key` `why:` text is enough to
  lead a debrief.
- No Puppet (dropped from the course), no privilege-escalation exercises (course rule).

**Anti-goals** (failure even if it technically runs)
- A test that makes a beginner feel punished for not knowing something the course never taught. `new`
  questions must be labelled and scored separately from `taught` ones.
- A hands-on question that can be passed by editing a number instead of making the thing work.
- A task that touches anything of Luke's outside its own allow-listed paths.

## Approach

Three approaches were considered.

- **A. Flat-file bank + one bash runner — chosen.** Matches the repo, has no dependencies, and is readable by
  Luke. The cost is fiddly bash parsing, covered by `tools/lint-bank.sh`.
- **B. YAML bank + Python runner.** Easier validation, but adds a language and a parser the repo doesn't use,
  and goes against "a simple bash script".
- **C. fzf/gum menus.** Prettier, but needs extra installs and may render badly over a phone share. It could
  be a later layer on top of A.

## Design

### Layout

```
exam/
  exam.sh                 runner Luke executes (never as root; asks sudo only for task setup/teardown)
  README.md               how to take it: modes, flags, what "taught" and "new" mean, how to read results
  lib/exam-common.sh      parse, filter, draw, render, grade, report; sources exercises/lib/common.sh
  bank/<topic>/<id>.q     metadata + prompt + choices          (what Luke reads)
  bank/<topic>/<id>.key   answer + explanation + misconceptions (what Luke only sees after answering)
  bank/<topic>/<id>.d/    hands-on only: setup.sh check.sh solve.sh teardown.sh [requires.txt]
  results/                one TSV per attempt (committed by Luke on his branch)
tools/lint-bank.sh        structural validation, plus --check-links
tools/test-exam.sh        unit tests for selection, grading and --missed, using a small fixture bank
```

### Question file (`.q`)

```
id: net-007
topic: networking
type: mc                 # mc | task | written
scope: taught            # taught | new   (taught = Labs 1-4 covered it; new = not taught yet; scored separately)
difficulty: 2            # 1-3, SysAdmin 2 depth, independent of scope
minutes: 3               # tasks only: estimated time, used to respect the per-mode time caps
modes: open,closed,live  # written questions may only list live
links: man exports(5) | https://... | https://...
---
From a build node `ping 10.20.0.5` works but `mount 10.20.0.5:/srv/share`
says "access denied by server". Most likely cause?
a) the route between the machines
b) the export's allowed-client list
c) no NFS client installed on the node
d) the server's disk is full
```

`.key` for MC holds `answer: b`, `why: ...`, and one `miss-a: <the mistaken belief this choice reveals>` line
per wrong choice. `.key` for written holds a `model:` answer and a `follow-up:` list of questions Bennett can ask aloud. A task
has no `.key` answer. Its `check.sh` is the answer, and the `.key` holds only `why:`.

### Modes

| | `open` | `closed` | `live` |
|---|---|---|---|
| Who | Luke alone, notes allowed | Luke alone, no notes (honour system) | Luke + Bennett on a call |
| Feedback during | instant: ✔/✘, why, misconception, links | none | hands-on: green/red shown at once; MC: none until the end |
| At the end | score + review | score + full review with `why` and links | score, then `exam.sh review <results>` replays each miss for the debrief |
| Written questions | not asked | not asked | spoken aloud; Bennett judges, so they need no rubric |

`closed` is my reading of "closed note, no review": no notes, no hints, no links until the end, and nobody
reviews it. Luke sees explanations only after he finishes.

### Selection

Filters (topic, scope, difficulty, type, mode) are applied first, then a random draw capped by the per-mode
count and task limits. A seed makes a draw reproducible. In `live` mode the draw takes **unseen questions
first**: anything Luke has already answered in his `results/` history is used only when the unseen pool for
the requested filters runs out. The honour system covers the rest. `--missed` builds a quiz from questions Luke has missed in `results/`, weighted toward the
most-missed. Tasks whose required tools (docker, lvm2, nfs-kernel-server) are not installed are left out
of the draw and reported as skipped. The runner never installs packages.

### Learning aids (chosen by Bennett)

- **Confidence rating** (1–3) before each MC answer. The report splits confidently wrong, lucky guesses and
  solid, and that split is the discussion material.
- **Misconception-tagged distractors.** The review says *why someone would believe* the wrong choice, not just
  "wrong".
- **`--missed` retry quizzes.**
- My defaults: scenario framing ("a node is drained, what do you check first?") over trivia, and an
  explain-it-back prompt after each hands-on task in `live` mode.

### Scoring and results

`taught` and `new` are reported as two separate scores. `new` never lowers the `taught` score and is described
as "here is where to grow next". A topic breakdown, a difficulty breakdown and the calibration table
(confidence × correctness) round it out. Each attempt writes `results/<date>-<mode>-<seed>.tsv` with columns
`qid, type, scope, result, confidence, timestamp`, plus a short `.md` summary Luke can drop into `notes/`.
Written questions, which only run live, are recorded as `asked` with Bennett's pass/discuss verdict typed at
the prompt.

### Hands-on tasks

A task is a mini-lab with the same contract as `exercises/`, scoped to one question and shorter:

- `setup.sh` creates only new paths under `/var/lib/llwl-exam/` or `llwl-exam-` prefixed names, and records
  them in **one session manifest** that `exam.sh` creates for the whole run.
- `check.sh` is **behavioural**. It exercises the thing (mounts it, reads as another user, fetches, connects)
  and does not compare a number. It reports symptoms and never the fix.
- `solve.sh` is the reference solution. `teardown.sh` removes only what the manifest allows. Docker rules from
  `exercises/README.md` apply: labels first, no prune, no image removal, `sudo docker`.
- The runner calls `teardown.sh` on every exit path (trap), including Ctrl-C.

Planned v1 tasks (~12), all things Luke can do on stock Ubuntu: a setgid shared directory, a sudoers drop-in,
an fstab entry with `nofail`, finding the process holding a deleted file, extending an LV, a unit that
restarts on failure, a service failing for a reason in `journalctl`, a Dockerfile fix, a container's
address, a wrong NFS export, a process holding a port (`ss`), and a persistent `sysctl`.

### Content scope (v1 target ≈ 100 questions)

Each question carries two independent tags. `scope` says whether Labs 1–4 taught it (`taught`) or not (`new`);
`difficulty` says how deep a SysAdmin 2 is expected to go. A `new` question can be easy, and a `taught` one can
be hard. The Notes column is a guide to the scope tag, not a rule.

| Topic | MC | Task | Written | Notes |
|---|---|---|---|---|
| core-linux (perms, users, processes, shell) | 12 | 2 | 2 | mostly taught |
| systemd-boot-kernel (units, targets, sysctl, cgroups, dmesg) | 10 | 2 | 2 | |
| storage (fs, LVM, mounts, df/du, **ZFS/Lustre concepts**) | 12 | 2 | 2 | fs/LVM taught; ZFS/Lustre new |
| networking (IP/subnet/DNS/ports/ss, routing, firewall) | 12 | 2 | 2 | |
| containers (images vs containers, Dockerfile, NFS in containers) | 8 | 2 | 1 | |
| auth-identity (PAM, SSH, LDAP/SSSD/Kerberos concepts) | 8 | 1 | 2 | |
| monitoring-backups (journald, logs, rsync, snapshots, alerting) | 8 | 1 | 1 | |
| hpc-slurm (concepts only) | 10 | – | 2 | new |
| rhel-concepts (SELinux, dnf/rpm, firewalld) | 6 | – | 1 | new |
| hardware (NVIDIA softball, IPMI/BMC) | 6 | – | 1 | new |

Written questions only run live, so that column is the live bank. By my estimate about half the bank is `taught`
and half `new`, since Labs 1–4 don't touch auth, monitoring, kernel tuning, SLURM or HPC storage. That is a
target, and the report shows the real split. Sources for the style and depth are the RHCSA and LFCS objective lists. Every
fact is checked against official docs, and each `links:` field points to a man page or a primary doc. Bennett
reviews the SLURM, Lustre, ZFS and hardware items, since he is the expert there.

## Critical files

- **Reuse:** `exercises/lib/common.sh` (`pass`/`fail`/`section`/`note`/`finish`, `need_cmd`, `refuse_root`,
  `as_user`, `can_user_*`, `mode_of`, `vg_exists`, `is_mountpoint`, `deleted_files_held_open`, `sudo_permits`, ...)
  and the manifest/teardown allow-list pattern in `exercises/lab2/teardown.sh`.
- **Create:** everything under `exam/`, plus `tools/lint-bank.sh` and `tools/test-exam.sh`.
- **Edit:** `README.md` (add the exam to "What's here"; **also fix the stale ladder** — Lab 5 is now SLURM and
  Ansible, and the Lab 4 spec already says so) and `exercises/README.md` (a pointer for the exam task contract).
- **Extend:** `tools/vmtest.sh` so it can run a task directory (plant → check must fail → `solve.sh` →
  check must pass → teardown leaves nothing), with a watched sabotage per the repo's "no assertion untested"
  rule. The builder should plan this as its own milestone.

## Milestones

1. **Engine and fixtures.** Parser, selection, the three modes, grading, results, `--missed`, `lint-bank.sh`,
   `test-exam.sh`. Proven on a fixture bank of ~10 questions.
2. **MC and written bank**, in batches by topic. Bennett reviews each batch before the next.
3. **Hands-on tasks**: harness extension first, then ~12 tasks, each with a watched failure.
4. **Docs and a full dry run** on a real Ubuntu VM (`tools/vmtest.sh`) in all three modes.

## Verification

- `shellcheck -x --source-path=SCRIPTDIR` clean over every new script (repo rule: no warnings disabled).
- `tools/lint-bank.sh --check-links`: every question has a key, the MC answer is among the choices, every
  wrong choice has a `miss-` line, every task has all four scripts, ids are unique, `modes`, `scope` and `difficulty` are valid, written questions list only `live`, tasks have `minutes`,
  and links resolve.
- `tools/test-exam.sh`: same seed gives same draw, filters behave, `--count` is honoured, `--missed` weights
  correctly, and an empty pool fails with a clear message rather than an empty quiz.
- `tools/vmtest.sh` on each task: fails when planted, passes with `solve.sh`, tears down clean, and a deliberate
  leak is caught.
- End-to-end: in the VM, run `open` with a scripted all-correct run and an all-wrong run and compare the
  reports, then interrupt a task mid-run and confirm teardown still runs.

## Calls I made (Bennett: correct any)

- The directory is top-level `exam/`, not under `exercises/`, because it is not a lab. The bank files are
  `.q`/`.key` so a glance tells prompt from answer.
- Per-mode lengths (25/20/15 questions, 4/3/2 tasks) are my defaults; the flags override them.
- Live-mode MC feedback is held until the end so you can discuss; hands-on results show immediately.
- The v1 bank size (~100) and the roughly 50/50 taught/new split are targets, not requirements.
- Work happens on a feature branch, not directly on `main`.

## Open questions

None blocking. The builder check is done. Its four questions were settled as follows:

- **Core vs new:** Bennett chose two separate tags, `scope` (`taught`/`new`) and `difficulty`.
- **Live freshness:** Bennett chose "prefer unseen questions", with no private bank.
- **Written grading:** Bennett chose live-only written questions, so `open` and `closed` are fully auto-graded.
- **Time budget:** my call, listed above.
