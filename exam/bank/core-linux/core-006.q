id: core-006
topic: core-linux
type: mc
scope: new
difficulty: 3
modes: open,closed,live
links: https://man7.org/linux/man-pages/man5/proc_loadavg.5.html | man ps(1)
---
A 16-core node shows a load average of 40, but `top` shows the CPUs about 95% idle. Users say their home directories feel frozen. What is the most likely explanation?
a) Many processes are blocked in uninterruptible I/O sleep (state D), for example on a stalled NFS mount; Linux counts them in the load
b) The CPUs are being thermally throttled, which makes every task run longer and inflates the load figure
c) Load average is a percentage of total CPU capacity, so a value of 40 means the node is about 40% busy
d) `top` is miscounting, because a load above the core count always means the CPUs are saturated, whatever top says
