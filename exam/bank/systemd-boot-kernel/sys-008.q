id: sys-008
topic: systemd-boot-kernel
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: man modprobe(8) | man insmod(8) | man lsmod(8)
---
You build an out-of-tree driver. `insmod ./foo.ko` fails with "Unknown symbol in module", yet once the module is installed under /lib/modules and `depmod -a` has run, `modprobe foo` loads it. Why does modprobe succeed?
a) modprobe skips the symbol check that insmod enforces, so it can load a module built for another kernel
b) modprobe loads its own copy from the initramfs, where all the symbols are already resolved
c) modprobe uses depmod's dependency data to load what foo needs first; insmod loads only the one file
d) insmod accepts only modules signed by the distribution, while modprobe accepts any module
