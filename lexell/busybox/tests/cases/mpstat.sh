## mpstat since boot
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/; 1s/[0-9]{2}\/[0-9]{2}\/[0-9]{2}/DATE/'; echo "rc=$?"
EOS
## mpstat -u
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat -u | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/; 1s/[0-9]{2}\/[0-9]{2}\/[0-9]{2}/DATE/'
EOS
## mpstat -P ALL
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat -P ALL | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/; 1s/[0-9]{2}\/[0-9]{2}\/[0-9]{2}/DATE/'
EOS
## mpstat -P one cpu
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat -P 1 | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
EOS
## mpstat -P several cpus
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat -P 0,1 | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
EOS
## mpstat -P with a cpu that does not exist
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat -P 2; echo "rc=$?"
EOS
## mpstat -P with a bad number
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat -P x; echo "rc=$?"
EOS
## mpstat -P with empty items
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat -P ,0, | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
EOS
## mpstat -I SUM
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat -I SUM | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
EOS
## mpstat -I CPU
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat -I CPU | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
EOS
## mpstat -I SCPU
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat -I SCPU | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
EOS
## mpstat -I ALL
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat -I ALL | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
EOS
## mpstat -I bad argument
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat -I NOPE 2>&1 | head -3 | sed 's/BusyBox.*/BANNER/'; echo "rc=$?"
EOS
## mpstat -I lower case is not accepted
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat -I sum 2>&1 | head -2 | sed 's/BusyBox.*/BANNER/'
EOS
## mpstat -A
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat -A | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
EOS
## mpstat -A -P 0
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat -A -P 0 | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
EOS
## mpstat -u -I SUM
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat -u -I SUM | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
EOS
## mpstat interval and count
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
( sleep 0.5; fakemp2; sleep 1; fakemp3 ) &
bb mpstat 1 2 | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
wait
EOS
## mpstat interval with all statistics
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
( sleep 0.5; fakemp2 ) &
bb mpstat -A -P ALL 1 1 | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
wait
EOS
## mpstat interval with the interrupt rates
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
( sleep 0.5; fakemp2 ) &
bb mpstat -I CPU -P ALL 1 1 | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
wait
EOS
## mpstat interval 0 with a count is a usage error
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat 0 5 2>&1 | head -2 | sed 's/BusyBox.*/BANNER/'
EOS
## mpstat interval 0 alone
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat 0 | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
EOS
## mpstat bad interval
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat x; echo "rc=$?"
EOS
## mpstat negative interval
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat -- -1 2>&1 | head -2; echo "rc=$?"
EOS
## mpstat bad option
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat -z 2>&1 | head -2 | sed 's/BusyBox.*/BANNER/'
EOS
## mpstat header
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
bb mpstat | head -1 | sed -E 's/[0-9]{2}\/[0-9]{2}\/[0-9]{2}/DATE/' | od -c | head -4
EOS
## mpstat on a single cpu machine
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\nintr 5000\n' > st1
mount --bind st1 /proc/stat
printf '5000.25 4000.00\n' > up1
mount --bind up1 /proc/uptime
bb mpstat -P ALL | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
EOS
## mpstat on a single cpu machine with cpu0
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 300 10 150 3000 60 9 12 0 5 0\nintr 5000\n' > st1
mount --bind st1 /proc/stat
printf '5000.25 4000.00\n' > up1
mount --bind up1 /proc/uptime
bb mpstat -P ALL | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
EOS
## mpstat an offline cpu shows zeros
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\nintr 5000\n' > st1
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000\n' > st2
mount --bind st1 /proc/stat
( sleep 0.5; cat st2 > st1 ) &
bb mpstat -P ALL 1 1 | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
wait
EOS
## mpstat a tickless cpu shows idle 100
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
( sleep 0.5; cat st0 > st0.new; printf 'cpu  310 10 150 3000 60 9 12 0 5 0\ncpu0 110 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000\n' > st0 ) &
bb mpstat -P ALL 1 1 | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
wait
EOS
## mpstat counters that wrapped at 32 bits
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
printf 'cpu  4294967290 0 0 100 0 0 0 0 0 0\ncpu0 4294967290 0 0 100 0 0 0 0 0 0\ncpu1 0 0 0 0 0 0 0 0 0 0\nintr 4294967290\n' > st1
mount --bind st1 /proc/stat
( sleep 0.5; printf 'cpu  10 0 0 200 0 0 0 0 0 0\ncpu0 10 0 0 200 0 0 0 0 0 0\ncpu1 0 0 0 0 0 0 0 0 0 0\nintr 100\n' > st1 ) &
bb mpstat -P ALL 1 1 | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
wait
EOS
## mpstat no interrupts files
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
mount --bind /dev/null /proc/interrupts
mount --bind /dev/null /proc/softirqs
bb mpstat -A | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
EOS
## mpstat interrupts line shapes
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
printf 'CPU0 CPU1\n a:  1 2 x\nno colon here\n  b:   7\n 11: 3 4 5 6\n:  9 9\nverylonginterruptnamethatistoolong: 1 2\n' > i1
mount --bind i1 /proc/interrupts
bb mpstat -I CPU | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
EOS
## mpstat interrupts file without a header
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
printf '  0: 1 2\n  1: 3 4\n' > i1
mount --bind i1 /proc/interrupts
bb mpstat -I ALL | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
EOS
## mpstat interrupts disappear between samples
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
( sleep 0.5; printf '           CPU0       CPU1\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n' > intr0 ) &
bb mpstat -I CPU 1 1 | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
wait
EOS
## mpstat interrupts file with a new interrupt between samples
export -f bb
unshare -rpfm --mount-proc bash <<'EOS'
fakeproc() {
printf 'cpu  100 5 50 1000 20 3 4 0 0 0\ncpu0 100 5 50 1000 20 3 4 0 0 0\nintr 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '   8       0 sda 12345 6789 1234567 8901 2345 6789 123456 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
mount --bind ds0 /proc/diskstats
}
fakeproc2() {
printf 'cpu  150 5 80 1100 25 3 6 0 0 0\ncpu0 150 5 80 1100 25 3 6 0 0 0\nintr 1\n' > st0
printf '5001.25 4001.00\n' > up0
printf '   8       0 sda 12445 6789 1235567 8901 2445 6789 123956 7890 0 1234 5678 0 0 0 0 0 0\n   8       1 sda1 100 0 2000 0 50 0 800 0 0 0 0\n 259       0 nvme0n1 5000 10 40000 50 3000 5 24000 30 0 100 80\n 259       1 nvme0n1p1 4000 0 30000 0 2000 0 16000 0 0 0 0\n   8      16 sdb 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n   7       0 loop0 0 0 0 0 0 0 0 0 0 0 0\n' > ds0
}
fakemp() {
printf 'cpu  300 10 150 3000 60 9 12 0 5 0\ncpu0 100 5 50 1000 20 3 4 0 2 0\ncpu1 200 5 100 2000 40 6 8 0 3 0\nintr 5000 1 2 3\nctxt 1\n' > st0
mount --bind st0 /proc/stat
printf '5000.25 4000.00\n' > up0
mount --bind up0 /proc/uptime
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        100        200   IO-APIC   1-edge      i8042\nNMI:          3          4   Non-maskable interrupts\n LOC:       1000       2000   Local timer interrupts\n' > intr0
mount --bind intr0 /proc/interrupts
printf '                    CPU0       CPU1\n          HI:          1          2\n       TIMER:        100        200\n      NET_RX:         10         20\n       SCHED:       5000       6000\n' > soft0
mount --bind soft0 /proc/softirqs
}
fakemp2() {
printf 'cpu  400 10 250 3200 70 12 18 0 5 0\ncpu0 150 5 90 1100 25 4 6 0 2 0\ncpu1 250 5 160 2100 45 8 12 0 3 0\nintr 5600 1 2 3\n' > st0
printf '5001.25 4001.00\n' > up0
printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0
printf '                    CPU0       CPU1\n          HI:          2          3\n       TIMER:        150        260\n      NET_RX:         15         25\n       SCHED:       5300       6400\n' > soft0
}
fakemp3() {
printf 'cpu  500 10 300 3300 80 15 20 0 5 0\ncpu0 200 5 120 1150 30 5 7 0 2 0\ncpu1 300 5 180 2150 50 10 13 0 3 0\nintr 6000 1 2 3\n' > st0
printf '5002.25 4002.00\n' > up0
}
fakemp
( sleep 0.5; printf '           CPU0       CPU1\n  0:         10          0   IO-APIC   2-edge      timer\n  1:        150        260   IO-APIC   1-edge      i8042\n  9:          1          1   IO-APIC   9-edge      acpi\nNMI:          5          6   Non-maskable interrupts\n LOC:       1500       2600   Local timer interrupts\n' > intr0 ) &
bb mpstat -I CPU 1 1 | sed -E 's/[0-9]{2}:[0-9]{2}:[0-9]{2}/TIME/' | sed 1d
wait
EOS
