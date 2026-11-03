# This file is a recipe for an image. An image is the frozen, read-only
# result of following the recipe: a filesystem with some software in it,
# and nothing running. A container is what you get when you start an image:
# one live process using that filesystem. You can start many containers
# from one image, and throwing a container away never changes the image.
#
# You will be editing this file. Edit the copy you were given, not a copy
# somewhere else, and rebuild after every change, because an image does not
# notice that its recipe has changed. Each line below becomes a layer, and
# the build only runs the lines you changed and the ones after them.

FROM ubuntu:24.04

LABEL llwl.lab=4

# Two tools for looking at the network from inside a container: `ip addr`
# and `ping`. The base image ships with neither. The last command removes
# the package lists apt downloaded, which are only needed during install
# and would otherwise stay in the image forever.
RUN apt-get update \
 && apt-get install -y --no-install-recommends iproute2 iputils-ping \
 && rm -rf /var/lib/apt/lists/*

# Keep the container alive so there is something to run commands inside.
CMD ["sleep", "infinity"]
