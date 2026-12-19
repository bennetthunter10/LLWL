id: con-003
topic: containers
type: mc
scope: taught
difficulty: 2
modes: open,closed,live
links: man mount(8) | man nfs(5)
---
Inside a container, `mount -t nfs -o vers=4 10.20.0.5:/srv/share /mnt/share` fails with: mount: bad option; for several filesystems (e.g. nfs, cifs) you might need a /sbin/mount.<type> helper program. The options themselves are valid. What is the real problem?
a) The image has no NFS client tools (mount.nfs); add them to the Dockerfile and rebuild
b) The server's export list does not include the container's address, so the server refused the request
c) A firewall between the container and the server is dropping port 2049 traffic
d) No NFS client supports the vers=4 option, so the option has to be dropped
