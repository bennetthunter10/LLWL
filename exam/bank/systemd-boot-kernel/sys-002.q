id: sys-002
topic: systemd-boot-kernel
type: mc
scope: new
difficulty: 1
modes: open,closed,live
links: https://www.freedesktop.org/software/systemd/man/latest/systemd.service.html | man systemd.service(5)
---
A batch worker daemon exits with code 0 when its queue is empty and with code 1 after an internal error. You want systemd to restart it after errors only, never after a clean finish. Which setting fits?
a) Restart=always: restart after every exit, whether clean or not
b) Restart=on-success: restart only after a clean exit with code 0
c) Restart=on-abnormal: restart after crashes, timeouts and watchdog hits
d) Restart=on-failure: restart after errors but not after a clean exit
