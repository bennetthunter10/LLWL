id: net-009
topic: networking
type: mc
scope: new
difficulty: 3
modes: open,closed,live
links: man ping(8) | man ip-link(8)
---
node03 and node04 use jumbo frames (MTU 9000). After a switch swap, ssh and small pings work, but `scp` of a large file stalls after a few kilobytes. Which cause and test fit best?
a) A stale ARP entry sends the data packets to the old switch port; `ip neigh flush` fixes it
b) DNS caching on node03 breaks each new data connection; `resolvectl flush-caches` fixes it
c) A path MTU problem drops full-size frames; `ping -M do -s 8972 node04` fails but `-s 1472` works
d) TCP window scaling is off, so transfers stall; `sysctl net.ipv4.tcp_window_scaling` shows its value
