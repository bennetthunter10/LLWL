id: slurm-003
topic: hpc-slurm
type: mc
scope: new
difficulty: 1
modes: open,closed,live
links: man sinfo(1) | https://slurm.schedmd.com/sinfo.html
---
`sinfo` lists node03 as `alloc`, node04 as `mix` and node05 as `idle`. What does `mix` on node04 mean?
a) All of its CPUs are in use, and the jobs on it belong to more than one user
b) It is partly drained: running jobs may finish, but no new job may start there
c) It belongs to more than one partition, so sinfo shows a combined state
d) Some of its CPUs are allocated to jobs while the others are still idle
