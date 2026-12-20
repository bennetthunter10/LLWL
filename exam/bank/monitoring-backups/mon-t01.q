id: mon-t01
topic: monitoring-backups
type: task
scope: taught
difficulty: 2
minutes: 7
modes: open,closed,live
links: https://www.freedesktop.org/software/systemd/man/latest/journalctl.html | man journalctl(1) | man systemd.exec(5)
---
The overnight report job, `llwl-exam-report.service`, has stopped producing its report. Starting it by hand just returns an error, and `systemctl status` shows it exited with status 1. The job runs as the account `llwl-exam-reporter` and is meant to write `/var/lib/llwl-exam/mon-t01/out/report.txt`. Find out why it fails and fix that, so that starting the unit runs the real job to success and writes a fresh report from the real data. The job itself, and the data it reads, are fine; leave them alone.
