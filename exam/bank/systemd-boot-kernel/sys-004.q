id: sys-004
topic: systemd-boot-kernel
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: https://www.freedesktop.org/software/systemd/man/latest/systemd.special.html | man systemd.special(7)
---
After a failed filesystem check, a node drops into emergency mode. In the shell, `findmnt /var` prints nothing, although /etc/fstab lists /var as a separate filesystem. How does emergency mode differ from rescue mode?
a) It is rescue mode plus networking: every fstab filesystem is mounted read-only and basic services are running
b) It mounts every fstab filesystem read-write but starts no services, so you can fix fstab and type `exit`
c) It pulls in no other mounts or services, just a shell; rescue mode mounts all filesystems and starts basic services
d) It is the same target as rescue mode, reached by a different keyword on the kernel command line
