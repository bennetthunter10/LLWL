id: slurm-008
topic: hpc-slurm
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: man squeue(1) | man sinfo(1)
---
alice submitted `sbatch --nodelist=gpu-node03 job.sh`. An hour later the job is PENDING with the reason `ReqNodeNotAvail, UnavailableNodes:gpu-node03`. What does this mean?
a) alice asked for more resources than gpu-node03 can offer, so the job waits for a larger node
b) Higher-priority jobs are ahead of it in the partition, so it waits for them to start
c) alice's account is not allowed to use gpu-node03, so the job waits while Slurm checks her limits
d) gpu-node03, which the job requires, is down, drained or not responding and needs an admin
