id: core-005
topic: core-linux
type: mc
scope: new
difficulty: 3
modes: open,closed,live
links: man ps(1) | man wait(2)
---
`top` on a compute node shows 30 processes in state Z (defunct), all children of the same custom job-launcher daemon. `kill -9` on each of them changes nothing. What is going on, and what fixes it?
a) They are stuck waiting on I/O; raising their priority with `renice` lets them finish and exit
b) They have already exited, but their parent has not collected the exit status; fix or restart it
c) They are hung kernel threads; remounting /proc clears them
d) They are ignoring the signal; sending SIGKILL repeatedly eventually gets through to them
