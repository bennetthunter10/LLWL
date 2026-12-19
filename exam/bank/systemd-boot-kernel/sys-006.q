id: sys-006
topic: systemd-boot-kernel
type: mc
scope: new
difficulty: 3
modes: open,closed,live
links: https://www.freedesktop.org/software/systemd/man/latest/systemd.service.html | https://www.freedesktop.org/software/systemd/man/latest/systemd.unit.html
---
To change a vendor service's command line, you run `systemctl edit foo.service` and enter `[Service]` and `ExecStart=/usr/local/bin/foo --fast`. The service now fails, and the journal says it has more than one ExecStart= setting. Why?
a) Drop-ins may only set Environment= and resource limits, so ExecStart= is reserved for the main unit file
b) The new line needs the `+` prefix, which tells systemd to replace the vendor command instead of adding to it
c) A drop-in must be named override.conf and sit beside the vendor file in /usr/lib/systemd/system
d) ExecStart= adds up across files, so the drop-in must first reset it with an empty `ExecStart=` line
