id: sys-t01
topic: systemd-boot-kernel
type: task
scope: new
difficulty: 2
minutes: 6
modes: open,closed,live
links: https://www.freedesktop.org/software/systemd/man/latest/systemd.service.html | man systemctl(1) | man systemd.unit(5)
---
`llwl-exam-flaky.service` is a small helper that has to stay up. It was started a few minutes ago and has not run since: something killed its process, and nothing brought it back. It has done this before, and it will happen again. Change how systemd looks after it so that when its process dies, a new one is running again within 10 seconds, without anyone logging in. The unit must keep running the same helper, and it must be running when you are done.
