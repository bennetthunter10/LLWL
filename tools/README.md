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

That last clause is deliberately weaker than "without a trace". The leftover verdict is computed
over a fixed list of sources — two name databases and a handful of path globs — and every run
prints that list, along with the kinds of state it cannot see, before it starts. Read the banner
before trusting a `PASS`: a lab that leaks something off the list still passes. Adding a source is
how the list shrinks, and no source is trusted until it has been watched failing.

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
