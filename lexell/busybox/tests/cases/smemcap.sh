## smemcap archives meminfo, version and the processes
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
mkdir -p fp/1 fp/22; cd fp
printf 'MemTotal: 1 kB\n' > meminfo; printf 'Linux version x\n' > version
printf '00400000-00401000 r-xp 00000000 08:01 12 /bin/x\nRss: 4 kB\n' > 1/smaps; printf 'init\0' > 1/cmdline; printf '1 (init) S 0 1 1\n' > 1/stat
: > 22/smaps; printf 'sh\0-c\0' > 22/cmdline; printf '22 (sh) R 1 22 22\n' > 22/stat
touch -d @1234567890 meminfo version 1/smaps 1/cmdline 1/stat 22/smaps 22/cmdline 22/stat
cd ..
mount --bind fp /proc
bb smemcap > out.tar; echo "rc=$?"
tar -tvf out.tar | sort -k6
od -c out.tar | head -30
EOS
## smemcap file sizes around the block size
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
mkdir -p fp/5; cd fp
head -c 511 /dev/zero | tr '\0' a > meminfo; head -c 512 /dev/zero | tr '\0' b > version
head -c 513 /dev/zero | tr '\0' c > 5/smaps; head -c 1024 /dev/zero | tr '\0' d > 5/cmdline; head -c 1025 /dev/zero | tr '\0' e > 5/stat
touch -d @1000 meminfo version 5/smaps 5/cmdline 5/stat
cd ..
mount --bind fp /proc
bb smemcap > out.tar; echo "rc=$?"
tar -tvf out.tar | sort -k6
tar -xOf out.tar 5/stat | wc -c
tar -xOf out.tar meminfo | wc -c
cksum < out.tar
EOS
## smemcap skips entries that are not numbers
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
mkdir -p fp/self fp/net fp/3; cd fp
printf 'a' > meminfo; printf 'b' > version; printf 'x' > self/smaps; printf 'y' > 3/smaps; printf 'z' > 3/cmdline; printf 'w' > 3/stat
touch -d @1000 meminfo version self/smaps 3/smaps 3/cmdline 3/stat
cd ..
mount --bind fp /proc
bb smemcap > out.tar; echo "rc=$?"
tar -tf out.tar | sort
EOS
## smemcap skips a process without readable files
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
mkdir -p fp/4 fp/6; cd fp
printf 'a' > meminfo; printf 'b' > version; printf 'c' > 6/cmdline
touch -d @1000 meminfo version 6/cmdline
cd ..
mount --bind fp /proc
bb smemcap > out.tar; echo "rc=$?"
tar -tvf out.tar | sort -k6
EOS
## smemcap names starting with a digit are processes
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
mkdir -p fp/7x; cd fp
printf 'a' > meminfo; printf 'b' > version; printf 'c' > 7x/smaps
touch -d @1000 meminfo version 7x/smaps
cd ..
mount --bind fp /proc
bb smemcap > out.tar; echo "rc=$?"
tar -tf out.tar | sort
EOS
## smemcap without meminfo and version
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
mkdir -p fp/8; cd fp
printf 'c' > 8/smaps
touch -d @1000 8/smaps
cd ..
mount --bind fp /proc
bb smemcap > out.tar; echo "rc=$?"
tar -tf out.tar | sort
EOS
## smemcap file modes and times in the headers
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
mkdir -p fp/9; cd fp
printf 'a' > meminfo; printf 'b' > version; printf 'c' > 9/smaps
chmod 640 meminfo; chmod 600 9/smaps; chmod 444 version
touch -d @4000000000 meminfo; touch -d @-5 version; touch -d @99999999999 9/smaps
cd ..
mount --bind fp /proc
bb smemcap > out.tar; echo "rc=$?"
tar -tvf out.tar --full-time | sort -k6 | sed -E 's/ +/ /g'
od -c out.tar | head -20
EOS
## smemcap writes the end of a pipe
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
mkdir -p fp/1; cd fp
printf 'a' > meminfo; printf 'b' > version; printf 'c' > 1/smaps
touch -d @1000 meminfo version 1/smaps
cd ..
mount --bind fp /proc
bb smemcap | tar -tf - | sort
EOS
## smemcap ignores arguments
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
mkdir -p fp/1; cd fp
printf 'a' > meminfo; printf 'b' > version
touch -d @1000 meminfo version
cd ..
mount --bind fp /proc
bb smemcap -x foo > out.tar; echo "rc=$?"
tar -tf out.tar | sort
EOS
## smemcap on the real /proc has the same member names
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
sleep 100 & sleep 0.2
bb smemcap | tar -tf - | grep -c '/smaps$'
bb smemcap | tar -tf - | grep -c '^meminfo$'
bb smemcap | tar -tf - | head -2
kill %1; wait 2>/dev/null
EOS
