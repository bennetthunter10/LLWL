id: auth-t01
topic: auth-identity
type: task
scope: taught
difficulty: 2
minutes: 7
modes: open,closed,live
links: man sudoers(5) | man visudo(8)
---
The on-call account `llwl-exam-ops` is meant to be able to run `sudo systemctl restart llwl-exam-demo.service`, and nothing else as root. It cannot: sudo refuses it, and every sudo command anyone runs prints a complaint about `/etc/sudoers.d/llwl-exam-ops`, the drop-in that is supposed to grant the right. Fix it so the account can restart that one unit, keep the rule in that file, and leave sudo healthy for everybody else.
