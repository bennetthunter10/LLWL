id: mon-004
topic: monitoring-backups
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: https://man7.org/linux/man-pages/man1/rsync.1.html | man rsync(1)
---
Last week you ran `rsync -a /srv/data/ backup01:/backup/data/` and it worked. Today a colleague runs `rsync -a /srv/data backup01:/backup/data/` and the files land in /backup/data/data/. Why?
a) Without `-v`, rsync cannot tell which of the two directories is meant to receive the copied files
b) A trailing slash on the destination path makes rsync create a new directory of that name below it
c) The `-a` flag copies the parent directory name only when the source path is absolute, as it is here
d) A trailing slash on the source means the contents; without it rsync copies the directory itself
