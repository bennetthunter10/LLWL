id: net-008
topic: networking
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/configuring_firewalls_and_packet_filters/using-and-configuring-firewalld_firewall-packet-filters | man firewall-cmd(1)
---
On a RHEL-family node you run `firewall-cmd --add-port=8080/tcp` and clients can connect. After a maintenance reboot they are blocked again. What happened?
a) firewalld loads its rules from an iptables-save file at boot, and that file was never updated
b) The reboot reset the active zone to `public`, which cannot hold custom ports
c) Port rules persist only while the nftables service is enabled alongside firewalld
d) The command changed the runtime configuration only; add --permanent to store it, then reload
