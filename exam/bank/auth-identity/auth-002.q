id: auth-002
topic: auth-identity
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: https://man7.org/linux/man-pages/man5/sshd_config.5.html | man sshd(8)
---
alice's key login to node01 fails with `Permission denied (publickey)`. Her public key is in ~/.ssh/authorized_keys, which is mode 600, and sshd_config is the default. `ls -ld /home/alice` shows `drwxrwxrwx`. What is the most likely cause and fix?
a) sshd's StrictModes refuses keys when the home directory is writable by others; remove group and world write
b) sshd must be able to write to authorized_keys, so it needs mode 666 for sshd to use the file
c) The private key must also be copied to /etc/ssh on the server, so sshd can compare it with the public key
d) sshd honours user public keys only from a file under /etc/ssh/authorized_keys.d on the server
