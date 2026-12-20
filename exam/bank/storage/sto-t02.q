id: sto-t02
topic: storage
type: task
scope: new
difficulty: 2
minutes: 8
modes: open,closed,live
links: man lvextend(8) | man resize2fs(8) | https://man7.org/linux/man-pages/man8/lvextend.8.html
---
The volume mounted at `/mnt/llwl-exam-data` is full: any write to it fails, and the log of `llwl-exam-ingest.service` says so every few seconds. The volume is a logical volume, `data`, in the volume group `llwlexamvg`. Give the volume room: afterwards a file of 8 MB has to fit on it. The ingest service keeps a file open on the volume and must not be stopped or restarted, so the volume must stay mounted the whole time. Leave the filler file on it (`/mnt/llwl-exam-data/filler.bin`) as it is.
