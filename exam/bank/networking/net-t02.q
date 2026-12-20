id: net-t02
topic: networking
type: task
scope: taught
difficulty: 2
minutes: 7
modes: open,closed,live
links: man exports(5) | man exportfs(8) | man mount.nfs(8)
---
This machine shares the directory `/srv/llwl-exam-share` over NFS, and the NFS server is running. Mounting it from this same machine, with `sudo mount -t nfs -o vers=4 127.0.0.1:/srv/llwl-exam-share /mnt/llwl-exam-nfs`, is refused with "access denied by server". Make that mount work, and keep the share as narrow as it is now: only this machine needs it, and reading is all that is needed. The fix has to survive the NFS server being restarted.
