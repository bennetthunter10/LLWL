id: rhel-002
topic: rhel-concepts
type: mc
scope: new
difficulty: 2
modes: open,closed,live
links: man restorecon(8) | https://wiki.centos.org/HowTos/SELinux
---
alice used `mv` to move index.html from her home directory into /var/www/html. Its owner and mode match the other files, but the web server returns 403, and `ls -Z` shows the label `user_home_t` on that one file only. What is the fix?
a) `chown apache:apache index.html`, since the label of a file follows its owner
b) `systemctl restart httpd`, so the server re-reads the labels of all its files
c) `restorecon -v /var/www/html/index.html`, which resets the label to its default
d) `restorecon -R /home/alice`, which relabels the whole directory the file came from
