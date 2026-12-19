id: hw-003
topic: hardware
type: mc
scope: new
difficulty: 1
modes: open,closed,live
links: https://docs.nvidia.com/deploy/xid-errors/introduction.html | https://docs.nvidia.com/deploy/xid-errors/working-with-xid-errors.html
---
On gpu-node03, `dmesg` shows lines beginning `NVRM: Xid (PCI:0000:3b:00): ...`. What are they?
a) Errors from the X11 display server, because the prefix X refers to the X Window System
b) Warnings from smartd saying that one of the node's disks is failing its health checks
c) Job-step identifiers that slurmd writes into the kernel log whenever it launches work
d) Error reports from the NVIDIA driver in the kernel log, to be looked up in NVIDIA's docs
