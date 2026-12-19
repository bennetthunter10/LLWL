id: mon-003
topic: monitoring-backups
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: man logrotate(8) | https://man7.org/linux/man-pages/man2/rename.2.html
---
logrotate renames /var/log/app/app.log to app.log.1 each night, but the daemon never reopens its log and cannot be told to. By morning app.log is empty while app.log.1 keeps growing. What fixes it?
a) Add `create 0644 app app`, so logrotate makes a fresh app.log that the daemon will then start to use
b) Add `copytruncate`, which copies the log, then truncates it in place and may lose a few lines
c) Add `delaycompress`, which gives the daemon a full day to notice that its log file was renamed
d) Add `missingok`, so logrotate stops complaining when the file the daemon writes to moves away
