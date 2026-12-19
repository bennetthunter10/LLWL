id: con-005
topic: containers
type: mc
scope: new
difficulty: 1
modes: open,closed,live
links: https://docs.docker.com/reference/dockerfile/ | https://docs.docker.com/reference/cli/docker/container/run/
---
A Dockerfile for a web service contains `EXPOSE 8080`, and the service listens on port 8080 inside the container. You start it with `docker run -d --name web mywebimage`, and `curl http://localhost:8080` on the Docker host is refused. What is the explanation?
a) EXPOSE only documents the port; it has to be published, for example with -p 8080:8080
b) EXPOSE publishes the port on a random host port; run `docker port web` to find it
c) The port also has to be repeated in the CMD instruction
d) EXPOSE only takes effect on user-defined networks
