id: con-008
topic: containers
type: mc
scope: new
difficulty: 3
modes: open,closed,live
links: https://docs.docker.com/reference/dockerfile/ | https://docs.docker.com/reference/cli/docker/container/run/
---
An image defines `ENTRYPOINT ["python", "app.py"]` and `CMD ["--port", "8080"]`. What does `docker run myimage --port 9090` execute?
a) --port 9090, as the whole command, which then fails
b) python app.py --port 9090
c) python app.py --port 8080 --port 9090
d) python app.py --port 8080, because ENTRYPOINT locks the arguments
