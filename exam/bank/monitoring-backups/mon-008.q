id: mon-008
topic: monitoring-backups
type: mc
scope: new
difficulty: 1
modes: open,closed,live
links: man free(1) | https://man7.org/linux/man-pages/man5/proc_meminfo.5.html
---
`free -h` on node05 shows `total 62Gi, used 12Gi, free 1.2Gi, buff/cache 49Gi, available 49Gi`. A user asks whether the node is about to run out of memory. What is the right reading?
a) Yes, because only 1.2 GiB is free and the node will soon start killing jobs
b) No, because most of the cache can be reclaimed, and `available` is the figure to watch
c) Yes, because used plus cache is above 90% of total, which is the usual alarm level
d) No, because swap use is the only reliable sign of memory pressure, and it is zero
