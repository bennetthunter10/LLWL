id: slurm-010
topic: hpc-slurm
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: man cgroup.conf(5) | https://slurm.schedmd.com/cgroup.conf.html
---
bob submits a job with `--mem=4G`, and his program grows to 20 GB. The cluster uses task/cgroup with `ConstrainRAMSpace=yes`, and memory is a consumable resource. What happens?
a) Slurm raises the job's memory limit to match, because `--mem` is only a request, not a limit
b) The kernel enforces the cgroup memory limit and kills processes in his job; other jobs carry on
c) The node runs out of memory, and the kernel's OOM killer picks victims among all the jobs on it
d) Nothing is limited, and bob is simply billed for 20 GB of memory in the accounting records
