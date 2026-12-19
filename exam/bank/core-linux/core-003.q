id: core-003
topic: core-linux
type: mc
scope: taught
difficulty: 2
modes: open,closed,live
links: man chmod(1) | man chgrp(1)
---
An admin ran `chgrp alpha /srv/projects/alpha` and `chmod g+s /srv/projects/alpha` on a directory that already held files. Next day bob says that files he creates there now belong to group alpha, but the files that were there before still show the old group. Why?
a) It only applies to files created after the bit is set; existing files keep their group until chgrp is run on them
b) The setgid bit needs a reboot, or at least a remount, before it covers all of the directory's contents
c) A file's group is fixed when the file is created and can never be changed afterwards by anyone, root included
d) Setgid must also be set on every existing file, and only then will the group of that file change
