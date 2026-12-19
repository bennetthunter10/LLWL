id: sys-005
topic: systemd-boot-kernel
type: mc
scope: taught
difficulty: 2
modes: open,closed,live
links: https://www.freedesktop.org/software/systemd/man/latest/systemctl.html | man systemctl(1)
---
You edit ExecStart= in /etc/systemd/system/llwl-api.service and run `systemctl restart llwl-api`. systemd warns that the unit file changed on disk, and `ps` still shows the old command line. What fixes this?
a) `systemctl reload llwl-api`, which re-reads the unit file and the service's own configuration
b) `systemctl daemon-reload`, then `systemctl restart llwl-api` so the new definition is used
c) `systemctl reset-failed llwl-api`, then restart it again to clear the cached command line
d) Reboot the node, because systemd reads unit files only once, at boot
