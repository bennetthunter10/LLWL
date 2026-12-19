id: slurm-009
topic: hpc-slurm
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: https://slurm.schedmd.com/gres.html | man gres.conf(5) | man cgroup.conf(5)
---
alice's batch script has `#SBATCH --partition=gpu` but no `--gres` line. It runs on gpu-node03, where Slurm constrains device access with cgroups, and her program reports that it cannot see any GPU. Why?
a) Slurm gives a job GPUs only when it asks, such as `--gres=gpu:1`, and its cgroup hides the rest
b) All the GPUs on gpu-node03 are busy with other jobs, so Slurm hides every device until one frees up
c) gres.conf lists the GPUs that each user may use, and alice's name is missing from that list
d) The batch script has to switch on persistence mode before any GPU shows up inside a job
