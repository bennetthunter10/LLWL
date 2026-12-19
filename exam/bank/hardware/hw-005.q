id: hw-005
topic: hardware
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: man ipmitool(1) | https://github.com/ipmitool/ipmitool
---
A security review finds that the BMC interfaces of every node answer on the same VLAN as users' laptops, and still accept the vendor's default login. Why does this matter, and what is the fix?
a) A BMC can power-cycle a node and reach its console despite OS permissions, so isolate BMCs and change default logins
b) A BMC only reports sensor readings, so the risk is leaked temperatures, and a firewall rule on each node closes it
c) A default login matters only if the OS has a weak root password too, so the fix is stricter sshd settings on each node
d) A BMC shares the node's user accounts, so the fix is to enforce stronger passwords in /etc/shadow on every node
