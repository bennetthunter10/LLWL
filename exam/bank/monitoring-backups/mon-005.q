id: mon-005
topic: monitoring-backups
type: mc
scope: new
difficulty: 3
modes: open,closed,live
links: https://man7.org/linux/man-pages/man1/rsync.1.html | man rsync(1)
---
A nightly cron job runs `rsync -a --delete /srv/data/ backup01:/backup/data/`. One night /srv/data, an NFS mount, was not mounted, and the empty mount-point directory was synced. What happens to the backup?
a) Everything in /backup/data is deleted, because --delete removes files missing on the sending side
b) Nothing changes, because rsync refuses to sync a source directory that is empty
c) The empty directory is copied over /backup/data, but the old files stay since -a never deletes
d) Only files older than the previous run are removed, because rsync compares modification times first
