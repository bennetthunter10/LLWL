id: rhel-003
topic: rhel-concepts
type: mc
scope: new
difficulty: 1
modes: open,closed,live
links: man subscription-manager(8) | man dnf(8)
---
A freshly installed RHEL 9 server answers `dnf install` with "This system is not registered with an entitlement server". What does it need?
a) A file in /etc/yum.repos.d pointing at a CentOS mirror, since RHEL ships with no repository definitions
b) To be registered with Red Hat, for example with `subscription-manager register`
c) `dnf clean all`, which clears the old subscription cache and switches the repositories back on
d) The `epel-release` package, since the EPEL repository supplies the base RHEL packages
