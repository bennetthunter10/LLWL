id: sys-001
topic: systemd-boot-kernel
type: mc
scope: taught
difficulty: 1
modes: open,closed,live
links: https://www.freedesktop.org/software/systemd/man/latest/systemctl.html | man systemd.unit(5)
---
`systemctl is-enabled llwl-collector` prints `static`, and `systemctl enable llwl-collector` achieves nothing. What does `static` tell you about the unit?
a) It is masked, so a link to /dev/null stops anything from starting it
b) It has no [Install] section, so it cannot be enabled and something else must start it
c) It is enabled for this boot only, and its links are removed at the next reboot
d) It is disabled but has an [Install] section, and a daemon-reload will let enable work
