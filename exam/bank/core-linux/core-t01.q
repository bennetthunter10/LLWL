id: core-t01
topic: core-linux
type: task
scope: taught
difficulty: 2
minutes: 5
modes: open,closed,live
links: man chmod(1) | man umask(2)
---
Two teammates, `llwl-exam-u1` and `llwl-exam-u2`, share the project directory `/srv/llwl-exam-team`. Both belong to the group `llwl-exam-team`, which owns the directory (mode 770). The trouble: whenever one of them creates a file in there, the other cannot edit it. Fix it for files created from now on, in both directions, without letting anyone outside the team write to the directory. Both accounts use the usual umask of 002, but `sudo -u` forces 022, so set the umask yourself if you test as them.
