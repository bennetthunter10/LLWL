id: con-002
topic: containers
type: mc
scope: taught
difficulty: 2
modes: open,closed,live
links: https://docs.docker.com/engine/install/linux-postinstall/ | https://docs.docker.com/engine/security/
---
A teammate suggests adding alice to the docker group so she can run `docker` without sudo on a shared build host. What is the main thing to know before you agree?
a) Nothing important: the group only lets her list images and containers, so it is safe to grant
b) It lets her run only containers that she built herself, so other users' containers stay out of reach
c) It only works when SELinux is disabled, so it is harmless on a host that enforces SELinux
d) It is effectively root on the host, since she could start a container that mounts the host's filesystem
