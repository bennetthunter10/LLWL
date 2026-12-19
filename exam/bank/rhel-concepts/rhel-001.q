id: rhel-001
topic: rhel-concepts
type: mc
scope: new
difficulty: 1
modes: open,closed,live
links: man ausearch(8) | https://wiki.centos.org/HowTos/SELinux
---
On a RHEL 9 web server, /srv/web/index.html has mode 644 and the right owner, yet the web server gets "Permission denied" reading it. `getenforce` prints `Enforcing`. What do you check first?
a) The SELinux denial in the audit log (`ausearch -m AVC -ts recent`) and the file's label (`ls -Z`)
b) The mode bits once more, then `chmod -R 777` on the directory in case 644 is too strict
c) The state of firewalld, since a firewall rule can stop a local process from reading a file
d) Whether the web server's user is in the `wheel` group, which lets it read files outside its own home
