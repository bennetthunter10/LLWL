id: slurm-004
topic: hpc-slurm
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: man scontrol(1) | https://slurm.schedmd.com/scontrol.html | man sinfo(1)
---
Before a firmware update, an admin runs `scontrol update nodename=node09 state=drain reason="firmware update"`. node09 has two running jobs, and more jobs are waiting in the queue. What happens?
a) The two running jobs are killed at once, and node09 goes to `drained` straight away
b) The two running jobs are requeued onto other nodes, and node09 goes to `drained` immediately
c) The running jobs finish, no new jobs start there, and node09 becomes `drained` afterwards
d) New jobs short enough to finish before the update are still started, and longer ones wait
