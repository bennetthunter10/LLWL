id: rhel-005
topic: rhel-concepts
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: man dnf.conf(5) | https://dnf.readthedocs.io/en/latest/conf_ref.html | man rpm(8)
---
After adding a vendor's repo file, `dnf install vendor-tool` stops with an error that a package's GPG signature cannot be checked because the public key is not installed. The repo file has `gpgcheck=1`. What is the right fix?
a) Set `gpgcheck=0` in the repo file, so dnf stops checking that vendor's packages
b) Run `dnf clean all`, since a stale metadata cache hides the signing key from dnf
c) Import the vendor's public signing key after checking its fingerprint, for example with `rpm --import`
d) Download the package and install it with `rpm -i --nosignature`, which does the same job as a checked install
