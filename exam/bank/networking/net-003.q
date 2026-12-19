id: net-003
topic: networking
type: mc
scope: new
difficulty: 1
modes: open,closed,live
links: man ip-route(8) | man ip(8)
---
On node01 (10.20.0.5/24), `ping 10.20.0.9` works but `ping 203.0.113.10` fails at once with "Network is unreachable". `ip route` shows only `10.20.0.0/24 dev eth0 proto kernel scope link src 10.20.0.5`. What is missing?
a) A default route such as `default via 10.20.0.1 dev eth0`, because off-subnet traffic needs a gateway
b) A route for 10.20.0.0/24, because without a route for it the node cannot reach even its neighbours
c) A nameserver entry in /etc/resolv.conf, because the node cannot look up the destination's address
d) An ARP entry for 203.0.113.10, because the node does not know that machine's hardware (MAC) address
