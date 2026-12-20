# Exercises

Each lab is a directory (`lab1`, `lab2`, …). A lab breaks something real on your own Ubuntu machine
and you fix it. You always get a way to check yourself and a way to undo everything.

## The lab contract

Every lab ships the same four scripts, so you only have to learn the workflow once:

| Script | Run as | What it does |
|---|---|---|
| `setup.sh` | `sudo` | Plants the lab. Only ever **creates** new paths — never touches a file that was already on your system. Records everything in `/var/lib/llwl-labs/<lab>.manifest`. Re-run it any time to reset the lab. |
| `check.sh` | **you**, not root | Tells you what is still wrong, in symptoms rather than fixes. `./check.sh` runs everything, `./check.sh 2` runs one tier. Exit code 0 means solved. From lab 2 onward it will ask for `sudo` once, because checking what *other* people's accounts can do requires root — it still never runs as root itself. |
| `teardown.sh` | `sudo` | Removes everything from the manifest and leaves the machine as it was. |
| `solutions/bennett.sh` | `sudo` | My answer. Read it *after* you're green, then argue with it. |

Ground rules that hold for every lab:

- **Every lab is self-contained.** A lab may not assume that anything from a previous lab survives:
  not its accounts, its groups, its files or its services. A learner is allowed to run
  `teardown.sh` on lab 2 before starting lab 3, and the later lab has to work either way. If two
  labs share something, each one creates it only if it is absent and claims it in its own
  manifest only if it made it.
- Take a **Timeshift snapshot** before your first `setup.sh`. These labs use real system paths and
  real `sudo` on purpose — that's the whole point — and a snapshot means a mistake costs you a
  reboot instead of an evening.
- Work as yourself; `sudo` the one command that needs it rather than living in a root shell.
- Never `chmod -R` or `chown -R` a path you haven't looked at first.
- Reading `check.sh` is fine. It's bash, reading bash is a skill, and it never tells you the fix.
- Stuck for more than 30 minutes with nothing new learned? Ask me. Stuck for 30 minutes and still
  finding things out? Keep going — that part is the lab working correctly.

## The workflow

```bash
git switch -c lab1-luke

sudo ./exercises/lab1/setup.sh
cd exercises/lab1
./check.sh 1                  # ... solve ... repeat until green
./check.sh

# write up your answer as a re-runnable script, and prove it works from scratch
sudo ./teardown.sh && sudo ./setup.sh
sudo ./solutions/luke.sh && ./check.sh

git add exercises/lab1/solutions/luke.sh notes/lab1-luke.md
git commit -m "lab1: <one line on what you learned>"
git push -u origin lab1-luke
gh pr create --fill        # or open it in the browser
```

Then I review the PR. That's the point of doing it this way: you get feedback with the actual
commands in front of both of us, on your schedule rather than only when we're both free, and you
learn git as a side effect of learning Linux. Every real infrastructure job is a git workflow
wearing a trench coat.

Two things go in every PR:

1. **`solutions/luke.sh`** — the fix as a script, not a description of a fix. It must take a
   freshly-planted lab to all-green in one run.
2. **`../notes/lab1-luke.md`** — what each command did, in your own words, plus whatever
   surprised you. Write it for yourself in a year, when you've forgotten all of this and need it at
   2am.

## Adding a lab

Copy the shape of `lab1`. Conventions:

- Directory `lab<n>`, no zero padding — matching the `hole1` naming in `vimgolf/`.
- Scripts are `#!/usr/bin/env bash` with `set -euo pipefail`, and they `source ../lib/common.sh` for
  output helpers (`pass`, `fail`, `section`, `note`, `finish`) and permission helpers (`mode_of`,
  `has_bits`, `session_has_group`, …). Don't re-roll those.
- These scripts are teaching material as much as tooling — the learner will read them. Comment the
  *why*, use long flags (`--gid`, not `-g`), and keep them boring.
- `setup.sh` must be idempotent, must only create new paths, and must write a manifest. It must
  only remove what it created, and the manifest is the record of that: if a lab shares something
  with another lab (lab 2 shares the `llwlops` group with lab 1), it writes a manifest line for it
  only when it actually created it, and `teardown.sh` leaves alone anything another lab's manifest
  also claims. Otherwise tearing down one lab breaks the other, and a learner is allowed to leave
  a lab planted.
- Manifest kinds are `path`, `unit`, `user`, `group`, `home` and `note`. `home` is a home
  directory; `teardown.sh` only removes one when the account's name **and** its home location
  *both* look like a lab's. `note` is free-form state the lab needs to remember between `setup.sh`
  and `solutions/`, like the generated uid lab 2 keeps.
- `teardown.sh` must check every manifest entry against an allow-list before acting on it —
  paths before `rm -rf`, but also units, users and groups — because it runs as root and a manifest
  is only a file on disk. A hand-edited or corrupted one that says `user root` or
  `unit ssh.service` must be refused, not obeyed. See `lab2/teardown.sh` for the pattern.
- `check.sh` reports symptoms, never fixes, and at least one check per lab should be **behavioural**
  — actually exercise the thing rather than compare a number, so it can't be gamed.
- On a planted lab, `check.sh` must exit exactly 1 and print at least one `FAIL` line. The test
  harness below matches that literal string, and `fail()` in `common.sh` is what prints it — so a
  lab that uses the output helpers gets this for free, and one that hand-rolls its own output
  breaks it without any error to tell you why.
- A lab that needs packages beyond the stock Ubuntu image lists them in `requires.txt` next to
  its scripts, one apt package per line (the harness installs them before the baseline snapshot), `#` comments allowed. The harness installs them before
  taking its baseline, so a package's own users and files are never mistaken for the lab's. Put
  the same list in the lab README as something the learner installs by hand — `setup.sh` must not
  install packages itself, because the learner's machine is not disposable and a lab does not get
  to change what is on it.
- Labs that use Docker (from lab 4) follow four more rules, for the same reason as every allow-list
  here: `teardown.sh` runs as root and must only take apart what the lab made.
  - Containers and networks are identified by **`label=llwl.lab=<n>` first** and by exact name
    second, for objects that predate the label. **Never by prefix** in a lab's `teardown.sh`: `llwl-*` would match somebody
    else's `llwl-prod`.
  - **There is no `image` manifest kind, ever.** `docker rmi ubuntu:24.04` would be the most
    destructive line in the repository. Images a lab builds carry the label and are *reported* by
    teardown, never removed; removing them is the learner's job.
  - **No `docker ... prune`, in any form, with or without filters.** Prune deletes whatever has no
    reason to be kept, which is the opposite of an allow-list.
  - **`sudo docker`, always.** The learner is never added to the `docker` group: membership is
    passwordless root (`docker run -v /:/host`), and labs do not teach privilege-escalation
    shortcuts.
- Labs are verified with `tools/vmtest.sh <lab>`, which runs the whole lifecycle in a disposable
  Ubuntu machine and asserts, in order: plant, then `check.sh` must fail; the reference solution
  makes it pass; re-planting the solved lab breaks it again; `teardown.sh` leaves behind nothing
  the harness knows how to look for; and the learner's `sudo` still works. Run it before opening
  a PR. The leftover check covers a fixed list of sources, which each run prints up front
  together with what it cannot see — so if your lab creates a kind of state that list does not
  cover, a `PASS` is not evidence your teardown is complete, and the list needs to grow.

Exam tasks (`exam/bank/<topic>/<id>.d/`) are small labs with the same scripts (`solve.sh` stands in for
`solutions/`), except that a whole exam run shares one session manifest. A task's `setup.sh` and
`teardown.sh` source `exam/lib/task-common.sh`, which holds the manifest helpers and the allow-list
(only `llwl-exam-*` names, or paths under `/var/lib/llwl-exam/`). Verify one with
`tools/vmtest.sh exam:exam/bank/<topic>/<id>`, with no `.q` or `.d` on the end.
