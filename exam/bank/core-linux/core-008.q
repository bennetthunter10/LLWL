id: core-008
topic: core-linux
type: mc
scope: taught
difficulty: 2
modes: open,closed,live
links: man visudo(8) | man sudoers(5)
---
You just created /etc/sudoers.d/deploy with a text editor and want to confirm it is valid before you close your only root shell. Which command checks its syntax without changing anything?
a) sudo -k
b) systemctl reload sudo
c) visudo -c -f /etc/sudoers.d/deploy
d) chmod 440 /etc/sudoers.d/deploy
