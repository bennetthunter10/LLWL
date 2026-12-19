id: sys-007
topic: systemd-boot-kernel
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: https://www.freedesktop.org/software/systemd/man/latest/sysctl.d.html | https://man7.org/linux/man-pages/man8/sysctl.8.html
---
On a node acting as a router you run `sysctl -w net.ipv4.ip_forward=1`, and forwarding works. After the next reboot it is off again. What explains this, and what is the fix?
a) `sysctl -w` changes only the running kernel; put the setting in a .conf file under /etc/sysctl.d/ to apply it at boot
b) `sysctl -w` saves to /etc/sysctl.d/ by itself, but a kernel package update reset that file, so pin the package
c) ip_forward is a boot-only parameter, so it can only be set with net.ipv4.ip_forward=1 on the kernel command line
d) `sysctl -w` is persistent by design, so another service is resetting the value at boot, and you must find it
