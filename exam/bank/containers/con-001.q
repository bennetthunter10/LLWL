id: con-001
topic: containers
type: mc
scope: taught
difficulty: 1
modes: open,closed,live
links: https://docs.docker.com/get-started/docker-concepts/the-basics/what-is-a-container/ | https://docs.docker.com/reference/cli/docker/container/run/
---
You edit a Dockerfile to add a missing package and rebuild with `docker build -t buildnode .`. The container you started earlier from that image still lacks the package. What do you need to do?
a) Nothing; a running container picks up its image's new contents within a few minutes
b) Remove the old container and start a new one from the rebuilt image
c) Run `docker restart` on the container, which re-reads the image tag
d) Use `docker exec` to install the package by hand, which updates the image as well
