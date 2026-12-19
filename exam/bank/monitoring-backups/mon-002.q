id: mon-002
topic: monitoring-backups
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: https://www.freedesktop.org/software/systemd/man/latest/journald.conf.html | man journalctl(1)
---
After an overnight crash and reboot, `journalctl --list-boots` on node01 shows only the current boot. /var/log/journal does not exist and journald.conf has `Storage=auto`. How do you keep logs across reboots?
a) Raise `SystemMaxUse=`, because journald deletes the previous boot's logs once they pass the size limit
b) Set `ForwardToSyslog=yes`, which makes journald also save its own journal on disk
c) Create /var/log/journal, or set `Storage=persistent`, and restart systemd-journald
d) Run `journalctl --vacuum-time=1y` once, which tells journald to keep a year of logs from then on
