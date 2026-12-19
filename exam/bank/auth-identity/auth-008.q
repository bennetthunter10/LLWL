id: auth-008
topic: auth-identity
type: mc
scope: taught
difficulty: 2
modes: open,closed,live
links: man passwd(1) | man usermod(8) | man chage(1)
---
A contractor, bob, leaves. You run `passwd -l bob`, but bob can still log in to node01 over SSH with his key. Why, and how do you really disable the account?
a) `passwd -l` locks only his sudo rights, so remove him from the sudo group as well
b) The lock needs `systemctl restart sshd` before sshd notices it
c) The lock takes effect only with his next password change, so he has to set a new password first, then it applies
d) `passwd -l` locks only his password; set an expiry date in the past with `usermod --expiredate 1`
