id: sys-003
topic: systemd-boot-kernel
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: https://www.freedesktop.org/software/systemd/man/latest/systemctl.html | https://www.freedesktop.org/software/systemd/man/latest/systemd.special.html
---
A headless compute node boots into graphical.target after an image update, and the display manager wastes memory. You want it to boot to multi-user text mode from now on, including after reboots. What do you run?
a) `systemctl set-default multi-user.target`, which repoints default.target for every later boot
b) `systemctl isolate multi-user.target`, which switches the running system to that target right away
c) `systemctl set-default rescue.target`, which boots the text-mode single-user target
d) Set the default runlevel to 3 in /etc/inittab, which is where the boot target is chosen
