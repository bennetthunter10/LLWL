# Lab 4 — Two Machines That Can Reach Each Other: Containers, Addresses, and a Filesystem From Somewhere Else

**Skills:** `docker build`, `docker run`, `docker exec`, `docker network inspect`, `ip addr`, `ping`,
`exportfs`, `mount -t nfs`, reading a refusal

## The situation

Everything in the first three labs happened inside one machine. This is the first lab where two
machines have to find each other, and the first time that "it can't reach it" is a sentence that
means something.

The build team needs somewhere to put nightly artefacts that every machine can see. You are
standing up two build nodes and a share for them. The nodes are **containers**: the cheapest way to
have a second and a third machine on one laptop. The share is a directory on your own machine,
offered over the network by **NFS**, which is how a filesystem on one machine appears on another.
Nothing is talking to anything yet. By the end, two machines you built are reading a file that
lives on a third.

Bennett is on Discord for this one, before and during. This README names the concepts and gives you
the commands, and the depth is a conversation. When a word here is new, ask. That is the intended
way to use it.

What breaks, in order:

1. **The image has no NFS client**, so the first mount fails before anything leaves the container.
2. **The share is offered to the wrong subnet**, so the second mount is refused by the server.

The second one is the lab. Everything before it exists so that when it happens, you know where to
look and what you are comparing.

## Before you start

**Install the tools first:**

```bash
sudo apt install docker.io nfs-kernel-server
sudo systemctl enable --now docker
```

Then plant the lab and make the NFS server read what was planted:

```bash
cd exercises/lab4
sudo ./setup.sh
sudo systemctl enable --now nfs-server
sudo exportfs -r
sudo exportfs -s
```

`exportfs -s` prints what the server is offering right now. It should list `/srv/llwl-share` and
one subnet. Note what it says; you will be comparing it against something in Part 4.

`exportfs -r` is the line people skip, and it is worth a moment. **When you change a daemon's
configuration, the daemon does not know until you tell it.** The server was already running when
`setup.sh` wrote its export, so it had never read it, and without `-r` your first mount would fail
for a reason that has nothing to do with this lab. "I changed the config, now make the daemon read
it" is a reflex worth having, and you will need it again in Part 4.

- **Take a Timeshift snapshot first**, the first time. `setup.sh` only creates new files and never
  touches anything that already existed, and `sudo ./teardown.sh` removes all of it. But this lab
  installs a daemon that offers files to the network and a second one that runs containers as root,
  and a snapshot is two minutes against an evening.
- Work as **yourself**, and `sudo` only the command that needs it. `./check.sh` is run as yourself
  too, and asks for your password once.
- **`setup.sh` puts the defects back.** Unlike lab 3, re-running it resets the Dockerfile you
  edited and the export you fixed, because those are the places the defects live. It does not touch
  containers, networks or images you built. To start from the bare machine, run
  `sudo ./teardown.sh` first.

### Why `sudo docker`, and never the `docker` group

Every Docker command in this course starts with `sudo`. Docker's own install notes will tell you to
add yourself to the `docker` group so you can leave the `sudo` off, and you should not: group
membership is passwordless root, because `docker run -v /:/host ubuntu` hands you the whole
filesystem of the machine, writable, with no password asked. This repo has refused shortcuts like
that since lab 2, and it will not start allowing them now.

## Where things live

| Path | What it is |
|---|---|
| `/srv/llwl-share/` | the directory to be shared. Owned by you, with a `seed.txt` inside |
| `/srv/llwl-build/Dockerfile` | the recipe for the nodes' image. You edit this copy |
| `/etc/exports.d/llwl-share.exports` | what the NFS server offers, and to whom |

The names are fixed: `llwl-node:lab4` for the image, `llwl-net` for the network, `llwl-node1` and
`llwl-node2` for the containers. The reason is the same as for lab 2's usernames: `teardown.sh` has
to know exactly what it is allowed to take apart.

## Part 1 — build the nodes

Read the Dockerfile before you change anything:

```bash
cat /srv/llwl-build/Dockerfile
```

The comments at the top say what an image is and what a container is. Be able to say the
difference. An **image** is the frozen result of a recipe: software in a filesystem, nothing running.
A **container** is an image started: one live process using that filesystem. You can start many
containers from one image, and throwing a container away never changes the image.

Build it, and give the result the name the lab expects:

```bash
cd /srv/llwl-build
sudo docker build -t llwl-node:lab4 .
```

Then create the network the nodes will live on. This command carries no options, and that is
deliberate:

```bash
sudo docker network create llwl-net
```

You did not choose an address range for it. Docker did. Finding out what it chose is Part 2.

Now start two containers:

```bash
sudo docker run -d --name llwl-node1 --network llwl-net --label llwl.lab=4 \
    --cap-add SYS_ADMIN --security-opt apparmor=unconfined llwl-node:lab4
```

and the same again with `llwl-node2`.

You type the first four flags, and you should be able to say what each one does: `-d` runs the
container in the background, `--name` is what you will call it, `--network` is where it lives, and
`--label` is a tag Docker attaches to it. The label is how `teardown.sh` finds your containers
without guessing at names.

The last two flags are boilerplate, and they have a reason. Mounting a filesystem is a privileged
operation, and a container is not allowed to do it by default. We grant it the one capability that
allows it, `SYS_ADMIN`, rather than reaching for `--privileged`, which hands over everything.
(`apparmor=unconfined` is Ubuntu's extra layer saying yes to the same thing.)

Check that both are up:

```bash
sudo docker ps
```

**Verify:** `./check.sh 2`, from `exercises/lab4`. Check 1 stays red for now, and that is expected:
it is asking whether the image can mount NFS, and it cannot yet. Part 3 is where that goes green.

## Part 2 — find out where they landed

Two containers on a network. Where are they?

```bash
sudo docker network inspect llwl-net
```

Look for `Subnet` and `Gateway`, and under `Containers` the address each of your two got. Then look
from inside one of them:

```bash
sudo docker exec llwl-node1 ip addr
```

and from the host, where the network shows up as a bridge interface named `br-` followed by hex:

```bash
ip addr
```

That prints a lot. Find the `br-` interface and look at its address: it is the gateway from
`docker network inspect`. (`docker0` is Docker's own default network, which you are not using, and
each `veth` is one end of a cable to a container. Ignore both.)

Write down three numbers: the subnet, and the two containers' addresses. You will compare against
them in Part 4, and that comparison is the whole lab.

A few words, named honestly and not taught from scratch:

- An **IP address** identifies a machine on a network, like `172.18.0.2`.
- A **subnet** is a range of addresses that can reach each other directly. It is written as an
  address and a length, like `172.18.0.0/16`. The `/16` says the first sixteen bits, which is the
  first two numbers, are fixed: everything that begins `172.18.` is on this subnet. A `/24` would fix
  three numbers instead. You will probably get a `/16`, and that is unremarkable.
- The **gateway** is the host's own address on that network. Your machine is on the subnet too,
  which is *why* a container can reach something running on it.
- A **port** is a number that says which service on a machine you want, so one address can offer
  many things at once. NFS uses port 2049. In this lab a port is a concept: nothing of yours is
  listening on one. `ss -tlnp` lists what is listening on this machine: the NFS server you just
  started is on 2049, and nothing of your own is. Lab 5 changes that.

Now try reaching things:

```bash
sudo docker exec llwl-node1 ping -c 2 <the other container's address>
sudo docker exec llwl-node1 ping -c 2 <the gateway>
```

`ping` asks "is anybody there?" and waits for an answer. Both should answer. Be able to say why the
second one does: the host is on this network.

**Worth reading:** `man ip-address`, `man ping`, `sudo docker network inspect --help`.

**Verify:** `./check.sh 2`

## Part 3 — the first mount fails

The share is on the host, at `/srv/llwl-share`, and the host's address on your network is the
gateway you just found. Make a place to mount it inside `llwl-node1`, and try. Every mount in this
lab uses `-o vers=4`, which asks for version 4 of the NFS protocol:

```bash
sudo docker exec llwl-node1 mkdir -p /mnt/share
sudo docker exec llwl-node1 mount -t nfs -o vers=4 <the gateway>:/srv/llwl-share /mnt/share
```

It fails:

```
mount: /mnt/share: bad option; for several filesystems (e.g. nfs, cifs) you might need a /sbin/mount.<type> helper program.
       dmesg(1) may have more information after failed mount system call.
```

It says **bad option**, which sends you to the flags you typed. Do not go there. The flags are fine.
Read the *second* clause of the first line: `you might need a /sbin/mount.<type> helper program`.
For `-t nfs`, `mount` hands the real work to a program called `mount.nfs`, and the image you built
does not contain it.

This is a different kind of failure from the three you will meet next. Nothing was sent anywhere
and no server refused anything: `mount` looked for a tool on the client, did not find it, and
stopped. It happened before a single packet.

The fix is in the Dockerfile, not in the container. **A container is not a machine you log into
and repair; it is a thing you rebuild.** Whatever you install inside a running one is gone the next
time it is recreated, and the next person who builds from the Dockerfile gets nothing.

Which package provides `mount.nfs`? Your host has the same file, so ask the host which package owns
it (`man dpkg`, the `-S` option). One trap: the error says `/sbin/`, but on modern Ubuntu `/sbin` is
a link to `/usr/sbin`, and `dpkg` records the real path. Searching for `/sbin/mount.nfs` finds
nothing; `/usr/sbin/mount.nfs`, or just `mount.nfs`, does. Add that package to the `apt-get install` line in
`/srv/llwl-build/Dockerfile`, then rebuild:

```bash
cd /srv/llwl-build
sudo docker build -t llwl-node:lab4 .
```

A running container does not notice that its image has been rebuilt; it keeps the filesystem it
started with. So remove the two containers and run them again, with the same `docker run` commands
as Part 1:

```bash
sudo docker rm -f llwl-node1 llwl-node2
sudo docker run -d --name llwl-node1 --network llwl-net --label llwl.lab=4 \
    --cap-add SYS_ADMIN --security-opt apparmor=unconfined llwl-node:lab4
sudo docker run -d --name llwl-node2 --network llwl-net --label llwl.lab=4 \
    --cap-add SYS_ADMIN --security-opt apparmor=unconfined llwl-node:lab4
```

The network is still there, so you do not create it again. The directory you made inside the old
container is gone with it, which is the point: that is what rebuilding feels like. Make the mount
point and try the mount again. Now it fails differently.

**Verify:** `./check.sh 1`, from `exercises/lab4`. The other checks stay red until Part 4.

## Part 4 — access denied

```
mount.nfs: access denied by server while mounting 172.18.0.1:/srv/llwl-share
```

Your address may differ. This is not the failure from Part 3. It came from a server: your request
crossed the network, a machine answered, and it said no. Before doing anything, read which kind of
failure you have. This table is the most reusable thing in the lab:

| What you see | What it usually means |
|---|---|
| `Connection refused` | you reached the machine; nothing is serving there |
| `No route to host` | you did not reach the machine at all |
| `access denied by server while mounting` | you reached it, it is serving, it does not permit you |

You have the third row. The server is running and reachable. It does not permit *you*, and who it
permits is written in a file:

```bash
cat /etc/exports.d/llwl-share.exports
```

Compare the subnet in that file against the one you wrote down in Part 2. They disagree. That is the
defect.

Fix it by **replacing** the subnet, not by adding a second line beside it. A stale line left behind
still offers your files to a network that has nothing to do with you, and `check.sh` fails it.
Replace it with your containers' subnet and nothing wider. The tempting fix is `*` or `0.0.0.0/0`,
which makes the error vanish by offering your files to everyone who can reach you, and `check.sh`
fails that too. The export list is the only thing deciding who may mount your share. It is the lock.

Then make the server read it, and confirm:

```bash
sudo exportfs -r
sudo exportfs -s
```

Same reflex as at the start. Mount again in `llwl-node1`. Then do the same in `llwl-node2`, which
has never had a mount point, so it needs the `mkdir` as well. Then read the seed:

```bash
sudo docker exec llwl-node1 cat /mnt/share/seed.txt
```

A filesystem from another machine is now on yours. Confirm that it is really the network doing it:
`mount` run inside the container lists the type of every mount, and this one should say `nfs4`.
A `-v` bind mount would let you read the same file with no network in it anywhere, and `check.sh`
asks for the type to tell the two apart.

**If the symptom is a timeout or `No route to host` rather than `access denied`,** something is
filtering port 2049 between the container and the host. `ufw` is inactive by default on Ubuntu, so
this is unlikely, but `sudo ufw status` is the first place to look.

**Worth reading:** `man exports` (the client list), `man exportfs`, `man mount.nfs`.

**Verify:** `./check.sh 3`, then `./check.sh 4`, then `./check.sh` for all four.

## Part 5 — one thing to notice

Not graded. Look at who owns the file through the mount, and on the host:

```bash
sudo docker exec llwl-node1 ls -l /mnt/share
ls -l /srv/llwl-share
```

On the host the file is yours. In the container the owner is whoever holds that *number* in the
container's `/etc/passwd`: a different name, or just the bare number if nobody does. Ownership
crosses the network as a number, and the two machines disagree about what the number means.

Keep this in mind. In lab 5, a cluster whose nodes disagree about uid 1000 hands jobs to the wrong
person.

## Deliverables

Once `./check.sh` is all green:

1. **`solutions/luke.sh`** — your fix as a script that can be re-run from scratch. Prove it:

   ```bash
   sudo ./teardown.sh && sudo ./setup.sh
   sudo ./solutions/luke.sh
   ./check.sh                   # all green, from nothing, in one shot
   ```

   `teardown.sh` never removes images, so the one you built is still there; the script should
   still build it, because the Dockerfile was reset.

2. **`../../notes/lab4-luke.md`** — in your own words:

   - What the first failure said, which part of it pointed the wrong way, and how you knew where to
     look instead.
   - What the second failure said, and how you told it from the first.
   - The subnet Docker gave you, the one in the export, and how you found each.
   - Why widening the export to `*` would have worked, and why you did not.
   - What each row of the error table means, and what you would check first for each.
   - What an image is, what a container is, and why you rebuilt rather than repaired.
   - What you noticed in Part 5.

3. Read `solutions/bennett.sh` afterwards and argue with it.

Then commit, push, and open the PR — see `../README.md` for the flow.

## What's next

Lab 5 is a SLURM cluster across your local machine and these two containers, managed with Ansible
playbooks. The containers you just built become the nodes. The share you just mounted becomes the
cluster's shared filesystem. And the thing you merely noticed in Part 5, two machines disagreeing
about what a uid means, becomes the thing that bites. It is also where a port stops being a
concept: something will be listening.

## When you're finished

```bash
sudo ./teardown.sh
```

That removes the containers and the network, the export, the share directory and the build
directory, and leaves your own account alone. It reports any image it finds and **never removes
one**, so that part is yours:

```bash
sudo docker rmi llwl-node:lab4
```

Every rebuild leaves the previous image behind with no name, and `teardown.sh` lists those by ID
instead. `sudo docker rmi <id>` removes one, using the ID it printed.

Nothing is exported any more, but the NFS server you started for this lab is still running on your
machine, listening on 2049 and offering nothing. `teardown.sh` does not stop it, because it did not
install it. If you want the machine fully back, run `sudo systemctl disable --now nfs-server`, and
optionally `sudo apt remove --purge nfs-kernel-server docker.io`.

Or leave the lab planted and break it on purpose — `sudo ./setup.sh` puts the defects back.
