id: con-t01
topic: containers
type: task
scope: taught
difficulty: 1
minutes: 6
modes: open,closed,live
links: https://docs.docker.com/reference/dockerfile/ | https://docs.docker.com/reference/cli/docker/image/build/
---
The greeter image is built from the context in `/var/lib/llwl-exam/con-t01/build`, which holds a `Dockerfile` and the program `hello.sh`. `sudo docker build` of that directory stops with an error, so there is no image to run. Get an image built from that Dockerfile for which `sudo docker run --rm <image>` prints the program's line. The image has to keep the labels the Dockerfile gives it and still run `/app/hello.sh` by default, and the program itself must not be edited.
