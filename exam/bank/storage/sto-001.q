id: sto-001
topic: storage
type: mc
scope: taught
difficulty: 3
modes: open,closed,live
links: man unlink(2) | man lsof(8) | man df(1)
---
`df -h /srv/data` reports a volume 100% full, but `du -sh /srv/data` totals only 12 GB on a 100 GB volume. No filesystem errors are logged. What is the most likely explanation?
a) du skips hidden dotfiles, and they hold the rest of the used space on the volume, which df counts
b) The blocks reserved for root account for the difference between the two figures, because df counts them as used
c) A process still holds a deleted file open, so its blocks stay allocated but no name exists for du to find
d) du reports in kibibytes and df in filesystem blocks, so the totals can never match exactly
