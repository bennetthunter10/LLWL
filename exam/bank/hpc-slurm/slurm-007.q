id: slurm-007
topic: hpc-slurm
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: https://slurm.schedmd.com/priority_multifactor.html | man sprio(1)
---
alice's jobs have been PENDING with the reason `Priority` all week, while bob's jobs, submitted later, keep starting first. alice's account has used far more cluster time this month than its share. What best explains this?
a) Her account has used up its allotment, so Slurm holds her jobs in the queue until the allocation resets
b) The fair-share factor lowers the priority of jobs from accounts that have used more than their share
c) Slurm starts jobs strictly in submission order, so bob must have submitted before alice did
d) Her munge credential has expired, so her jobs can be queued but are never allowed to start
