id: core-011
topic: core-linux
type: mc
scope: new
difficulty: 3
modes: open,closed,live
links: man bash(1)
---
A nightly backup script starts with `set -e` and runs `tar -cf - /data | gzip > /backup/data.tar.gz`. One night tar fails partway through on a read error, yet the script carries on and reports success. Why, and what fixes it?
a) set -e only works in scripts run as root, so run it with sudo
b) gzip swallows tar's error output, so redirect it with 2>&1 into the pipe
c) The pipeline's exit status is gzip's, which hides tar's failure; add `set -o pipefail`
d) set -e ignores any command whose output is redirected, so remove the > redirection
