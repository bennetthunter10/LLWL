id: net-004
topic: networking
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: man nsswitch.conf(5) | man getent(1) | man hosts(5)
---
On node01, /etc/hosts contains `10.20.0.6 node02`, and nsswitch.conf has `hosts: files dns`. `ping node02` answers from 10.20.0.6, but `dig node02` reports NXDOMAIN. What explains the difference?
a) dig starts at the root servers instead of using the nameservers listed in /etc/resolv.conf, as ping does
b) dig runs as a normal user, who may not read the zone, while ping is a setuid program
c) A stale cache on node01 answers ping, and dig bypasses it with a fresh query
d) ping resolves names through nsswitch, which reads /etc/hosts first; dig queries DNS servers directly
