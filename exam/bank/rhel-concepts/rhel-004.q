id: rhel-004
topic: rhel-concepts
type: mc
scope: new
difficulty: 1
modes: open,closed,live
links: man dnf(8) | https://dnf.readthedocs.io/en/latest/command_ref.html | man rpm(8)
---
`dig` is not installed on node01 (RHEL 9), and you want to know which package would give you that command. Which command answers that?
a) `rpm -qf /usr/bin/dig`, which names the installed package that owns that file path
b) `dnf history info dig`, which shows the package that was last installed under that name
c) `rpm -qa dig`, which lists every repository that offers a package called dig
d) `dnf provides /usr/bin/dig`, which searches the repositories for packages with that file
