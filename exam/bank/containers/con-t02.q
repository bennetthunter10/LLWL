id: con-t02
topic: containers
type: task
scope: new
difficulty: 2
minutes: 8
modes: open,closed,live
links: https://docs.docker.com/engine/network/drivers/bridge/ | https://docs.docker.com/reference/cli/docker/network/connect/
---
Two containers are running: `llwl-exam-web`, which serves one page on port 80, and `llwl-exam-client`, which is there to run commands in. From inside the client, fetching the page with `sudo docker exec llwl-exam-client wget -qO- http://<the web container's address>/` hangs until it times out, and the web container's name does not resolve either. Make the client able to fetch the page. Keep the containers as they are: the web container stays the same container, both keep their names and their `llwl.exam=con-t02` label, and the client stays out of the host's network.
