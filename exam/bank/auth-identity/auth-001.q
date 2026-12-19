id: auth-001
topic: auth-identity
type: mc
scope: new
difficulty: 3
modes: open,closed,live
links: https://man7.org/linux/man-pages/man5/pam.conf.5.html | man pam(8)
---
The auth section of a service's PAM stack has two lines in this order: `auth sufficient pam_unix.so`, then `auth required pam_deny.so`. alice types her correct local password. What does PAM do?
a) It runs pam_deny.so as well, which always fails, so alice is refused
b) It counts the success as one vote and needs a later required module to succeed before accepting
c) It skips pam_unix.so, because sufficient modules run only after all required modules have passed
d) It accepts alice as soon as pam_unix.so succeeds, without running pam_deny.so
