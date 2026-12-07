## vmstat one report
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
bb vmstat; echo "rc=$?"
EOS
## vmstat -n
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
bb vmstat -n; echo "rc=$?"
EOS
## vmstat with an interval and a count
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
( sleep 0.5; fakevm2 ) &
bb vmstat 1 2
wait
EOS
## vmstat interval shows rates per second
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
( sleep 0.5; fakevm2 ) &
bb vmstat 2 2
wait
EOS
## vmstat count zero is one report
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
bb vmstat 0 0
EOS
## vmstat interval zero repeated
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
bb vmstat 0 3
EOS
## vmstat header is repeated on a full screen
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
bb vmstat 0 50 | grep -c '^procs'
bb vmstat -n 0 50 | grep -c '^procs'
EOS
## vmstat header repeated at the terminal height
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
LINES=10 bb vmstat 0 20 | grep -c '^procs'
LINES=3 bb vmstat 0 20 | grep -c '^procs'
LINES=4 bb vmstat 0 20 | grep -c '^procs'
EOS
## vmstat bad interval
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
bb vmstat x; echo "rc=$?"
EOS
## vmstat bad count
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
bb vmstat 0 x; echo "rc=$?"
EOS
## vmstat negative interval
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
bb vmstat -- -1; echo "rc=$?"
EOS
## vmstat bad option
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
bb vmstat -x 2>&1 | head -2 | sed 's/BusyBox.*/BANNER/'
EOS
## vmstat cpu columns add up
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
( sleep 0.5; fakevm2 ) &
bb vmstat 1 2 | tail -1
wait
EOS
## vmstat no cpu activity gives zero percents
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
bb vmstat 0 2 | tail -1
EOS
## vmstat idle only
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
( sleep 0.5; printf 'cpu  100 10 50 2000 20 3 4 5 6 7\nintr 5000\nctxt 123456\nprocs_running 1\nprocs_blocked 0\n' > st0 ) &
bb vmstat 1 2 | tail -1
wait
EOS
## vmstat counters that went backwards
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
( sleep 0.5; printf 'cpu  50 5 25 900 10 1 2 2 3 3\nintr 100\nctxt 5\nprocs_running 1\nprocs_blocked 0\n' > st0; printf 'pswpin 1\npswpout 1\npgpgin 1\npgpgout 1\n' > vm0 ) &
bb vmstat 1 2 | tail -1
wait
EOS
## vmstat counters that wrapped at 32 bits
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\nintr 4294967000\nctxt 4294967000\nprocs_running 1\nprocs_blocked 0\n' > st1
mount --bind st1 /proc/stat
( sleep 0.5; printf 'cpu  100 10 50 1000 20 3 4 5 6 7\nintr 8589934000\nctxt 8589934500\nprocs_running 1\nprocs_blocked 0\n' > st1 ) &
bb vmstat 1 2 | tail -1
wait
EOS
## vmstat large values are scaled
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
( sleep 0.5; printf 'cpu  100 10 50 1000 20 3 4 5 6 7\nintr 50000000\nctxt 9999999999\nprocs_running 1\nprocs_blocked 0\n' > st0; printf 'pswpin 99999\npswpout 8888888\npgpgin 777777777\npgpgout 66666666666\n' > vm0 ) &
bb vmstat 1 2 | tail -1
wait
EOS
## vmstat memory columns that overflow shrink the next ones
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
printf 'MemTotal: 1 kB\nMemFree: 4444444444 kB\nBuffers: 1029788 kB\nCached: 8602060 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\nSReclaimable: 0 kB\n' > mi1
mount --bind mi1 /proc/meminfo
bb vmstat -n
EOS
## vmstat swap used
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
printf 'MemFree: 5 kB\nSwapTotal: 10 kB\nSwapFree: 4 kB\n' > mi1
mount --bind mi1 /proc/meminfo
bb vmstat -n | tail -1
EOS
## vmstat swap free larger than total wraps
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
printf 'MemFree: 5 kB\nSwapTotal: 4 kB\nSwapFree: 10 kB\n' > mi1
mount --bind mi1 /proc/meminfo
bb vmstat -n | tail -1
EOS
## vmstat running processes zero stays zero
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
printf 'cpu  1 1 1 1 1 1 1 1 1 1\nprocs_running 0\nprocs_blocked 0\n' > st1
mount --bind st1 /proc/stat
bb vmstat -n | tail -1
EOS
## vmstat missing fields in /proc/stat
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
printf 'cpu  1 2 3\nctxt 5\n' > st1
mount --bind st1 /proc/stat
bb vmstat -n | tail -1
EOS
## vmstat empty files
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
: > st1
mount --bind st1 /proc/stat
mount --bind st1 /proc/vmstat
mount --bind st1 /proc/meminfo
bb vmstat -n
EOS
## vmstat meminfo label cases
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
printf 'MemFree:100 kB\nBuffers :  7 kB\n: 5\nCached:abc\nSReclaimable:  1 kB\nverylonglabelverylonglabelverylonglabel: 4 kB\n' > mi1
mount --bind mi1 /proc/meminfo
bb vmstat -n | tail -1
EOS
## vmstat the header text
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
bb vmstat | head -2 | od -c | head -12
EOS
## vmstat the line width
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
fakevm() {
printf 'cpu  100 10 50 1000 20 3 4 5 6 7\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 5000 1 2 3\nctxt 123456\nbtime 1\nprocesses 99\nprocs_running 3\nprocs_blocked 2\n' > st0
mount --bind st0 /proc/stat
printf 'nr_free_pages 1\npswpin 10\npswpout 20\npgpgin 3000\npgpgout 4000\npgfault 1\n' > vm0
mount --bind vm0 /proc/vmstat
printf 'MemTotal:       16000000 kB\nMemFree:         8000000 kB\nBuffers:           50000 kB\nCached:          3000000 kB\nSwapCached:            0 kB\nSwapTotal:       2000000 kB\nSwapFree:        1500000 kB\nSReclaimable:     200000 kB\n' > mi0
mount --bind mi0 /proc/meminfo
}
fakevm2() {
printf 'cpu  200 20 100 1100 50 6 8 5 10 8\ncpu0 50 5 25 500 10 1 2 3 3 3\nintr 9000 1 2 3\nctxt 223456\nprocs_running 1\nprocs_blocked 0\n' > st0
printf 'nr_free_pages 1\npswpin 100\npswpout 220\npgpgin 93000\npgpgout 4400000\n' > vm0
printf 'MemTotal:       16000000 kB\nMemFree:         7000000 kB\nBuffers:           60000 kB\nCached:          3100000 kB\nSwapTotal:       2000000 kB\nSwapFree:        1400000 kB\nSReclaimable:     300000 kB\n' > mi0
}
fakevm
bb vmstat | tail -1 | awk '{ print length($0) }'
EOS
