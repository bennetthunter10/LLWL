id: net-006
topic: networking
type: mc
scope: taught
difficulty: 2
modes: open,closed,live
links: man ss(8) | man ip(8)
---
A new web service on node01 listens on port 8080. On node01, `curl localhost:8080` works. From node02, `curl node01:8080` fails at once with "Connection refused", and `ss -tlnp` on node01 shows `LISTEN 0 128 127.0.0.1:8080`. What is the cause?
a) A firewall on node01 drops traffic to port 8080 from other hosts, which shows up as a refusal
b) node02 has no route to node01, so its connection attempts fail straight away
c) The service is bound to loopback only; make it listen on 0.0.0.0 or node01's own address
d) The service runs as a non-root user, and only root-owned services accept connections from other hosts
