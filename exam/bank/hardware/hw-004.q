id: hw-004
topic: hardware
type: mc
scope: new
difficulty: 1
modes: open,closed,live
links: man ipmitool(1) | https://github.com/ipmitool/ipmitool
---
The operating system on node11 has frozen: no ping, no SSH. Yet `ipmitool -I lanplus -H node11-bmc chassis power cycle` run from an admin host still works. Why?
a) ipmitool talks to a daemon inside the frozen OS that survives because it runs at high priority
b) The command sends a Wake-on-LAN packet to the node's main network card, which restarts the machine
c) The BMC is a separate controller on the board with its own network connection, independent of the OS
d) ipmitool uses the kernel's IPMI driver on node11, which keeps working after user programs stop
