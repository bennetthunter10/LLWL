id: sto-002
topic: storage
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: man df(1) | man inode(7)
---
Applications writing to /var/spool report "No space left on device", yet `df -h /var/spool` shows only 40% used. Which command should you run next?
a) df -i /var/spool
b) lsblk -f
c) du -sh /var/spool
d) free -h
