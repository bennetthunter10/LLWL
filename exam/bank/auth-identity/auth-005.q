id: auth-005
topic: auth-identity
type: mc
scope: new
difficulty: 1
modes: open,closed,live
links: man nsswitch.conf(5) | man getent(1) | https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/configuring_authentication_and_authorization_in_rhel/understanding-sssd-and-its-benefits_configuring-authentication-and-authorization-in-rhel
---
alice logs in on node01 with a centrally managed account. `id alice` works, but `grep alice /etc/passwd` prints nothing. Why do the two disagree?
a) The directory copies alice into /etc/shadow each night, and `id` reads that file rather than /etc/passwd
b) `grep` runs as a normal user who cannot read /etc/passwd, while `id` is a setuid program with extra privileges
c) /etc/passwd lists local accounts only; `id` uses the name service switch, which also queries SSSD
d) `id` keeps alice's entry cached in memory, and the file is only updated once she has logged out
