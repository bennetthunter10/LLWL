id: core-t02
topic: core-linux
type: task
scope: taught
difficulty: 2
minutes: 8
modes: open,closed,live
links: man proc(5) | man lsof(8) | man systemctl(1)
---
About 32 MiB of the filesystem is in use by something under `/var/lib/llwl-exam/core-t02` that neither `ls` nor `du` can find, and it is not going away by itself. `llwl-exam-holder.service` is the log collector for that directory and must still be running, and still writing there, when you are done. Get the space back.
