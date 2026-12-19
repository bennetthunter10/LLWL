id: net-011
topic: networking
type: mc
scope: taught
difficulty: 1
modes: open,closed,live
links: man ip(8) | man ss(8)
---
An old runbook says `ifconfig eth0 up`, `route -n` and `netstat -tlnp`. On a minimal Ubuntu 24.04 or RHEL 9 install all three report "command not found". Which set of commands replaces them, in the same order?
a) `ip link set eth0 up`, `ip route`, `ss -tlnp`
b) `ip addr set eth0 up`, `ip neigh`, `ss -tlnp`
c) `ip link set eth0 up`, `ip route`, `ip -s link`
d) `ip addr show eth0`, `ip route`, `ss -tlnp`
