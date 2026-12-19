id: sys-009
topic: systemd-boot-kernel
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: man dmesg(1) | https://www.freedesktop.org/software/systemd/man/latest/journalctl.html
---
At 03:10 a node rebooted by itself. At 09:00 `dmesg | grep -i "out of memory"` prints nothing, but you suspect an OOM kill. This node keeps a persistent journal. What is the best next step?
a) Run `dmesg -c` to read the buffer once more, because the first read may have consumed the messages in it
b) Run `journalctl -k -b -1 | grep -i "out of memory"` to read the kernel messages of the previous boot
c) Run `journalctl -u kernel`, since the kernel logs under a unit of that name
d) Read /proc/kmsg, which keeps the kernel's ring buffer across reboots
