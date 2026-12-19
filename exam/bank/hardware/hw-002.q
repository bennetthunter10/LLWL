id: hw-002
topic: hardware
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: https://docs.nvidia.com/deploy/nvidia-smi/index.html | https://docs.nvidia.com/deploy/cuda-compatibility/index.html
---
On gpu-node05, the header of `nvidia-smi` shows `CUDA Version: 12.x`, but `nvcc --version` prints release 11.8. A user asks whether the node is broken. What do you tell them?
a) No: nvidia-smi shows the CUDA version tied to the driver, while nvcc shows the installed toolkit
b) Yes: the toolkit has to be reinstalled until nvcc shows the same release as nvidia-smi
c) Yes: nvidia-smi reads its version from the toolkit, so the driver on the node is older than it should be
d) No: only nvcc is meaningful, and the figure in nvidia-smi is left over from an earlier install
