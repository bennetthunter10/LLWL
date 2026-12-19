id: sto-003
topic: storage
type: mc
scope: taught
difficulty: 1
modes: open,closed,live
links: man lvextend(8) | man lvm(8)
---
The volume group vg0 has free extents, and the logical volume /dev/vg0/data (ext4, mounted at /srv/data) is nearly full. Which single command grows it by 10 GiB, filesystem included, while it stays mounted?
a) vgextend vg0 /dev/vg0/data
b) pvresize /dev/vg0/data
c) resize2fs /dev/vg0/data
d) lvextend --resizefs --size +10G /dev/vg0/data
