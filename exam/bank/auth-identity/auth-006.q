id: auth-006
topic: auth-identity
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: https://web.mit.edu/kerberos/krb5-latest/doc/admin/conf_files/krb5_conf.html | https://sssd.io/docs/introduction.html
---
After a VM was restored from a snapshot, alice's Kerberos logins on node01 fail with "Clock skew too great". Other nodes work. What do you check first?
a) The node's clock: it is probably off by more than the allowed skew, five minutes by default
b) The size of alice's ticket cache in /tmp, which is often left full by a snapshot restore and blocks new tickets
c) Whether the directory server's LDAP schema matches the SSSD version on the node
d) Whether alice's hash in /etc/shadow was rolled back to an older value by the restore
