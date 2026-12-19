id: core-009
topic: core-linux
type: mc
scope: taught
difficulty: 2
modes: open,closed,live
links: man acl(5) | man setfacl(1)
---
You run `setfacl -m u:carol:rx /srv/reports` so that carol can read a directory owned by alice:team. A colleague later runs `ls -ld /srv/reports`. How can they tell at a glance that an ACL is in play?
a) A + is printed after the permission string, as in drwxr-x---+
b) The permission string gains an s in the group position
c) The owner column now says carol
d) The link count goes up by one
