id: hw-001
topic: hardware
type: mc
scope: new
difficulty: 1
modes: open,closed,live
links: https://docs.nvidia.com/deploy/nvidia-smi/index.html
---
On gpu-node03, `nvidia-smi` shows GPU 1 with 39000MiB / 40960MiB of memory in use and GPU-Util at 0%, and a python process in the Processes list. What is the most sensible reading?
a) The GPU has a hardware fault, because full memory with no utilisation is how a failing card reports itself
b) The python process has allocated nearly all of the GPU's memory but is not running GPU work at this moment
c) The memory is reserved by the driver itself, and python is listed only because it opened the device
d) The GPU is powered down, so its utilisation cannot be measured until a job wakes it
