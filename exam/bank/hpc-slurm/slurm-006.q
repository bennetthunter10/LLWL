id: slurm-006
topic: hpc-slurm
type: mc
scope: new
difficulty: 1
modes: open,closed,live
links: man sacct(1) | man sstat(1) | man squeue(1)
---
On a cluster that keeps accounting records, alice asks for the final state and exit code of job 4821, which finished two days ago. Which command shows that?
a) `squeue -j 4821`, which lists finished jobs as well as queued ones
b) `sstat -j 4821`, which reports the final state of any job
c) `sacct -j 4821`, which reads the accounting records of finished jobs
d) `scontrol show job 4821`, which keeps a permanent record of every job
