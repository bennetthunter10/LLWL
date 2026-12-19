id: hw-006
topic: hardware
type: mc
scope: new
difficulty: 1
modes: open,closed,live
links: man ipmitool(1) | https://github.com/ipmitool/ipmitool
---
node14 rebooted by itself overnight, and the OS logs show nothing before the restart. Which `ipmitool` command lists the hardware events the BMC itself recorded, such as a power or memory fault?
a) `ipmitool chassis power status`, which lists the events leading up to the last power change
b) `ipmitool sensor list`, which prints the history of sensor events since the last reboot
c) `ipmitool sol activate`, which opens a console that replays the BMC's saved boot messages
d) `ipmitool sel list`, which prints the System Event Log that the BMC itself keeps
