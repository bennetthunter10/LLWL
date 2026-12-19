id: con-004
topic: containers
type: mc
scope: taught
difficulty: 2
modes: open,closed,live
links: man exports(5) | man exportfs(8)
---
From a container, `mount -t nfs 10.20.0.5:/srv/share /mnt/share` fails with: mount.nfs: access denied by server while mounting 10.20.0.5:/srv/share. What does this message tell you?
a) The server cannot be reached at all; check routing and firewalls between the container and 10.20.0.5
b) Nothing is listening on the NFS port, so the NFS server needs to be started
c) The server answered, but its export rules do not permit this client; compare the client list with its address
d) The image lacks the NFS client program, so mount cannot speak to the server at all
