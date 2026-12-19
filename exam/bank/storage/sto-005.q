id: sto-005
topic: storage
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: man fstab(5) | man blkid(8)
---
A node has several data disks. After one is replaced, /srv/data is mounted from the wrong disk, because /etc/fstab names the device as /dev/sdb1. What should the entry identify the filesystem by instead?
a) the /dev/sdX name currently shown by lsblk, rechecked after every reboot
b) the major and minor numbers listed in /proc/partitions
c) its mount point alone, since mount can find the disk from /srv/data
d) its UUID, as shown by blkid
