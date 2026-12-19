id: core-004
topic: core-linux
type: mc
scope: new
difficulty: 1
modes: open,closed,live
links: man signal(7) | man kill(1)
---
A runaway script ignores a plain `kill 4321` and `ps` still shows it running. What is true about `kill -9 4321`?
a) It asks the process to exit, exactly like a plain kill does, only more insistently and with a higher priority
b) It lets the process run its cleanup handlers and flush its buffers first, and then ends it
c) It cannot be caught or ignored, so the kernel ends the process at once without any cleanup
d) It only works on processes owned by root, so ordinary users have to use plain kill
