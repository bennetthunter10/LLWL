# tools/

Development tooling for people *writing* labs. Learners never need anything in here.

## vmtest.sh

The repo's test suite. Labs are Ubuntu and systemd; development is usually not, so every lab is
verified inside a disposable Ubuntu machine rather than on your laptop.

    tools/vmtest.sh lab1            # assert lab1 is well-formed
    tools/vmtest.sh lab2 --keep     # ... and leave the synced repo in the machine to poke at

A lab is well-formed when it plants cleanly, fails its own checker afterwards, goes green under
`solutions/bennett.sh`, breaks again when re-planted from the solved state, and tears down
leaving behind nothing the harness knows how to look for. Run it before opening a PR that adds
or changes a lab.

### Running one exam task: `exam:<stem>`

A hands-on exam question is a `<stem>.q` file with a `<stem>.d/` directory beside it, holding
`setup.sh`, `check.sh`, `solve.sh`, `teardown.sh` and optionally `requires.txt`. The harness runs
it through the same lifecycle as a lab, named by the repo-relative path of the stem, with no `.q`
or `.d`:

    tools/vmtest.sh exam:exam/bank/core-linux/core-t01
    tools/vmtest.sh exam:tools/fixtures/exam-bank/alpha/fx-t-1 --keep

What changes from a lab: the directory is `/tmp/llwl/<stem>.d` inside the machine, step 3 runs
`solve.sh` as root where a lab runs `solutions/bennett.sh`, and the sync step makes those four
scripts executable. Everything else, the sources, the snapshots, the leftover sweep and the
sabotages, is the same. The stem is validated on the host before anything runs: letters, digits,
dot, dash, underscore and slash only, relative, no empty, `.` or `..` segment, and both `<stem>.q`
and `<stem>.d/` must exist. Anything else is a usage error, exit 2.

A task's state lives in `/var/lib/llwl-exam`, and the task runtime removes its manifest and that
directory when teardown is clean, so the leftover sweep expects nothing there afterwards.
`LEFTOVER_GLOBS` lists it by name (the broader `/var/lib/llwl-*` already matches it).

### requires.txt

A lab that needs packages the stock image lacks declares them in
`exercises/<lab>/requires.txt`, one apt package per line. An exam task does the same in
`<stem>.d/requires.txt`, read and validated identically. Blank lines and `#` comments are
ignored; there is no other syntax. No file means no packages.

The harness installs them **before** it takes the baseline snapshot, because packages bring users,
groups and files of their own — `nfs-kernel-server` arrives with a `statd` account — and those
belong to the machine, not to the lab. Installed afterwards they would read as something the lab
leaked.

It is a list rather than a `provision.sh` the harness would run as root, and that is a security
decision. A free-form root script executing before the baseline is the one place in this harness
where a lab could widen privilege with nothing watching; it would launder exactly what assertion 7
exists to catch. Names are validated against `^[a-z0-9][a-z0-9+.-]*$` and passed to `apt-get` as
separate arguments, never interpolated into a command line, so a line in that file is a package
name or it is an error.

### Sources and snapshots

Every kind of state the harness can see is one line of the `SOURCES` registry at the top of
`vmtest.sh`, as `name|command`. The command runs inside the machine and prints one name per line.
Nothing else names a source: the banner prints the registry, `snapshot` walks it, and the
assertions read the files it writes — so a source the banner advertises is necessarily one the run
actually took. **Teaching the harness to see a new kind of state is adding a line there**, plus a
sabotage proving the new assertion can fail.

Each source is captured at four moments — `pre`, `post-setup`, `post-solution`, `final` — into a
temporary directory, one file per moment per source, alongside the derived sets the assertions
compare (`derived.lab-groups`, `derived.unexpected-users`, and so on). Files rather than variables
because macOS ships bash 3.2 and has no associative arrays, and because the directory outlives the
run. It is kept when you pass `--keep` **and whenever the run exits non-zero**, since a red run is
exactly when somebody wants the whole derivation rather than the one line that failed. The path is
printed at the end.

That last clause is deliberately weaker than "without a trace". The leftover verdict is computed
over a fixed list of sources — two name databases and a handful of path globs — and every run
prints that list, along with the kinds of state it cannot see, before it starts. Read the banner
before trusting a `PASS`: a lab that leaks something off the list still passes. Adding a source is
how the list shrinks, and no source is trusted until it has been watched failing.

### Host-global sources: `loop`, `lvm`, `mount`

Three sources look at state that does not belong to the machine the lab ran in.

- `loop` lists every loop device and its backing file (`losetup --list`).
- `lvm` lists volume groups and logical volumes by name (`vgs`, `lvs`).
- `mount` lists every mount whose target, source or type contains `llwl` (`findmnt`).

All three are in `fail` mode: anything present after teardown that was not there before is a
failure. `lvm` was promoted from `note` once lab 3 installed `lvm2` and `leak-lvm` could be watched
reaching it.

**This state is host-global and survives `orb delete`.** OrbStack machines share the host's kernel,
so a loop device or a volume group made inside `llwl-test` belongs to the kernel, not to the
machine. Deleting the machine does not detach it. Check with `orb -m llwl-test sudo vgs; sudo
losetup --list` if a run was killed halfway.

Two concurrent `vmtest.sh` runs would also collide: they share one kernel, so both would try to
create a volume group called `llwlvg`. Run one at a time.

The harness cannot reboot the machine under test, so **reboot survival is proven only by proxy**:
the mount units are enabled and `systemd-analyze verify` is clean. That is evidence the units
would be picked up at boot, not proof that they were.

### Testing the test: `LLWL_SELFTEST`

An assertion nobody has watched fail is an assertion nobody has tested. A glob that matches
nothing and a comparison against an empty string both look exactly like success, so the harness
can break the machine on purpose and then has to notice:

    LLWL_SELFTEST=leak-unit tools/vmtest.sh lab2

The verdict is inverted. **Exit 0** means an assertion caught the damage — the `FAIL` it prints is
the result you wanted. **Exit 1** means the whole lifecycle went green with the damage in place,
and whatever should have caught it is blind. **Exit 2** means the run died before the sabotage was
applied, so it says nothing either way; an unrelated breakage must never read as a clean catch. An
unknown sabotage name also exits 2 and prints the catalogue, rather than quietly running an
ordinary test and handing you a green.

Damage is always undone, on every path, by an `EXIT` trap — `llwl-test` is reused by later runs and
the harness does not get to leak either.

`leak-task` is the one for exam tasks, and is run against a task rather than a lab:

    LLWL_SELFTEST=leak-task tools/vmtest.sh exam:tools/fixtures/exam-bank/alpha/fx-t-1

It leaves `/var/lib/llwl-exam/selftest-leak` after teardown, and only the leftover sweep can see it.
It was watched going blind (exit 1, `SELFTEST FAIL`) with both `/var/lib/llwl-exam` and
`/var/lib/llwl-*` removed from `LEFTOVER_GLOBS`, and caught by either one alone.

Two more are for exam tasks that touch the kernel or `/etc/sysctl.d`:

- `leak-sysctl` changes `vm.swappiness` after teardown. That setting is kernel state, shared by every
  machine on the same kernel and visible to no file listing, so the `swappiness` source (enforced) is
  the only thing that can see it. The value is read first and put back on every path. The source was
  watched blind in note mode (exit 1, `SELFTEST FAIL`) and caught once promoted to `fail`.
- `leak-sysctl-file` leaves a comment-only `/etc/sysctl.d/llwl-selftest.conf`. It was watched going
  blind (exit 1) with `/etc/sysctl.d/*llwl*` removed from `LEFTOVER_GLOBS`, and caught with it.

Four more are for the storage and networking exam tasks. Each was watched going blind first, then
caught:

- `leak-fstab` appends a comment line to `/etc/fstab`. The `fstab` source (enforced) lists the file's
  hash and lines. It was watched blind in note mode (exit 1, `SELFTEST FAIL`) and caught once
  promoted to `fail`. The cleanup removes only that exact line, by rebuilding the file in `/etc`
  (`cp -p`, then a rename over `/etc/fstab`), never by truncating it.
- `leak-mntdir` leaves `/mnt/llwl-selftest-dir`. It went blind (exit 1) with `/mnt/llwl*` removed from
  `LEFTOVER_GLOBS`, and was caught with it.
- `leak-exportfile` leaves a comment-only `/etc/exports.d/llwl-selftest.exports` (and the directory,
  when it was absent: a marker in `/run` says the harness made it, and the cleanup removes the
  directory only then). It went blind with `/etc/exports.d/*llwl*` removed from `LEFTOVER_GLOBS`,
  and was caught with it.
- `leak-listener` leaves a detached python3 listener on `127.0.0.1:18999`. The `listen` source
  (enforced) lists loopback listeners on ports 18000-18999. It was watched blind in note mode and
  caught once promoted to `fail`. The cleanup kills only the pid it wrote, and only if that is
  still python3.

Run `LLWL_SELFTEST=list tools/vmtest.sh lab1` (or any unknown name) to see the catalogue. **A new
assertion is not finished until a sabotage has been seen defeating it and then caught by it.**

The machine is created on demand and named `llwl-test`. Delete it with `orb delete llwl-test`.

Get a shell in it with `orb -m llwl-test`. Run root-requiring lab scripts the way a learner does,
with `sudo`, not `orb -u root`: the latter leaves `SUDO_USER` unset, which some labs read.

## shellcheck

Every script in the repo is expected to be clean. Run it from the repo root, with the source path
set so the `source "$HERE/../lib/common.sh"` lines can be followed:

    shellcheck -x --source-path=SCRIPTDIR \
        exercises/lab*/*.sh exercises/lab*/solutions/*.sh exercises/lib/common.sh tools/*.sh

Do not disable a warning to make it pass. If one is genuinely wrong for a line, disable that line
only, with a comment saying why (see step 0 of `vmtest.sh`).

## test-common.sh

Unit tests for `exercises/lib/common.sh`. Run inside the machine:

    orb -m llwl-test sudo /tmp/llwl/tools/test-common.sh
