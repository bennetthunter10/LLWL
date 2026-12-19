id: slurm-002
topic: hpc-slurm
type: mc
scope: new
difficulty: 1
modes: open,closed,live
links: https://slurm.schedmd.com/authentication.html | https://github.com/dun/munge/wiki/Installation-Guide
---
A colleague asks why the same /etc/munge/munge.key file has to be copied to the controller, every compute node and every submit host. What is that key for?
a) Munge credentials are made and checked with it, so hosts sharing it can verify each other
b) It encrypts the job scripts and the output files that are stored on the shared filesystem
c) It identifies one node to the controller, so each host needs a key of its own
d) It is the login that slurmd uses to write accounting records into the accounting database
