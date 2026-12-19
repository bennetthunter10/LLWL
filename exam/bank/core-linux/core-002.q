id: core-002
topic: core-linux
type: mc
scope: taught
difficulty: 2
modes: open,closed,live
links: man unlink(2) | man chmod(1)
---
alice owns /srv/drop/notes.txt, mode 0600. The directory /srv/drop is owned by root:root with mode 0755. alice runs `rm /srv/drop/notes.txt`. What happens?
a) It succeeds, because alice owns the file and can do what she likes with it
b) It succeeds only after she sets the sticky bit on /srv/drop
c) It fails, because removing a file needs execute permission on the file itself, and 0600 has none
d) It fails: removing a name needs write permission on the directory, which only root has
