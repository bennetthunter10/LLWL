id: sto-009
topic: storage
type: mc
scope: new
difficulty: 3
modes: open,closed,live
links: https://openzfs.github.io/openzfs-docs/man/master/7/zpoolconcepts.7.html | https://openzfs.github.io/openzfs-docs/man/master/8/zpool-add.8.html
---
A ZFS pool named tank was built from one 4-disk raidz1 vdev. To add capacity quickly, someone later ran `zpool add -f tank /dev/sdf`, adding one single disk as a new top-level vdev. Months later that single disk fails. What is the state of the pool?
a) It stays online and degraded, and the raidz1 parity rebuilds the lost disk's data onto the other disks
b) It becomes unavailable with insufficient replicas: a top-level vdev with no redundancy was lost, and data is spread across all of them
c) Only the files stored on that one disk are lost; everything else stays readable as before
d) ZFS evacuates the failed vdev by itself and rebalances the data onto the raidz1 vdev
