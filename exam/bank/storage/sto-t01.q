id: sto-t01
topic: storage
type: task
scope: taught
difficulty: 1
minutes: 5
modes: open,closed,live
links: man fstab(5) | man systemd.mount(5) | https://www.freedesktop.org/software/systemd/man/latest/systemd.mount.html
---
An archive disk was added to this server's `/etc/fstab` last week, to be mounted at `/mnt/llwl-exam-archive`. The disk itself has not been installed yet. Whoever reviewed the file says that if the machine rebooted now it would stop in emergency mode and wait for someone at the console. Change the entry so that a reboot with the disk missing carries on to a normal boot. The entry has to stay: the same disk, the same mount point, and the disk still has to be mounted at boot once it is installed. Do not reboot the machine to test it.
