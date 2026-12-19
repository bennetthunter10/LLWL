id: mon-006
topic: monitoring-backups
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: man crontab(5) | man cron(8)
---
A backup script works when alice runs it in her shell, but the same command in her crontab fails with `restic: command not found`. restic is installed in /opt/restic/bin, which her ~/.bashrc adds to PATH. What is the likely cause?
a) cron runs every job as root, and root does not have restic installed on this machine
b) cron only runs scripts that are listed by absolute path in a file under /etc/cron.d
c) cron gives jobs a minimal environment, not her login profile, so use full paths or set PATH
d) restic cannot run without a terminal attached to it, and cron jobs never have one
