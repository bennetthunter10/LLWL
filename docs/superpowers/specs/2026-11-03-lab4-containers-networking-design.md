# Lab 4 — Two machines that can reach each other: containers, addresses, and a filesystem from somewhere else

Status: design, ready for Bennett's read. A builder check will run against it before hand-over.

Supersedes the lab 4 section of the labs 3–5 plan, which was built around NFS semantics. That
design is withdrawn; see *What changed and why*.

## Why this lab, and why here

Lab 3 ended with storage that lives on the machine using it. This lab answers the next question:
what if it doesn't.

But the real subject is networking, and the reason is simple — **Luke knows nothing about it yet.**
Everything in labs 1 to 3 happened inside one machine. He has never had to care that two machines
are different places, that they find each other by number, or that a number can be wrong. Lab 5
puts a SLURM cluster across three machines and manages it with Ansible, and none of that is
teachable to someone who has not first watched two machines fail to reach each other.

So: **networking is the spine, containers are the vehicle, NFS is the payoff.** Containers exist
because they are the cheapest way to have a second and third machine on a laptop. NFS exists
because a cluster needs a shared filesystem and because "a disk that isn't here" is the most
concrete possible demonstration that the network is real.

## What changed and why

The approved labs 3–5 plan had lab 4 as an NFS lab: `root_squash`, `all_squash` with `anonuid`,
exports surviving `exportfs -ua`, and an ungameable uid-equality check as its spine. Bennett's
direction supersedes it:

- **NFS is the tool, not the topic.** It earns its place as "this is how a filesystem on another
  machine appears on yours," and nothing more. Every tier that was about NFS *semantics* is gone.
- **Setting up the containers is the hard part**, and it should be.
- **Networking is the focus** — addresses, subnets, ports — pitched at someone starting from zero.
- **Puppet is dropped from the course entirely.** Lab 5 is SLURM and Ansible. The old lab 5 spent a
  whole tier on an Ansible-versus-Puppet comparison and needed three constraints to fit; without it
  lab 5 is Ansible against a real cluster, which is both more useful and more honest about what
  Bennett actually runs.
- **He builds from Dockerfiles lab by lab.** The ritual repeats, so the artifact with continuity is
  a file he can read and extend, not a container he is afraid to delete.

**The ladder row needs rewording.** `README.md` currently says lab 4 is "Storage that lives
somewhere else". That is now the last third of the lab. Suggested: *"Two machines that can reach
each other"* — with the knowledge column naming containers, IP addresses, subnets, ports, and
mounting a filesystem across a network.

## Tone

Carried forward and non-negotiable. Luke is a beginner who is improving fast. No
privilege-escalation exercises. Nothing punishes him for not knowing a thing the lab has not
taught. A wrong turn is allowed; being told *why* it was wrong is required.

**New for this lab: Bennett is on Discord with him, before and during.** The README does not have
to teach networking from first principles and should not try. It names concepts honestly, gives him
the commands, and leaves depth to the conversation. Written material that tries to replace a
conversation is usually worse at both.

## Learning objectives

By the end Luke can:

1. Read a Dockerfile, make a specific change to it, and rebuild — and say what an image is versus
   what a container is.
2. Bring up two containers on a network he created, and find out what addresses they got.
3. Explain what an IP address and a subnet are, well enough to look at two numbers and say whether
   they are on the same one.
4. Say what a port is, in the abstract. Nothing listens in this lab; lab 5 makes it real.
5. Diagnose "it can't reach it" with `ip addr`, `ping` and `ss`, rather than guessing.
6. Export a directory from one machine and mount it on another, and recognise the two failures he
   hit on the way.

## Premise

The build team needs somewhere to put nightly artefacts that every machine can see. Luke is
standing up two build nodes and a share for them. The nodes are containers; the share lives on his
own machine. Nothing talks to anything yet.

## Decisions taken (Bennett's, during brainstorming)

- NFS stays, strictly as the mechanism for making a remote filesystem appear locally.
- Containers are the hard part; networking is the focus; both outrank NFS.
- He makes **small edits to a provided Dockerfile** rather than authoring one.
- **Two defects, in this order: a packaging error, then a subnet error.**
- A port is a concept here; nothing listens until lab 5.
- Build from Dockerfiles in every lab, for consistency.
- Puppet is out of the course.
- Lab 5 is a SLURM cluster plus Ansible playbooks across the local machine and the two containers.
- Bennett provides live support on Discord, so the README can be tight.
- **Luke discovers the subnet rather than being told it.** `docker network create` with no
  `--subnet`; he finds what Docker gave him. Part 4 is then a comparison of two numbers he had to
  go and look up, not one he was handed.
- **The share is owned by Luke himself**, not by a lab service account, so the wrong-name effect in
  Part 5 happens for free and is completely realistic.

## Goals, non-goals, anti-goals

**Goals.** The six objectives above, in a lab that is mostly hands-on-keyboard and short on prose.

**Non-goals.** Docker Compose, Dockerfile authoring from scratch, multi-stage builds, image
registries, DNS, routing between subnets, firewalls, IPv6, NFSv4 ACLs, Kerberos, `root_squash`
semantics, and anything about NFS beyond export-and-mount.

**Anti-goals** — failures even if it technically works:

- He copies `docker run` lines he cannot explain. Every flag he types should be one he could
  justify, or one the README explicitly says is boilerplate and why.
- "Subnet" stays a word he has read rather than a number he has compared.
- The lab fills his root filesystem, exports anything to the open network, or leaves containers,
  networks or exports behind.
- A probe hangs the checker. A hard NFS mount against a dead server blocks in D state and takes the
  calling process with it.

## What `setup.sh` plants

1. **`/srv/llwl-share/`** — the directory to be exported, with a seed file inside, **owned by
   `$SUDO_USER`** — Luke himself. Lab 4 creates its own; it does **not** reuse lab 3's storage. The
   standing rule that every lab is self-contained applies.

   Ownership by the learner is deliberate. On a standard Ubuntu install he is uid 1000, and
   `ubuntu:24.04` ships a user `ubuntu` at uid 1000, so the file appears inside the container as
   owned by somebody else entirely — the Part 5 effect, free and realistic. The README must be
   worded to survive either outcome: it says *the name you see is whoever holds that number in the
   container's passwd file*, and does not promise the string `ubuntu`. Teardown must therefore
   remove the directory without touching the account, which it never created.

2. **An export drop-in** at `/etc/exports.d/llwl-share.exports`, **already present and already
   wrong** — it permits `10.99.0.0/24`, which is nowhere near Docker's address pools (172.17.0.0/16
   upward) and so can never accidentally match what Luke's network gets. This is defect two,
   planted at setup time rather than contrived later. `/etc/exports` is never touched, and
   `/etc/exports.d/` is created if absent — it does not exist on a stock Ubuntu.

   `setup.sh` does **not** activate the export and does not start `nfs-server`: it cannot, because
   the no-packages rule means `nfs-kernel-server` may not be installed yet. The README has Luke
   install and start it, at which point his own server reads the wrong drop-in. His first mount
   attempt therefore reaches a live server and is refused by it, which is the error the lab wants.

3. **A reference Dockerfile**, tracked in the repo at `exercises/lab4/node/Dockerfile`, which
   `setup.sh` copies to a working path it owns — `/srv/llwl-build/Dockerfile`. Luke edits the copy.
   It is a working image definition with one deliberate omission: it never installs the NFS client.
   This is defect one.

   Copy-not-edit-in-place resolves three things at once. `setup.sh` keeps its promise to create
   only paths it owns and never to modify repo files. A re-plant restores the defect, which the
   harness requires at step 4 and which an edited tracked file could never satisfy. And the
   continuity Bennett asked for lives where it belongs: lab 5 ships its own reference Dockerfile
   that is visibly lab 4's plus `slurmd`, so he can diff them.
4. **No containers, no network, no image.** Luke builds and runs those; that is the lab.
5. **No packages.** `requires.txt` carries `docker.io` and `nfs-kernel-server` for the harness; the
   README asks Luke to install the same two by hand.

## The shape of the work

### Part 1 — build the nodes

Read the Dockerfile. Make the edits the README names. Build the image, create a network, run two
containers on it with names `llwl-node1` and `llwl-node2`.

Taught here: image versus container; build versus run; why every Docker command in this course is
`sudo docker` and never a `docker` group — group membership is passwordless root
(`docker run -v /:/host`), and this repo has forbidden privilege-escalation shortcuts since lab 2.
Three sentences, not a lecture.

**What is given versus what he types.** `--cap-add SYS_ADMIN --security-opt apparmor=unconfined` is
given as boilerplate with two sentences of why: mounting is a privileged operation, and we grant
the one capability that allows it rather than reaching for `--privileged`. Everything else he
types and should be able to justify — `--name`, `--network`, `--label llwl.lab=4`, and `-d`. The
label is one extra flag and it earns its place: it is how teardown finds his containers without
guessing at names.

`docker network create llwl-net` carries **no `--subnet`**. Docker picks, and finding out what it
picked is Part 2's job.

### Part 2 — find out where they landed

`ip addr` inside each container — or `docker network inspect llwl-net`, which shows the whole
allocation at once. The same on the host's bridge interface. `ping` between the two containers,
and from a container to the host.

He was not told what subnet he would get, so this is where he finds out. That matters: in Part 4 he
has to compare the number he discovered here against a number in a config file, and a comparison is
only a comparison when he had to go and get both sides.

Taught here: an address identifies a machine on a network; a subnet is the range of addresses that
can reach each other directly; the host is on this subnet too, which is *why* a container can reach
a service running on his laptop. A port is named and explained, with the honest note that nothing
is listening yet and lab 5 will change that.

The host being the gateway falls out of the topology for free and is the best thirty seconds of
container networking available.

### Part 3 — the packaging defect

He tries to mount the share with `mount -t nfs -o vers=4`. It fails, and the error is unhelpful —
the image never installed the NFS client. The fix is in the Dockerfile, not in the running container, which is the lesson: a
container is not a machine you log into and repair, it is a thing you rebuild.

Edit, rebuild, re-run. The ritual repeats, and it lands here naturally instead of as drill.

The mount itself is done by hand, with `docker exec`, rather than baked into an entrypoint. It is
therefore lost every time he rebuilds — which is the point, and the cheapest possible way to make
"a container is rebuilt, not repaired" into something he has felt rather than read.

### Part 4 — the subnet defect

Second attempt: `access denied by server while mounting`. The export permits one subnet, his
containers are on another. He has to read both numbers and see that they disagree.

**This is the lab.** Everything before it exists so that this moment has stakes. He fixes the
export, re-exports, mounts, and a filesystem from another machine appears on his.

A short error table belongs here and is the most reusable thing in the lab:

| What you see | What it usually means |
|---|---|
| `Connection refused` | you reached the machine; nothing is serving there |
| `No route to host` | you did not reach the machine at all |
| `access denied by server while mounting` | you reached it, it is serving, it does not permit you |

### Part 5 — one thing to notice

`ls -l` on the mount shows names that are wrong — files owned by `ubuntu`, which is not who owns
them on the server. Two sentences: ownership travels as a number, and the two machines disagree
about what that number means. **Not graded.** It is a forward pointer to lab 5, where a cluster
whose nodes disagree about uid 1000 hands jobs to the wrong person.

This is free: `ubuntu:24.04` already ships a user `ubuntu` at uid 1000, so on Luke's machine the
collision happens on its own with nothing planted. On the harness it shows as a bare `501` instead
— see the gate findings. The README must describe the effect without promising either string.

## What `check.sh` verifies

Deliberately modest, in keeping with a lab whose job is hands-on exposure:

1. The image exists, carries `LABEL llwl.lab=4` (baked into the reference Dockerfile, so it
   survives Luke's edits), and has the NFS client in it.
2. Both containers are running, on the lab's network, and can ping each other.
3. The export is active and permits the containers and nothing wider. Acceptable: the container
   subnet's CIDR, or per-IP entries covering both containers. **Unacceptable, and each must FAIL
   with its own message:** `0.0.0.0/0`, a bare `*`, any CIDR broader than the container subnet, and
   `no_root_squash`. Widening the export is the obvious way to make `access denied` go away, it
   works, and it is the one habit this lab must not teach.
4. The mount is present in both containers, **its filesystem type is `nfs4`**, and the seed file
   is readable through it. The type check is not pedantry: `docker run -v
   /srv/llwl-share:/mnt` would satisfy "the file is readable" without a single packet crossing the
   network, and it is exactly the shortcut a stuck learner finds.

Every probe that touches a mountpoint runs under `timeout`, including the `docker exec` ones. A
hard mount against a dead server blocks in D state and would take the checker with it.

## Safety

- **The export list is the authentication.** `setup.sh` never writes `*` or `0.0.0.0/0`, never
  touches `/etc/exports`, and refuses to plant on a machine that is already an NFS server —
  defined as: `/etc/exports` has any non-comment line, **or** `/etc/exports.d/` holds any drop-in
  this lab's manifest does not claim. A running `nfs-server` with no exports is not a refusal; he
  may have just installed it. `check.sh` fails on any export outside the lab's subnet on every
  invocation, not just in the tier that cares.
- **Luke is never added to the `docker` group.** `sudo docker` throughout.
- **There is no `image` manifest kind, ever.** `docker rmi ubuntu:24.04` would be the most
  destructive line in this repository. Images this lab builds carry `--label llwl.lab=4` and are
  reported, not deleted by name.
- **No `docker ... prune`, in any form, with or without filters.** Prune deletes by absence of a
  reason to keep, which is the exact inverse of every allow-list in this codebase.
- **Teardown** removes containers and networks identified by **`label=llwl.lab=4`** — the primary
  key, because Luke chooses to type the label and names could be anything — falling back to the
  lab's literal names for objects that predate the label. It un-exports only its own drop-in and
  never runs `exportfs -ua`; removes `/srv/llwl-share` and `/srv/llwl-build` under lab 3's
  allow-list discipline; and **never touches the account that owns the share**, because that
  account is Luke and the lab did not create it.
- Every mount probe under `timeout`, as above.

## Harness work this lab requires

1. **An `export` source** — active NFS exports, so a leaked export is visible.
2. **Docker sources** for containers, networks and volumes. **Not images** (see Safety); images the
   lab built are reported by label.
3. Both in `note` mode first, promoted to `fail` only after a sabotage has been seen defeating
   them. That rule is now enforced by the harness on itself.
4. The `mount` source already landed with lab 3 and is inherited.

## Verified on real hardware

Measured on a throwaway OrbStack machine before lab 3, and still current:

| Claim | Result |
|---|---|
| `dockerd` runs inside an OrbStack machine | yes — overlayfs, cgroup v2, `hello-world` OK |
| user-defined bridge, static IPs | yes — container took `172.28.44.11` |
| container reaches the host on the bridge | yes — ping to gateway `172.28.44.1` |
| NFS mount inside a container without `--privileged` | yes — `--cap-add SYS_ADMIN --security-opt apparmor=unconfined` suffices |
| `exportfs` reads `/etc/exports.d/*.exports` | yes — the directory does **not** exist by default and must be created |
| a mismatched uid survives `sec=sys` | yes — nothing idmaps it away |
| `ubuntu:24.04` ships `ubuntu` at uid 1000 | yes — the lab's uid collision is free |
| `root_squash` refuses container root | yes, confirmed from the server side |

## The gate, run

All four unknowns were measured on a throwaway `llwl-dockergate` machine, which was deleted
afterwards. `llwl-test` was not touched.

| Question | Result |
|---|---|
| Does `docker build` work inside an OrbStack machine? | **Yes** — including `apt-get` inside the build |
| Are Docker objects host-global, like loop devices and LVM? | **No — they are confined to their machine** |
| Does `nfs-common` installed via the Dockerfile make the mount work? | **Yes** — mounts, filesystem type `nfs4`, file readable |
| Does a container survive a restart? | Network membership and IP survive; the mount does not |

**Docker objects are per-machine.** A second OrbStack machine saw no bridge, no `172.18` route and
had no daemon. Network namespaces are per-machine even though the kernel is shared, so the
harness can treat containers, networks and volumes as ordinary machine-local state — unlike loop
devices and LVM, which lab 3 discovered are global to the Mac and survive `orb delete`. That was
the assumption most worth checking and it came out the safe way.

**The whole lab flow was run end to end** and behaves as designed: with the wrong export planted,
the mount is refused; after correcting the subnet and re-exporting, it succeeds, reports
`nfs4`, and the seed file reads through it.

### Three findings that change the design

**1. The lab must use NFSv4 — `mount -t nfs -o vers=4`.** Not a preference. Under the default
(v3) the refusal looks like this:

    mount.nfs: rpc.statd is not running but is required for remote locking.
    mount.nfs: Either use '-o nolock' to keep locks local, or start statd.
    mount.nfs: access denied by server while mounting 172.18.0.1:/srv/llwl-share

Two lines of unrelated noise *above* the real error, recommending a fix that has nothing to do with
the problem. A beginner follows that advice, gets a different failure, and learns the wrong lesson.
With `vers=4` there is no portmapper and no `rpc.statd`, and the output is exactly one line:

    mount.nfs: access denied by server while mounting 172.18.0.1:/srv/llwl-share    (exit 32)

**2. Docker's auto-assigned subnet was `172.18.0.0/16`** — a /16, not a /24, with gateway
`172.18.0.1`. The planted wrong export of `10.99.0.0/24` is nowhere near Docker's pools and cannot
collide. The README should expect a /16 when it talks him through reading the number.

**3. uid 1000 does not exist on an OrbStack machine.** The default user is `bennetthunter` at
**uid 501**, mirroring the macOS account. So Part 5 shows different things in different places:

- On **Luke's real Ubuntu box** he is almost certainly uid 1000, and the container's passwd file
  calls 1000 `ubuntu` — he sees a wrong *name*, which is the richer lesson.
- On the **harness** the share is owned by uid 501, which no container account holds, so `ls -l`
  shows a bare `501`.

Both are teachable and the design already requires wording that survives either. Made explicit
here because it is a trap for whoever writes the README: **never promise the string `ubuntu`, and
`check.sh` must never assert a name** — only that the number on the server and the number seen in
the container are the same, which is true in both environments.

## Deliverables asked of Luke

Unchanged in shape: a branch, a PR, `notes/lab4-luke.md` saying what the two failures looked like
and how he told them apart, and `solutions/luke.sh`.

## Calls made after the builder check

A fresh engineer read this document and raised seven questions. Two were Bennett's and he answered
them — the subnet is discovered, the share is owned by Luke. The rest are settled above and
summarised here so they can be overruled on reading.

1. **Who picks the subnet** — Docker does; Luke discovers it. The planted wrong export uses
   `10.99.0.0/24` precisely because Docker will never allocate it.
2. **The Dockerfile** is a tracked reference copied by `setup.sh` to `/srv/llwl-build/Dockerfile`,
   which Luke edits. Keeps setup's create-only promise, makes re-plant restore the defect, and puts
   the lab-to-lab continuity in a file he can diff.
3. **Flags** — the capability pair is given boilerplate with a reason; `--name`, `--network`,
   `--label` and `-d` are his. The mount is a hand-run `docker exec`, lost on rebuild on purpose.
4. **Gaming** — the mount's filesystem type must be `nfs`/`nfs4`, or a bind mount passes tier 4.
   Per-IP exports are acceptable; anything wider than the container subnet is not.
5. **Export activation** — `setup.sh` writes the drop-in but does not activate it or start the
   server, because the no-packages rule means the server may not exist yet. The README has Luke
   install and start it, and his own server then reads the wrong file. This is why his first
   attempt gets `access denied` rather than `Connection refused`.
6. **Firewalls** — `ufw` is inactive by default on Ubuntu, so this is a README troubleshooting
   line rather than a `setup.sh` pre-flight: if the symptom is a timeout or `No route to host`
   instead of `access denied`, something is filtering port 2049. A pre-flight would cost words in
   every run to catch a case most learners never hit.
7. **Object identification** — by label first, name as fallback. See Safety.

## Open questions for the builder

1. **Container and network naming.** Proposed `llwl-node1`, `llwl-node2` and `llwl-net`, chosen
   because they become SLURM nodes in lab 5. The old plan said `llwl-c1`/`llwl-c2`.
2. **Which edits does Luke actually make to the Dockerfile?** Installing the NFS client is defect
   one and must be his. Whether he also sets a user, a uid, or a label is open — each is a small
   teaching opportunity and each costs words.

## Out of scope, deliberately

Compose, registries, DNS, routing, firewalls, NFSv4 ACLs, Kerberos, and every NFS option beyond
what export-and-mount requires. SLURM and Ansible are lab 5.
