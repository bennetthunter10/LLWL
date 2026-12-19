id: sto-010
topic: storage
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: https://doc.lustre.org/lustre_manual.xhtml | man lfs(1)
---
In a Lustre filesystem, which component stores a file's name, permissions and layout (the record of which OSTs hold its data)?
a) the OST disks on the object storage servers
b) the Lustre client's local cache
c) the MGS, which keeps a layout record for every file
d) the MDT, served by the metadata server (MDS)
