id: sto-008
topic: storage
type: mc
scope: new
difficulty: 1
modes: open,closed,live
links: https://openzfs.github.io/openzfs-docs/man/master/7/zfsconcepts.7.html | https://openzfs.github.io/openzfs-docs/man/master/8/zfs-snapshot.8.html
---
Before a risky upgrade you run `zfs snapshot tank/home@pre-upgrade` on a 2 TB dataset, and it returns in under a second. Which statement about that snapshot is correct?
a) It is a read-only point-in-time view that uses almost no space at first and grows as data changes
b) It copied all 2 TB in the background and cannot be used until that copy has finished
c) It is a writable clone of the dataset that must be promoted before it can be used
d) It protects the data if the pool's disks fail, so no other backup is needed for this dataset
