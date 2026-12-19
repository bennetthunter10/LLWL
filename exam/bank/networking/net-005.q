id: net-005
topic: networking
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: https://www.freedesktop.org/software/systemd/man/latest/systemd-resolved.service.html | man resolv.conf(5)
---
On a default Ubuntu server, `cat /etc/resolv.conf` shows only `nameserver 127.0.0.53`. A colleague says DNS is broken because the node "points at itself". What is going on?
a) A DHCP lease left the server pointing at itself, so lookups loop back; replace it with the site's own resolver address
b) systemd-resolved runs a local stub resolver and forwards to the upstream servers; `resolvectl status` lists them
c) The node runs an authoritative nameserver for the whole domain and answers every lookup itself, locally
d) Ubuntu ships a placeholder line that applications ignore, and they read /etc/hosts for names instead
