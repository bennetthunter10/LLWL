id: mon-007
topic: monitoring-backups
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: https://sre.google/sre-book/monitoring-distributed-systems/ | man systemd.timer(5)
---
Which of these alerts is the best candidate for paging someone at 3 a.m. on a login node?
a) CPU above 90% for 5 minutes on one login node
b) Memory use above 80% on one login node
c) One of two redundant SSH daemons restarted once in the last hour
d) An outside test SSH login failing for 5 minutes in a row
