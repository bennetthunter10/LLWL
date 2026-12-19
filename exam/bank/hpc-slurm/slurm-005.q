id: slurm-005
topic: hpc-slurm
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: man sinfo(1) | https://slurm.schedmd.com/sinfo.html
---
`sinfo` shows gpu-node03 in the state `down*`. What is the best first reading of that?
a) slurmctld cannot reach slurmd on the node, so check that the node, slurmd and munge are up
b) An administrator drained it for maintenance, so the reason is in `sinfo -R` and nothing is broken
c) Slurm powered it off to save energy, so it will boot again when queued work needs it
d) It is finishing its last jobs before maintenance, so no action is needed yet
