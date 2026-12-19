id: auth-003
topic: auth-identity
type: mc
scope: new
difficulty: 3
modes: open,closed,live
links: https://man7.org/linux/man-pages/man5/sshd_config.5.html | man sshd(8)
---
On node01 you add `PasswordAuthentication no` at the bottom of /etc/ssh/sshd_config and restart sshd, but password logins still work. The file begins with `Include /etc/ssh/sshd_config.d/*.conf`, and sshd_config.d/50-example.conf contains `PasswordAuthentication yes`. Why does your line not apply?
a) The drop-in directory always overrides sshd_config, whatever order sshd reads the files in, because it is more specific
b) sshd reads its configuration only at boot, so a restart of the service does not apply the new line
c) For most keywords sshd keeps the first value it reads, and the Include at the top puts the drop-in first
d) The last value wins, but Include lines are always processed after the rest of the main file
