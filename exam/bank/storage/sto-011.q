id: sto-011
topic: storage
type: mc
scope: new
difficulty: 3
modes: open,closed,live
links: https://doc.lustre.org/lustre_manual.xhtml | man lfs-setstripe(1)
---
A Lustre filesystem uses default striping (stripe count 1). A researcher's MPI job writes one very large file per run into /scratch/alice/out, and throughput is limited to the speed of a single OST. Which command makes new files in that directory spread across all OSTs?
a) lfs setstripe -c -1 /scratch/alice/out
b) lfs getstripe /scratch/alice/out
c) lfs df -h /scratch
d) lfs quota -u alice /scratch
