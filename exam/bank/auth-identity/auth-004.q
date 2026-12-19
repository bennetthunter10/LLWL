id: auth-004
topic: auth-identity
type: mc
scope: taught
difficulty: 2
modes: open,closed,live
links: man sudoers(5) | man sudo(8)
---
alice has this rule in /etc/sudoers.d/oncall: `alice ALL=(root) NOPASSWD: /usr/bin/systemctl restart llwl-api`. She runs `sudo systemctl restart llwl-api.service` and is asked for a password, then refused. Why?
a) NOPASSWD applies only to the first command of a session, so every later command needs a password again
b) sudoers matches the command and its arguments literally, and `llwl-api.service` is not the permitted text
c) sudoers rules never apply to commands that talk to systemd, so only root itself may run them at all
d) Files in /etc/sudoers.d are read only when the user is also a member of the sudo or wheel group
