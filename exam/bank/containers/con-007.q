id: con-007
topic: containers
type: mc
scope: new
difficulty: 3
modes: open,closed,live
links: https://docs.docker.com/build/cache/invalidation/ | https://docs.docker.com/build/cache/
---
Every rebuild of a Python service image takes ten minutes, even for a one-line change in the application code, because the dependency install reruns each time. The Dockerfile does `COPY . /app` and then `RUN pip install -r /app/requirements.txt`. What is the best fix?
a) Add --no-cache to docker build so Docker can optimise the layers itself
b) Merge all the instructions into a single RUN line so there is only one layer to cache
c) Copy only requirements.txt and run pip install first, then COPY the rest of the source
d) List the source directory in .dockerignore so it does not affect the cache
