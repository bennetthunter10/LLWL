id: core-010
topic: core-linux
type: mc
scope: taught
difficulty: 2
modes: open,closed,live
links: man find(1) | man chmod(1)
---
A security review asks for every regular file under /usr/bin that has the setuid bit set, whatever its other permission bits. Which command lists them?
a) find /usr/bin -type f -perm 4000
b) find /usr/bin -type f -user root -perm 755
c) find /usr/bin -type s
d) find /usr/bin -type f -perm -4000
