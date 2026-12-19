id: net-012
topic: networking
type: mc
scope: taught
difficulty: 2
modes: open,closed,live
links: man exports(5) | man exportfs(8)
---
/etc/exports on nfs01 has `/srv/share 10.20.0.0/24(rw)`. Nodes in a new rack, 10.20.8.0/24, fail with "access denied by server". What is the narrowest correct change?
a) Change the client list to `*`, because that lets any host mount it, then run `exportfs -ra` to apply it
b) Add `10.20.8.0/24(rw)` to the export line, because that subnet is not listed, then run `exportfs -ra`
c) Open the directory with `chmod 777 /srv/share`, because the denial is about directory permissions
d) Install the NFS client package on the new nodes, because mount cannot reach the server without it
