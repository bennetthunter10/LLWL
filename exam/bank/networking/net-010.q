id: net-010
topic: networking
type: mc
scope: new
difficulty: 3
modes: open,closed,live
links: man ip-neighbour(8) | man arp(7)
---
node07's network card was replaced. It kept the IP 10.20.0.7 but has a new MAC address. Some peers on the same subnet reach it, others cannot, and on a failing peer `ip neigh show 10.20.0.7` lists the old MAC. What should you do?
a) Restart the DNS resolver on the failing peers, since the old hardware address came from a DNS record
b) Change node07's IP address, because an address cannot move to a different network card
c) Reboot the switch, since only it can learn that the IP address has moved
d) Flush the stale entry on failing peers (`ip neigh flush to 10.20.0.7`), or wait for it to expire
