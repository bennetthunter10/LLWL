id: sto-004
topic: storage
type: mc
scope: taught
difficulty: 2
modes: open,closed,live
links: man fstab(5) | man systemd.mount(5)
---
You added `UUID=... /srv/scratch ext4 defaults 0 2` to /etc/fstab for a secondary data disk. The disk is later removed for repair and the server now boots into emergency mode. Which option would have let it boot without the disk, yet still mount the disk automatically whenever it is present?
a) noauto
b) nofail
c) noatime
d) ro
