id: mon-001
topic: monitoring-backups
type: mc
scope: new
difficulty: 1
modes: open,closed,live
links: https://www.freedesktop.org/software/systemd/man/latest/journalctl.html | man journalctl(1)
---
llwl-api failed overnight. You want only its messages at priority error or worse, starting from yesterday. Which command does that?
a) journalctl -u llwl-api -p err --since yesterday
b) journalctl -u llwl-api -g err --since yesterday
c) journalctl -u llwl-api -p debug --since yesterday
d) journalctl -u llwl-api -p 3 --until yesterday
