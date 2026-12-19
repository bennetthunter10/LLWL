# Exam module — question bank and quiz runner: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship `exam/`, a flat-file question bank and one bash runner that gives Luke open-book, closed-book and live quizzes drawn at random from ~100 SysAdmin 2 questions, with hands-on tasks graded by script.

**Architecture:** A pure-function library (`exam/lib/exam-common.sh`: parse, draw, record, report) that is unit-tested on the Mac, a thin interactive runner (`exam/exam.sh`) on top of it, and hands-on tasks that follow the lab contract and are verified by an extended `tools/vmtest.sh`. The bank is `.q`/`.key` text files, linted by `tools/lint-bank.sh`.

**Tech Stack:** bash, awk, sort, curl (lint only), systemd/Docker/LVM/NFS (tasks only), OrbStack for task verification.

**Spec:** `docs/superpowers/specs/2026-12-19-exam-module-design.md`

## Global Constraints

- Runner flags, exactly: `--mode open|closed|live`, `--count N`, `--topics a,b`, `--scope taught|new`, `--difficulty 1-3`, `--type mc,task,written`, `--seed N`, `--missed`. Subcommand: `exam.sh review <results.tsv>`.
- Default length: `open` 25 questions / at most 4 tasks; `closed` 20 / 3; `live` 15 / 2. Flags override.
- Question tags: `type` mc|task|written; `scope` taught|new; `difficulty` 1–3; `minutes` (tasks only); `modes` subset of open,closed,live. **Written questions list only `live`.**
- Results: `exam/results/<date>-<mode>-<seed>.tsv` with a matching `.md` summary beside it. Columns are the spec's six, `qid, type, scope, result, confidence, timestamp`, plus a seventh, `answer` (the letter picked, or `-`), which `review` needs. Written questions score nothing: result is `asked-pass` or `asked-discuss`.
- `taught` and `new` are two separate scores; `new` never lowers `taught`.
- Live draws take **unseen questions first** (not in any `results/*.tsv`), then seen ones.
- Task state lives only under `/var/lib/llwl-exam/` or names beginning `llwl-exam-`; one session manifest per run; teardown runs on every exit path; check scripts are behavioural; Docker rules from `exercises/README.md` apply (label `llwl.exam=<qid>`, `sudo docker`, no prune, no `image` manifest kind, images reported never removed).
- The runner makes **no network calls**, installs **no packages**, and refuses to run as root. Tasks whose packages are missing are skipped, not failed.
- Every script: `#!/usr/bin/env bash`, `set -euo pipefail`, tab-indented, `source` the shared helpers, shellcheck clean **with no disabled warnings**. Neutral pronouns.
- **Decisions made in this plan (not in the spec):** `exam/lib` and `tools/*.sh` are bash 3.2-compatible (no associative arrays, `mapfile`, `${v,,}`, `readlink -f`, `stat -c`, `date -d`, `shuf`) so `tools/test-exam.sh` runs on the Mac; seeded randomness is `awk srand()`; if fewer questions match than `--count`, draw them all and say so; `--missed` orders by miss count descending with ties shuffled; the start banner prints an estimated time (1 min per MC + each task's `minutes`); a task's availability is `dpkg-query` on its `requires.txt` packages.
- Commit messages are prefixed `exam:` and end with the `Co-Authored-By` line from the session's attribution rules.

## Review Focus

Five inputs the spec implies and no happy path exercises. Each has a test in the task that owns it.

1. **`:` and `|` inside header values** (`links: https://a/b | man exports(5)`), and **CRLF or trailing spaces** in files Luke edits on any editor. The header splits on the first colon only. Task 1.
2. **Too few or zero matching questions**: fewer than `--count` draws what exists and says so; zero exits 2 with a message, never an empty quiz. `--missed` with no history says "nothing missed yet". Task 3.
3. **Bad input at a prompt**: blank answer, out-of-range letter, uppercase, EOF on stdin, Ctrl-C mid-quiz. Re-prompt (max 3), record `unanswered`, and write partial results before exiting. Task 5.
4. **Wrong environment**: run with `sudo` (refused); a task drawn on a non-Linux host or without its packages (skipped with a reason). Task 5.
5. **Stale and colliding results**: history naming question ids no longer in the bank is ignored; two runs with the same date, mode and seed don't overwrite each other. Task 4.

---

## File Structure

| Path | Responsibility |
|---|---|
| `exam/lib/exam-common.sh` | Parse `.q`/`.key`, draw, record results, report. No prompts, no I/O except results files. |
| `exam/lib/task-common.sh` | Task helpers: session manifest, path allow-list, standard teardown. Sourced by every task's scripts. |
| `exam/exam.sh` | CLI, prompts, mode behaviour, task orchestration. |
| `exam/README.md`, `exam/results/.gitkeep` | Luke-facing docs; results directory. |
| `exam/bank/<topic>/<id>.{q,key}`, `<id>.d/` | The bank and hands-on task directories. |
| `tools/lint-bank.sh`, `tools/test-exam.sh` | Bank validation; unit tests. |
| `tools/fixtures/exam-bank/`, `tools/fixtures/exam-bad/` | A small good bank and one bad file per lint rule. |
| `tools/vmtest.sh` (modify) | Run an exam task directory through the lab lifecycle. |

---

### Task 1: Fixture bank and the question-file parser

**Files:**
- Create: `exam/lib/exam-common.sh`, `tools/test-exam.sh`, `tools/fixtures/exam-bank/**`

**Interfaces:**
- Produces (all in `exam-common.sh`, which sources `../../exercises/lib/common.sh`):
  - `q_field FILE KEY` → value of a header key (split on the **first** colon, trimmed, `\r` stripped); header ends at the first `---` line; empty output if absent.
  - `q_text FILE` → prompt lines (body minus choice lines). `q_choices FILE` → lines matching `^[a-e]\) `.
  - `q_links FILE` → one link per line (split on ` | `).
  - `key_path Q` → `.key` path beside a `.q`; `task_dir Q` → the `.d` path.
  - `key_field KEYFILE KEY` → same rules as `q_field`, for `answer`, `why`, `miss-a`…, `model`, `follow-up`.
  - `bank_questions BANKDIR` → every `.q` path, sorted, one per line.
- Fixture bank (ids are the filenames): topics `alpha` and `beta`; 6 mc (mix of taught/new, difficulty 1–3), 2 written (live only), 2 tasks, each with a `.d` directory holding all four scripts as inert stubs (one task also has `requires.txt` naming `llwl-no-such-package`). One mc has CRLF endings and a `links:` value containing `://` and ` | `.
- `tools/test-exam.sh`: sources `common.sh`, defines `assert_eq NAME EXPECTED ACTUAL` (uses `pass`/`fail`), ends with `finish`.

- [ ] **Step 1:** Write the fixtures and `tools/test-exam.sh` with failing tests: `test_q_field_first_colon` (links value keeps `https://`), `test_q_field_crlf` (no `\r`), `test_q_field_ignores_body` (a body line `id: nope` is not returned), `test_q_choices_and_text` (4 choices, prompt excludes them), `test_q_links_split`, `test_key_field_miss`, `test_bank_questions_sorted_ignores_d_dirs` (10 results).
- [ ] **Step 2:** Run `tools/test-exam.sh`. Expected: fails (functions undefined).
- [ ] **Step 3:** Implement the functions above in `exam/lib/exam-common.sh` with awk/sed only.
- [ ] **Step 4:** Run `tools/test-exam.sh`. Expected: `7 passed, 0 failed`.
- [ ] **Step 5:** Commit `exam: fixture bank and question-file parser`.

---

### Task 2: `tools/lint-bank.sh`

**Files:**
- Create: `tools/lint-bank.sh`, `tools/fixtures/exam-bad/*` (one broken question per rule)
- Modify: `tools/test-exam.sh`

**Interfaces:**
- Consumes: Task 1 parser functions.
- Produces: `tools/lint-bank.sh [--check-links] [BANKDIR]` (default `exam/bank`). Prints `LINT <path>: <message>` per problem; exit 0 clean, 1 otherwise. With `--check-links`, each `http(s)` link is fetched with `${LINT_CURL:-curl} --head --silent --fail --location --max-time 10`; `man name(N)` links are syntax-checked only.

Rules, each with a bad fixture and a test asserting its message: missing `.key`; mc `answer` not among the choices; a wrong choice without a `miss-<letter>` line; an mc with other than 4 choices; duplicate `id`; `id` not equal to the filename; invalid `type`/`scope`/`difficulty`/`modes` value; written question whose `modes` isn't exactly `live`; task without `minutes`; task `.d` missing any of `setup.sh check.sh solve.sh teardown.sh`; empty `links`; no `---` separator.

- [ ] **Step 1:** Add `test_lint_good_bank_clean` (fixture bank exits 0), one `test_lint_<rule>` per rule above, and `test_lint_links_use_curl_stub` (a stub script via `LINT_CURL` that fails for one URL → exactly that link reported).
- [ ] **Step 2:** Run `tools/test-exam.sh`. Expected: lint tests fail.
- [ ] **Step 3:** Implement `tools/lint-bank.sh`.
- [ ] **Step 4:** Run `tools/test-exam.sh`; then `shellcheck -x --source-path=SCRIPTDIR tools/lint-bank.sh tools/test-exam.sh exam/lib/exam-common.sh`. Expected: all pass, shellcheck silent.
- [ ] **Step 5:** Commit `exam: lint-bank with one test per rule`.

---

### Task 3: Selection — `draw_questions`

**Files:**
- Modify: `exam/lib/exam-common.sh`, `tools/test-exam.sh`

**Interfaces:**
- Consumes: Task 1 parser; `seen_ids RESULTSDIR` and `missed_ids RESULTSDIR`, which Task 4 provides. Task 3's tests define stub versions of both inside `tools/test-exam.sh`, so this task stands alone.
- Produces: `draw_questions` — reads env vars `EXAM_BANK EXAM_RESULTS EXAM_MODE EXAM_COUNT EXAM_TASK_CAP EXAM_SEED` and optional filters `EXAM_TOPICS EXAM_SCOPE EXAM_DIFFICULTY EXAM_TYPES EXAM_MISSED` (comma lists / `1`); prints chosen `.q` paths one per line, tasks included within `EXAM_TASK_CAP`. Notes go to stderr: `drew N of M requested`, `skipped (needs <pkg>): <id>`. Exit 2 with a message if nothing matches.
- Also produces `pkg_installed PKG` (`dpkg-query` on Linux, false elsewhere) and `estimate_minutes QLIST` → integer.

- [ ] **Step 1:** Write failing tests against the fixture bank: `test_draw_same_seed_same_draw`; `test_draw_different_seed_differs` (seeds 1 and 2); `test_draw_count_honoured`; `test_draw_task_cap` (cap 1 → at most 1 task); `test_draw_mode_filter` (open/closed never return written); `test_draw_filters` (topics, scope, difficulty, types); `test_draw_fewer_than_count` (prints all, stderr says `drew 3 of 5`); `test_draw_empty_pool_exit_2`; `test_draw_unavailable_task_skipped` (override `pkg_installed` to false → fixture task with `requires.txt` is absent and named on stderr); `test_draw_live_unseen_first` (stub `seen_ids` = half the bank → first picks are unseen); `test_draw_missed_orders_by_count` (stub `missed_ids` with counts); `test_draw_missed_empty_history` (exit 2, `nothing missed yet`); `test_draw_missed_ignores_unknown_ids` (a missed id not in the bank is never drawn); `test_estimate_minutes`.
- [ ] **Step 2:** Run `tools/test-exam.sh`. Expected: draw tests fail.
- [ ] **Step 3:** Implement. Shuffle with `awk -v s="$EXAM_SEED" 'BEGIN{srand(s)} {print rand() "\t" $0}' | sort -n | cut -f2-`; filter first, then shuffle, then apply count and task cap.
- [ ] **Step 4:** Run `tools/test-exam.sh`. Expected: pass.
- [ ] **Step 5:** Commit `exam: seeded draw with filters, task cap, unseen-first and missed ordering`.

---

### Task 4: Results and report

**Files:**
- Modify: `exam/lib/exam-common.sh`, `tools/test-exam.sh`

**Interfaces:**
- Consumes: Task 1 parser.
- Produces:
  - `results_path RESULTSDIR MODE SEED` → unique path `<date>-<mode>-<seed>.tsv` (suffix `-2`, `-3`… on collision); writes the header row.
  - `result_append TSV QID TYPE SCOPE RESULT CONFIDENCE ANSWER` — result ∈ `correct wrong unanswered skipped asked-pass asked-discuss`; confidence ∈ `1 2 3 -`; ANSWER is the letter picked or `-`; adds a UTC ISO timestamp (column 6) and writes ANSWER as column 7.
  - `seen_ids RESULTSDIR` → every qid in any TSV; `missed_ids RESULTSDIR` → `qid<TAB>count` for qids with `wrong` results.
  - `report_summary TSV BANKDIR` → text report: `taught` score, `new` score (correct/total over mc and task only), by topic, by difficulty, and calibration lines `confidently wrong` (conf 3, wrong), `lucky guesses` (conf 1, correct), `solid` (conf 3, correct). Qids missing from the bank are ignored.

- [ ] **Step 1:** Write failing tests: `test_results_path_collision` (same args twice → `…-1.tsv`, `…-1-2.tsv`); `test_result_append_columns` (seven tab-separated columns, column 6 matches `^[0-9]{4}-`, column 7 is the letter); `test_seen_and_missed`; `test_missed_ignores_unknown_ids_in_report`; `test_report_two_scores_independent` (a `new` miss leaves the `taught` score unchanged); `test_report_calibration`; `test_report_written_unscored`.
- [ ] **Step 2:** Run `tools/test-exam.sh`. Expected: fail.
- [ ] **Step 3:** Implement with awk over the TSV and a qid→(topic, scope, difficulty) lookup built from the bank.
- [ ] **Step 4:** Run `tools/test-exam.sh`. Expected: pass.
- [ ] **Step 5:** Commit `exam: results files and report with two scores and calibration`.

---

### Task 5: The runner — `exam/exam.sh`

**Files:**
- Create: `exam/exam.sh`, `exam/results/.gitkeep`
- Modify: `tools/test-exam.sh`

**Interfaces:**
- Consumes: Tasks 1, 3, 4. Task runtime (Task 6) is called through three functions this task declares as no-op stubs for MC-only runs: `task_session_start`, `task_run QFILE` (returns 0 pass, 1 fail), `task_session_end`. Task 6 provides the real ones in `exam/lib/exam-task.sh`, which `exam.sh` sources if present.
- Produces: `exam.sh [flags]` and `exam.sh review RESULTS.tsv`; env `EXAM_BANK` and `EXAM_RESULTS` override the paths (tests use them). Reads every prompt from stdin so tests can pipe answers. Exit 0 finished, 2 usage or empty pool, 130 interrupted.

Behaviour (spec "Modes" table is the contract):
- Banner: mode, seed, count, estimated minutes. Refuses `sudo`. MC: ask `confidence (1-3)?` then `answer (a-d)?`; accept upper case; re-prompt up to 3 times then record `unanswered`.
- `open`: after each answer print ✔/✘, `why`, and for a wrong answer the `miss-<letter>` line, then links. `closed`: nothing until the end, then the report with each question's `why` and links. `live`: tasks show pass/fail immediately and ask for an explain-it-back pause; MC feedback waits for the end; written questions print the prompt, wait for Enter, then ask `[p]ass / [d]iscuss`.
- `review TSV` replays every `wrong` or `unanswered` question with the correct answer, `why`, the `miss-<letter>` line for the letter in column 7, and links.
- At the end of every run the runner also writes `report_summary` output to a `.md` beside the TSV (named the same), for Luke to drop into `notes/`.
- On EOF or SIGINT: remaining questions recorded `unanswered`, partial TSV written, `task_session_end` run, exit 130 (SIGINT) or 0 (EOF).

- [ ] **Step 1:** Write failing tests (stdin-driven, against the fixture bank): `test_run_open_feedback_after_each` (output has `why` after question 1, before question 2); `test_run_closed_no_feedback_until_end`; `test_run_live_written_verdict` (`p` → `asked-pass` in TSV); `test_run_confidence_then_answer_recorded` (TSV columns 5 and 7); `test_run_writes_md_summary` (`.md` exists beside the TSV and names both scores); `test_run_uppercase_answer`; `test_run_bad_input_reprompts_then_unanswered`; `test_run_eof_records_remaining_unanswered`; `test_run_sigint_writes_partial_results_exit_130`; `test_run_refuses_root` (stub `EUID` via `EXAM_FAKE_ROOT=1`); `test_run_task_skipped_without_linux_or_pkg`; `test_review_replays_misses_with_misconception`; `test_run_empty_pool_exit_2`; `test_run_defaults_per_mode` (count and cap in the banner).
- [ ] **Step 2:** Run `tools/test-exam.sh`. Expected: runner tests fail.
- [ ] **Step 3:** Implement `exam.sh`, using `trap` for INT and EXIT. Flag parsing is a plain `while/case` loop, long flags only.
- [ ] **Step 4:** Run `tools/test-exam.sh` and shellcheck on `exam/exam.sh`. Expected: pass, silent.
- [ ] **Step 5:** Commit `exam: runner with open, closed and live modes, and review`.

---

### Task 6: Task runtime and task helpers

**Files:**
- Create: `exam/lib/exam-task.sh`, `exam/lib/task-common.sh`
- Modify: `tools/test-exam.sh`

**Interfaces:**
- Produces in `task-common.sh` (sourced by each task's scripts, runs as root):
  - `task_manifest_add KIND VALUE` — appends to `${EXAM_MANIFEST:-/var/lib/llwl-exam/standalone.manifest}`; kinds `path unit user group note`.
  - `task_path_allowed PATH` → 0 only for paths under `/var/lib/llwl-exam/` or whose basename starts `llwl-exam-`, with no `..` segment.
  - `task_teardown_standard` — reverse-order removal of manifest entries after allow-list checks: paths (`rm -rf` only if allowed), units (names must start `llwl-exam-`), users and groups (names must start `llwl-exam-`); warns and refuses anything else.
- Produces in `exam-task.sh` (sourced by `exam.sh`): `task_session_start` (creates the session manifest with `sudo`), `task_run QFILE` (runs `setup.sh` under `sudo` with `EXAM_MANIFEST`, prints the prompt, waits for Enter, runs `check.sh` as Luke, prints its output, returns its status), `task_session_end` (runs each started task's `teardown.sh` in reverse; safe to call twice). `exam.sh` installs it on EXIT and INT.

- [ ] **Step 1:** Write failing, Mac-runnable tests with a temp directory standing in for `/var/lib/llwl-exam` (the path prefix is read from `EXAM_STATE_DIR`, default `/var/lib/llwl-exam`): `test_path_allowed_inside_and_prefix`; `test_path_allowed_rejects_dotdot_and_outside` (`/etc/passwd`, `/var/lib/llwl-exam/../x`); `test_teardown_standard_refuses_tampered_manifest` (a `user root` and `unit ssh.service` line are refused, a legitimate path is removed); `test_session_end_runs_teardowns_in_reverse_and_twice_is_safe` (stub task dirs that append to a log).
- [ ] **Step 2:** Run `tools/test-exam.sh`. Expected: fail.
- [ ] **Step 3:** Implement. Calls to `sudo` go through a `RUN_PRIV` variable, set to empty in tests.
- [ ] **Step 4:** Run `tools/test-exam.sh` and shellcheck. Expected: pass, silent.
- [ ] **Step 5:** Commit `exam: task runtime and allow-listed manifest helpers`.

---

### Task 7: Run an exam task through `tools/vmtest.sh`

**Files:**
- Modify: `tools/vmtest.sh`, `tools/README.md`, `tools/fixtures/exam-bank/alpha/fx-task-1.d/` (replace its stubs with a trivial real task: setup creates `/var/lib/llwl-exam/fx1/file` with mode 000; check passes when it is readable by the user; solve does `chmod 644`; teardown via `task_teardown_standard`)

**Interfaces:**
- Produces: `tools/vmtest.sh exam:<repo-relative path of the question stem>` (for example `exam:exam/bank/core-linux/core-t01` or `exam:tools/fixtures/exam-bank/alpha/fx-task-1`, no `.q` or `.d`) — accepted in addition to `lab<n>`. Sets `LAB_DIR=/tmp/llwl/<stem>.d` and the step-3 script to `$LAB_DIR/solve.sh`; steps 1, 2, 4, 5 use the task's `setup.sh`, `check.sh`, `teardown.sh` unchanged; the sync step `chmod`s those four scripts. Everything else (sources, snapshots, sabotages) is unchanged. A new `leak-task` sabotage in `SELFTEST_CATALOGUE` leaves a file `/var/lib/llwl-exam/selftest-leak` after teardown.

- [ ] **Step 1:** Read `tools/vmtest.sh` lines 1–60 and 520–600 for the argument parse and sync step, then add the failing run: `tools/vmtest.sh exam:tools/fixtures/exam-bank/alpha/fx-task-1`. Expected: rejects the argument.
- [ ] **Step 2:** Add `/var/lib/llwl-exam` to `LEFTOVER_GLOBS` and `exam/` to the files the sync step makes executable; implement the argument form.
- [ ] **Step 3:** Run `tools/vmtest.sh exam:tools/fixtures/exam-bank/alpha/fx-task-1`. Expected: all assertions PASS.
- [ ] **Step 4:** Watch the new assertion fail: `LLWL_SELFTEST=leak-task tools/vmtest.sh exam:tools/fixtures/exam-bank/alpha/fx-task-1`. Expected: exit 0 with `SELFTEST PASS`. Re-run `tools/vmtest.sh lab4`. Expected: still PASS (no regression).
- [ ] **Step 5:** Document the argument form and the sabotage in `tools/README.md`; shellcheck `tools/vmtest.sh`; commit `vmtest: run an exam task directory, with a watched leak-task sabotage`.

---

### Tasks 8–10: Question bank, in three batches

Same shape for each batch. **Authoring rules** (from the spec): scenario framing over trivia; exactly one answer among a–d; every wrong choice has a `miss-<letter>` line naming the belief it reveals, not "this is wrong"; `why` is at most three sentences; 1–3 `links` to man pages or primary docs; `scope` per the spec table and `difficulty` roughly 20/50/30 across 1/2/3; modelled on the RHCSA and LFCS objectives; every factual claim checked against official docs; written questions have `model:` and 2–3 `follow-up:` lines and list only `live`. File names: `exam/bank/<topic>/<prefix>-<nnn>.{q,key}`, `id` equals the filename.

**Task 8 — Batch A:** `core-linux` (12 MC, 2 written), `storage` (12 MC incl. ZFS/Lustre concepts tagged `new`, 2 written), `containers` (8 MC, 1 written). Prefixes `core`, `sto`, `con`.
**Task 9 — Batch B:** `systemd-boot-kernel` (10 MC, 2 written), `networking` (12, 2), `auth-identity` (8, 2), `monitoring-backups` (8, 1). Prefixes `sys`, `net`, `auth`, `mon`.
**Task 10 — Batch C:** `hpc-slurm` (10 MC, 2 written), `rhel-concepts` (6, 1), `hardware` (6, 1; NVIDIA basics and IPMI/BMC only). Prefixes `slurm`, `rhel`, `hw`.

- [ ] **Step 1:** Author the batch's questions.
- [ ] **Step 2:** Run `tools/lint-bank.sh --check-links`. Expected: exit 0, no `LINT` lines.
- [ ] **Step 3:** Run `tools/test-exam.sh` (still green) and `EXAM_RESULTS=$(mktemp -d) exam/exam.sh --mode open --seed 1 --count 10 < /dev/null`. Expected: banner shows 10 questions, a results file lands in that temp directory (not in `exam/results/`), exit 0.
- [ ] **Step 4:** Commit `exam: question bank batch <A|B|C>`.
- [ ] **Step 5 (gate):** **Stop.** Tell Bennett the batch is ready and which files hold the SLURM, Lustre, ZFS and hardware items. Do not start the next batch until Bennett has reviewed this one and said so.

---

### Tasks 11–14: Hands-on tasks, in four batches

Every task directory `exam/bank/<topic>/<id>.d/` holds `setup.sh`, `check.sh`, `solve.sh`, `teardown.sh` and, when it needs packages, `requires.txt`. Rules: `setup.sh` runs as root, sources `task-common.sh`, creates only allow-listed paths and records each in the manifest; `check.sh` runs as the user (`refuse_root`), uses `exercises/lib/common.sh` helpers where they exist, prints symptoms never fixes, and exits 1 with a `FAIL` line when planted; `teardown.sh` calls `task_teardown_standard` plus its own handling for what the standard one does not know. The `.q` has `type: task`, `scope`, `difficulty`, `minutes`, `modes: open,closed,live`, and prose that names the symptom, not the cause.

For each: `tools/vmtest.sh exam:exam/bank/<topic>/<id>` must PASS, and a hand-written sabotage for the task's leak (a stray file, mount, unit, container or VG) must be **seen failing** before the task is committed.

**Task 11 — `core-linux` and `auth-identity`** (`taught`):
- `core-t01` setgid shared directory: setup makes group `llwl-exam-team`, users `llwl-exam-u1` and `llwl-exam-u2`, dir mode 770 without setgid. Check (as root via `as_user`, `new_file_group`, `can_user_write`): a file `u1` creates is group `llwl-exam-team` and `u2` can write it.
- `core-t02` deleted file held open: setup starts `llwl-exam-holder.service` holding a deleted file open. Check: `deleted_files_held_open` shows nothing for the path **and** the holder unit is not the thing that was killed (it still exists as a loaded unit).
- `auth-t01` sudoers: user `llwl-exam-ops` with a broken `/etc/sudoers.d/llwl-exam-ops`. Check: `sudo_permits` allows restarting `llwl-exam-demo.service` only, denies `/bin/bash`, and `visudo -c` passes.

**Task 12 — `systemd-boot-kernel` and `monitoring-backups`:**
- `sys-t01` restart on failure: `llwl-exam-flaky.service` dies once started. Check: kill the main PID, within 10 s a new PID is active.
- `sys-t02` persistent sysctl: setup records and lowers `vm.swappiness`. Check: set it to 0, run `sysctl --system`, read it back as the target value; restore the original in teardown via a `note` entry.
- `mon-t01` journalctl: `llwl-exam-report.service` fails for a reason visible only in `journalctl -u`. Check: the unit runs to success.

**Task 13 — `storage` and `networking`:** (`requires.txt`: `lvm2`, `nfs-kernel-server`)
- `sto-t01` fstab `nofail`: a marked line (`# llwl-exam`) for a missing device. Check: `fstab_lines_missing_nofail` is empty for it and `findmnt --verify` is clean. Teardown removes only the exact marked line recorded in the manifest.
- `sto-t02` extend LV online: VG `llwlexamvg` on a loop image, nearly full ext4 LV. Check: write a file bigger than the original free space; filesystem is mounted throughout. Teardown follows lab 3's `vg_is_ours` rule.
- `net-t01` port squatter: `llwl-exam-squatter.service` holds port 18080; `llwl-exam-web.service` needs it. Check: `curl` to 18080 returns the web service's body and the squatter unit is stopped.
- `net-t02` wrong NFS export: drop-in `/etc/exports.d/llwl-exam.exports` exports to the wrong subnet. Check: `mount -t nfs -o vers=4 127.0.0.1:…` succeeds under `timeout`, and the export is not widened to `*` or `0.0.0.0/0`.

**Task 14 — `containers`:** (`requires.txt`: `docker.io`)
- `con-t01` Dockerfile fix: a Dockerfile with one defect so `docker build` fails. Check: an image labelled `llwl.exam=con-t01` exists and `sudo docker run` prints the expected string. Teardown reports the image, never removes it.
- `con-t02` container reachability: `llwl-exam-client` (default bridge) cannot reach `llwl-exam-web` (user-defined network). Check: `docker exec llwl-exam-client wget -qO- http://<web ip>` returns the page.

Each task's steps: **Step 1** write `.q` and `.key`; **Step 2** write the four scripts; **Step 3** `tools/vmtest.sh exam:exam/bank/<topic>/<id>` PASS; **Step 4** watch the leak sabotage fail; **Step 5** `tools/lint-bank.sh` clean and commit `exam: hands-on tasks (<topics>)`.

---

### Task 15: Docs and the stale ladder

**Files:**
- Create: `exam/README.md`
- Modify: `README.md`, `exercises/README.md`

- [ ] **Step 1:** `exam/README.md` (for Luke): what the exam is for ("find the gaps, not a grade"), what `taught` and `new` mean, the three modes with copy-pasteable commands, the flag table, how to read the report and the calibration section, how to commit `results/` and open a PR like a lab, what a task will and will not touch, and that written questions are live-only.
- [ ] **Step 2:** `README.md`: add `exam/` to "What's here"; replace ladder row 5 with "SLURM and Ansible — a small cluster across your machine and the two lab 4 containers, and one change applied to all of it" (per the lab 4 spec); leave rows 6–10 alone and say so in the commit message.
- [ ] **Step 3:** `exercises/README.md`: one paragraph under "Adding a lab" pointing exam tasks at `exam/lib/task-common.sh` and the `tools/vmtest.sh exam:exam/bank/<topic>/<id>` form.
- [ ] **Step 4:** Commit `exam: README, ladder row 5, exercises pointer`.

---

### Task 16: Full verification

- [ ] **Step 1:** `shellcheck -x --source-path=SCRIPTDIR exam/exam.sh exam/lib/*.sh exam/bank/*/*.d/*.sh tools/*.sh`. Expected: silent.
- [ ] **Step 2:** `tools/lint-bank.sh --check-links`, then `tools/test-exam.sh`. Expected: exit 0; all pass.
- [ ] **Step 3:** `tools/vmtest.sh exam:exam/bank/<topic>/<id>` for every task (12). Expected: PASS each.
- [ ] **Step 4:** In `llwl-test` (`orb -m llwl-test`), with the repo synced: run each mode with scripted stdin — `open` all-correct and all-wrong (compare reports: scores 100%/0%, calibration lines differ), `closed` (no feedback until the end), `live` (tasks immediate, MC at the end, `review` replays misses), `--missed` after the all-wrong run (draws exactly those), `--mode live` after an `open` run (unseen questions first).
- [ ] **Step 5:** Interrupt a drawn task mid-run with Ctrl-C. Expected: exit 130, partial TSV exists, `/var/lib/llwl-exam/` holds nothing from the session, and `orb -m llwl-test sudo vgs; sudo losetup --list` show no leftovers.
- [ ] **Step 6:** Commit any fixes. Then hand the branch to Bennett with: the list of calls made in this plan, anything from the dry run that surprised, and which batches Bennett reviewed.
