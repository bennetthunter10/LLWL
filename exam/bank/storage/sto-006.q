id: sto-006
topic: storage
type: mc
scope: new
difficulty: 3
modes: open,closed,live
links: https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html-single/managing_file_systems/index | man xfs_growfs(8)
---
A 500 GB logical volume holding an XFS filesystem is mostly empty, and you need 200 GB back for another volume in the same volume group. What is the right approach?
a) Unmount it and run `lvreduce --resizefs` to shrink the volume and the filesystem together
b) Back up the data, create a smaller XFS filesystem on a smaller volume, and restore the data
c) Run `xfs_growfs` with a smaller target size
d) Shrink it with `resize2fs`, which works on any Linux filesystem
