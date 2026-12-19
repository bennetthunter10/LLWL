id: core-012
topic: core-linux
type: mc
scope: taught
difficulty: 1
modes: open,closed,live
links: man journalctl(1) | man systemctl(1)
---
After a reboot, `systemctl status myapp.service` shows `failed (Result: exit-code)`. You want the application's own error messages from this boot. Which command do you run?
a) dmesg | grep myapp
b) journalctl -u myapp.service -b
c) systemctl cat myapp.service
d) systemctl list-dependencies myapp.service
