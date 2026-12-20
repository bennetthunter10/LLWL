id: net-t01
topic: networking
type: task
scope: new
difficulty: 2
minutes: 7
modes: open,closed,live
links: man ss(8) | man systemctl(1) | https://www.freedesktop.org/software/systemd/man/latest/systemctl.html
---
`llwl-exam-web.service` is down. Starting it fails at once, and its log says the address is already in use. The service has to be listening on `127.0.0.1` port 18080, because other things on this machine are set to use that port, so the port stays as it is, and so does the service's own program (`/var/lib/llwl-exam/net-t01/web.py`) and the way the unit starts it. When you are done, `curl http://127.0.0.1:18080/` has to be answered by that service, and the machine must not bring the problem back by itself at the next boot.
