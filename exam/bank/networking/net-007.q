id: net-007
topic: networking
type: mc
scope: taught
difficulty: 2
modes: open,closed,live
links: man ss(8) | man nft(8)
---
From node02, `ping node01` replies normally. `nc -zv node01 5432` hangs for a long time and then times out, while on node01 itself `nc -zv localhost 5432` succeeds. What is the most likely cause?
a) A firewall rule silently drops packets to port 5432, while still allowing ICMP
b) Nothing is listening on port 5432, so node01 never answers the connection attempt
c) The service listens on 127.0.0.1 only, so node01 never answers connections from outside
d) node02 has no route to node01, so its packets go out of the wrong interface
