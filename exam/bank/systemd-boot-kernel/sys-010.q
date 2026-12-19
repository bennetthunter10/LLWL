id: sys-010
topic: systemd-boot-kernel
type: mc
scope: new
difficulty: 3
modes: open,closed,live
links: https://www.freedesktop.org/software/systemd/man/latest/systemd.resource-control.html | man cgroups(7)
---
A shared service on a node sometimes balloons past 4 GB. You want the kernel to slow it down and reclaim its memory first, with the OOM killer only as a last resort. Which setting in its unit is the main control for that?
a) MemoryMax=4G: a hard limit; the OOM killer acts inside the unit if usage cannot be held below it
b) MemorySwapMax=4G: a cap on how much swap the unit may use
c) OOMScoreAdjust=-500: makes the OOM killer less likely to pick the service, and does not throttle it
d) MemoryHigh=4G: a throttling limit; above it the service is slowed and its memory is reclaimed
