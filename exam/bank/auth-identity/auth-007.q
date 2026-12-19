id: auth-007
topic: auth-identity
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: man faillock(8) | man pam_faillock(8)
---
On a RHEL 9 node using `pam_faillock`, alice is refused at login after several wrong passwords, even with the right password now. `chage -l alice` shows nothing expired and `passwd -S alice` shows a usable password. What do you run to let her in?
a) `systemctl restart sshd`, so that sshd forgets the earlier failures
b) `faillock --user alice --reset`, which clears her recorded failures
c) `chage -E -1 alice`, which removes any account expiry date
d) `passwd -u alice`, which removes the lock from her password hash
