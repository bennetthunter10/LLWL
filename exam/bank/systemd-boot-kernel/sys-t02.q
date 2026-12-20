id: sys-t02
topic: systemd-boot-kernel
type: task
scope: new
difficulty: 1
minutes: 5
modes: open,closed,live
links: https://www.freedesktop.org/software/systemd/man/latest/sysctl.d.html | https://man7.org/linux/man-pages/man8/sysctl.8.html
---
This machine has been tuned to use less swap: `vm.swappiness` reads 10 right now. But after every reboot it is back at the kernel's default, and somebody has to type the `sysctl -w vm.swappiness=10` command again by hand. Make it come up as 10 on every boot, and leave the running value at 10. If you create a file for it, use `/etc/sysctl.d/llwl-exam-swappiness.conf`. Do not reboot the machine to test it.
