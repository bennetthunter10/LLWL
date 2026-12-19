id: con-006
topic: containers
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: https://docs.docker.com/engine/storage/volumes/ | https://docs.docker.com/reference/cli/docker/container/run/
---
A database container writes its data under /var/lib/db inside the container. After `docker rm` and a fresh `docker run` of the same image, the data is gone. How should the container have been started so that the data survives removal?
a) with --restart always, so Docker keeps the container running and it is never removed
b) with --rm, which keeps the data until the next run
c) with `EXPOSE /var/lib/db` in the Dockerfile, so the data path is exposed outside the container
d) with a named volume mounted at the data path, such as -v dbdata:/var/lib/db
