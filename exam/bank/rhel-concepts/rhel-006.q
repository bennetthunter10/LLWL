id: rhel-006
topic: rhel-concepts
type: mc
scope: new
difficulty: 1
modes: open,closed,live
links: man firewall-cmd(1) | https://firewalld.org/documentation/man-pages/firewall-cmd.html
---
An admin runs `firewall-cmd --add-service=https` on a RHEL 9 server, tests that clients can connect, and goes home. After the next reboot HTTPS is blocked again. Why?
a) Without `--permanent` the rule went only into the runtime configuration, which is lost on restart
b) A rule added with `--add-service` expires after one hour unless a port number is given as well
c) The service name opens nothing by itself, so `--add-port=443/tcp` was also needed for it to persist
d) Rules in the default zone are removed at boot, and only rules in custom zones are kept
