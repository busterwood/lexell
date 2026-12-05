## top shows the process list [size=100x12]
$ mkdir -p fp; printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\n' > fp/stat; printf 'MemTotal: 16000000 kB\nMemFree: 4000000 kB\nShmem: 2000 kB\nBuffers: 500000 kB\nCached: 2000000 kB\nSwapTotal: 2000000 kB\nSwapFree: 1500000 kB\nSlab: 300000 kB\n' > fp/meminfo; printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg; while read pid pp cm st ut sy rss; do mkdir -p fp/$pid; printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0\n' $pid $cm $st $pp $ut $sy $rss > fp/$pid/stat; printf '/bin/%s\0' $cm > fp/$pid/cmdline; printf '00400000-00500000 r-xp 0 08:01 1 /bin/x\nSize: 1024 kB\nRss: 100 kB\nShared_Clean: 10 kB\nShared_Dirty: 20 kB\nPrivate_Clean: 30 kB\nPrivate_Dirty: 40 kB\n00600000-00700000 rw-p 0 08:01 1 /bin/x\nSize: 2048 kB\nRss: 200 kB\nShared_Clean: 11 kB\nShared_Dirty: 21 kB\nPrivate_Clean: 31 kB\nPrivate_Dirty: 41 kB\n' > fp/$pid/smaps; done <<< $'1 0 init S 10 5 4000\n20 1 bash S 100 50 30000\n300 20 sleeper R 5000 1000 123456\n400 20 alpha S 7 7 777\n500 20 omega S 70000 1 99'
run export -f bb; unshare -rpfm --mount-proc bash -c 'mount --bind fp /proc; bb top -d 100'
sleep 1
snap
keys q
wait
snap
## top sorts by memory with m [size=100x12]
$ mkdir -p fp; printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\n' > fp/stat; printf 'MemTotal: 16000000 kB\nMemFree: 4000000 kB\nShmem: 2000 kB\nBuffers: 500000 kB\nCached: 2000000 kB\nSwapTotal: 2000000 kB\nSwapFree: 1500000 kB\nSlab: 300000 kB\n' > fp/meminfo; printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg; while read pid pp cm st ut sy rss; do mkdir -p fp/$pid; printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0\n' $pid $cm $st $pp $ut $sy $rss > fp/$pid/stat; printf '/bin/%s\0' $cm > fp/$pid/cmdline; printf '00400000-00500000 r-xp 0 08:01 1 /bin/x\nSize: 1024 kB\nRss: 100 kB\nShared_Clean: 10 kB\nShared_Dirty: 20 kB\nPrivate_Clean: 30 kB\nPrivate_Dirty: 40 kB\n00600000-00700000 rw-p 0 08:01 1 /bin/x\nSize: 2048 kB\nRss: 200 kB\nShared_Clean: 11 kB\nShared_Dirty: 21 kB\nPrivate_Clean: 31 kB\nPrivate_Dirty: 41 kB\n' > fp/$pid/smaps; done <<< $'1 0 init S 10 5 4000\n20 1 bash S 100 50 30000\n300 20 sleeper R 5000 1000 123456\n400 20 alpha S 7 7 777\n500 20 omega S 70000 1 99'
run export -f bb; unshare -rpfm --mount-proc bash -c 'mount --bind fp /proc; bb top -d 100'
sleep 1
keys m
sleep 0.5
snap
keys q
wait
## top sorts by pid with n [size=100x12]
$ mkdir -p fp; printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\n' > fp/stat; printf 'MemTotal: 16000000 kB\nMemFree: 4000000 kB\nShmem: 2000 kB\nBuffers: 500000 kB\nCached: 2000000 kB\nSwapTotal: 2000000 kB\nSwapFree: 1500000 kB\nSlab: 300000 kB\n' > fp/meminfo; printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg; while read pid pp cm st ut sy rss; do mkdir -p fp/$pid; printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0\n' $pid $cm $st $pp $ut $sy $rss > fp/$pid/stat; printf '/bin/%s\0' $cm > fp/$pid/cmdline; printf '00400000-00500000 r-xp 0 08:01 1 /bin/x\nSize: 1024 kB\nRss: 100 kB\nShared_Clean: 10 kB\nShared_Dirty: 20 kB\nPrivate_Clean: 30 kB\nPrivate_Dirty: 40 kB\n00600000-00700000 rw-p 0 08:01 1 /bin/x\nSize: 2048 kB\nRss: 200 kB\nShared_Clean: 11 kB\nShared_Dirty: 21 kB\nPrivate_Clean: 31 kB\nPrivate_Dirty: 41 kB\n' > fp/$pid/smaps; done <<< $'1 0 init S 10 5 4000\n20 1 bash S 100 50 30000\n300 20 sleeper R 5000 1000 123456\n400 20 alpha S 7 7 777\n500 20 omega S 70000 1 99'
run export -f bb; unshare -rpfm --mount-proc bash -c 'mount --bind fp /proc; bb top -d 100'
sleep 1
keys n
sleep 0.5
snap
keys q
wait
## top sorts by time with t then reverses with r [size=100x12]
$ mkdir -p fp; printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\n' > fp/stat; printf 'MemTotal: 16000000 kB\nMemFree: 4000000 kB\nShmem: 2000 kB\nBuffers: 500000 kB\nCached: 2000000 kB\nSwapTotal: 2000000 kB\nSwapFree: 1500000 kB\nSlab: 300000 kB\n' > fp/meminfo; printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg; while read pid pp cm st ut sy rss; do mkdir -p fp/$pid; printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0\n' $pid $cm $st $pp $ut $sy $rss > fp/$pid/stat; printf '/bin/%s\0' $cm > fp/$pid/cmdline; printf '00400000-00500000 r-xp 0 08:01 1 /bin/x\nSize: 1024 kB\nRss: 100 kB\nShared_Clean: 10 kB\nShared_Dirty: 20 kB\nPrivate_Clean: 30 kB\nPrivate_Dirty: 40 kB\n00600000-00700000 rw-p 0 08:01 1 /bin/x\nSize: 2048 kB\nRss: 200 kB\nShared_Clean: 11 kB\nShared_Dirty: 21 kB\nPrivate_Clean: 31 kB\nPrivate_Dirty: 41 kB\n' > fp/$pid/smaps; done <<< $'1 0 init S 10 5 4000\n20 1 bash S 100 50 30000\n300 20 sleeper R 5000 1000 123456\n400 20 alpha S 7 7 777\n500 20 omega S 70000 1 99'
run export -f bb; unshare -rpfm --mount-proc bash -c 'mount --bind fp /proc; bb top -d 100'
sleep 1
keys t
sleep 0.5
snap
keys r
sleep 0.3
snap
keys q
wait
## top toggles per cpu lines with 1 [size=100x12]
$ mkdir -p fp; printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\n' > fp/stat; printf 'MemTotal: 16000000 kB\nMemFree: 4000000 kB\nShmem: 2000 kB\nBuffers: 500000 kB\nCached: 2000000 kB\nSwapTotal: 2000000 kB\nSwapFree: 1500000 kB\nSlab: 300000 kB\n' > fp/meminfo; printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg; while read pid pp cm st ut sy rss; do mkdir -p fp/$pid; printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0\n' $pid $cm $st $pp $ut $sy $rss > fp/$pid/stat; printf '/bin/%s\0' $cm > fp/$pid/cmdline; printf '00400000-00500000 r-xp 0 08:01 1 /bin/x\nSize: 1024 kB\nRss: 100 kB\nShared_Clean: 10 kB\nShared_Dirty: 20 kB\nPrivate_Clean: 30 kB\nPrivate_Dirty: 40 kB\n00600000-00700000 rw-p 0 08:01 1 /bin/x\nSize: 2048 kB\nRss: 200 kB\nShared_Clean: 11 kB\nShared_Dirty: 21 kB\nPrivate_Clean: 31 kB\nPrivate_Dirty: 41 kB\n' > fp/$pid/smaps; done <<< $'1 0 init S 10 5 4000\n20 1 bash S 100 50 30000\n300 20 sleeper R 5000 1000 123456\n400 20 alpha S 7 7 777\n500 20 omega S 70000 1 99'
run export -f bb; unshare -rpfm --mount-proc bash -c 'mount --bind fp /proc; bb top -d 100'
sleep 1
keys 1
sleep 0.5
snap
keys 1
sleep 0.5
snap
keys q
wait
## top scrolls with the arrow keys [size=80x8]
$ mkdir -p fp; printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\n' > fp/stat; printf 'MemTotal: 16000000 kB\nMemFree: 4000000 kB\nShmem: 2000 kB\nBuffers: 500000 kB\nCached: 2000000 kB\nSwapTotal: 2000000 kB\nSwapFree: 1500000 kB\nSlab: 300000 kB\n' > fp/meminfo; printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg; while read pid pp cm st ut sy rss; do mkdir -p fp/$pid; printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0\n' $pid $cm $st $pp $ut $sy $rss > fp/$pid/stat; printf '/bin/%s\0' $cm > fp/$pid/cmdline; printf '00400000-00500000 r-xp 0 08:01 1 /bin/x\nSize: 1024 kB\nRss: 100 kB\nShared_Clean: 10 kB\nShared_Dirty: 20 kB\nPrivate_Clean: 30 kB\nPrivate_Dirty: 40 kB\n00600000-00700000 rw-p 0 08:01 1 /bin/x\nSize: 2048 kB\nRss: 200 kB\nShared_Clean: 11 kB\nShared_Dirty: 21 kB\nPrivate_Clean: 31 kB\nPrivate_Dirty: 41 kB\n' > fp/$pid/smaps; done <<< $'1 0 init S 10 5 4000\n20 1 bash S 100 50 30000\n300 20 sleeper R 5000 1000 123456\n400 20 alpha S 7 7 777\n500 20 omega S 70000 1 99'
run export -f bb; unshare -rpfm --mount-proc bash -c 'mount --bind fp /proc; bb top -d 100'
sleep 1
keys Down Down
sleep 0.3
snap
keys End
sleep 0.3
snap
keys Home
sleep 0.3
snap
keys q
wait
## top shows the memory view with s and cycles the sort field [size=100x12]
$ mkdir -p fp; printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\n' > fp/stat; printf 'MemTotal: 16000000 kB\nMemFree: 4000000 kB\nShmem: 2000 kB\nBuffers: 500000 kB\nCached: 2000000 kB\nSwapTotal: 2000000 kB\nSwapFree: 1500000 kB\nSlab: 300000 kB\n' > fp/meminfo; printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg; while read pid pp cm st ut sy rss; do mkdir -p fp/$pid; printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0\n' $pid $cm $st $pp $ut $sy $rss > fp/$pid/stat; printf '/bin/%s\0' $cm > fp/$pid/cmdline; printf '00400000-00500000 r-xp 0 08:01 1 /bin/x\nSize: 1024 kB\nRss: 100 kB\nShared_Clean: 10 kB\nShared_Dirty: 20 kB\nPrivate_Clean: 30 kB\nPrivate_Dirty: 40 kB\n00600000-00700000 rw-p 0 08:01 1 /bin/x\nSize: 2048 kB\nRss: 200 kB\nShared_Clean: 11 kB\nShared_Dirty: 21 kB\nPrivate_Clean: 31 kB\nPrivate_Dirty: 41 kB\n' > fp/$pid/smaps; done <<< $'1 0 init S 10 5 4000\n20 1 bash S 100 50 30000\n300 20 sleeper R 5000 1000 123456\n400 20 alpha S 7 7 777\n500 20 omega S 70000 1 99'
run export -f bb; unshare -rpfm --mount-proc bash -c 'mount --bind fp /proc; bb top -d 100'
sleep 1
keys s
sleep 0.6
snap
keys s
sleep 0.6
snap
keys S
sleep 0.6
snap
keys r
sleep 0.3
snap
keys q
wait
## top -m starts in the memory view [size=100x12]
$ mkdir -p fp; printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\n' > fp/stat; printf 'MemTotal: 16000000 kB\nMemFree: 4000000 kB\nShmem: 2000 kB\nBuffers: 500000 kB\nCached: 2000000 kB\nSwapTotal: 2000000 kB\nSwapFree: 1500000 kB\nSlab: 300000 kB\n' > fp/meminfo; printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg; while read pid pp cm st ut sy rss; do mkdir -p fp/$pid; printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0\n' $pid $cm $st $pp $ut $sy $rss > fp/$pid/stat; printf '/bin/%s\0' $cm > fp/$pid/cmdline; printf '00400000-00500000 r-xp 0 08:01 1 /bin/x\nSize: 1024 kB\nRss: 100 kB\nShared_Clean: 10 kB\nShared_Dirty: 20 kB\nPrivate_Clean: 30 kB\nPrivate_Dirty: 40 kB\n00600000-00700000 rw-p 0 08:01 1 /bin/x\nSize: 2048 kB\nRss: 200 kB\nShared_Clean: 11 kB\nShared_Dirty: 21 kB\nPrivate_Clean: 31 kB\nPrivate_Dirty: 41 kB\n' > fp/$pid/smaps; done <<< $'1 0 init S 10 5 4000\n20 1 bash S 100 50 30000\n300 20 sleeper R 5000 1000 123456\n400 20 alpha S 7 7 777\n500 20 omega S 70000 1 99'
run export -f bb; unshare -rpfm --mount-proc bash -c 'mount --bind fp /proc; bb top -m -d 100'
sleep 1
snap
keys q
wait
## top quits with Ctrl-C [size=100x12]
$ mkdir -p fp; printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\n' > fp/stat; printf 'MemTotal: 16000000 kB\nMemFree: 4000000 kB\nShmem: 2000 kB\nBuffers: 500000 kB\nCached: 2000000 kB\nSwapTotal: 2000000 kB\nSwapFree: 1500000 kB\nSlab: 300000 kB\n' > fp/meminfo; printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg; while read pid pp cm st ut sy rss; do mkdir -p fp/$pid; printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0\n' $pid $cm $st $pp $ut $sy $rss > fp/$pid/stat; printf '/bin/%s\0' $cm > fp/$pid/cmdline; printf '00400000-00500000 r-xp 0 08:01 1 /bin/x\nSize: 1024 kB\nRss: 100 kB\nShared_Clean: 10 kB\nShared_Dirty: 20 kB\nPrivate_Clean: 30 kB\nPrivate_Dirty: 40 kB\n00600000-00700000 rw-p 0 08:01 1 /bin/x\nSize: 2048 kB\nRss: 200 kB\nShared_Clean: 11 kB\nShared_Dirty: 21 kB\nPrivate_Clean: 31 kB\nPrivate_Dirty: 41 kB\n' > fp/$pid/smaps; done <<< $'1 0 init S 10 5 4000\n20 1 bash S 100 50 30000\n300 20 sleeper R 5000 1000 123456\n400 20 alpha S 7 7 777\n500 20 omega S 70000 1 99'
run export -f bb; unshare -rpfm --mount-proc bash -c 'mount --bind fp /proc; bb top -d 100'
sleep 1
keys C-c
wait
snap
## top in a terminal that is too short only sleeps [size=100x4]
$ mkdir -p fp; printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\n' > fp/stat; printf 'MemTotal: 16000000 kB\nMemFree: 4000000 kB\nShmem: 2000 kB\nBuffers: 500000 kB\nCached: 2000000 kB\nSwapTotal: 2000000 kB\nSwapFree: 1500000 kB\nSlab: 300000 kB\n' > fp/meminfo; printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg; while read pid pp cm st ut sy rss; do mkdir -p fp/$pid; printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0\n' $pid $cm $st $pp $ut $sy $rss > fp/$pid/stat; printf '/bin/%s\0' $cm > fp/$pid/cmdline; printf '00400000-00500000 r-xp 0 08:01 1 /bin/x\nSize: 1024 kB\nRss: 100 kB\nShared_Clean: 10 kB\nShared_Dirty: 20 kB\nPrivate_Clean: 30 kB\nPrivate_Dirty: 40 kB\n00600000-00700000 rw-p 0 08:01 1 /bin/x\nSize: 2048 kB\nRss: 200 kB\nShared_Clean: 11 kB\nShared_Dirty: 21 kB\nPrivate_Clean: 31 kB\nPrivate_Dirty: 41 kB\n' > fp/$pid/smaps; done <<< $'1 0 init S 10 5 4000\n20 1 bash S 100 50 30000\n300 20 sleeper R 5000 1000 123456\n400 20 alpha S 7 7 777\n500 20 omega S 70000 1 99'
run export -f bb; unshare -rpfm --mount-proc bash -c 'mount --bind fp /proc; bb top -d 100'
sleep 1
snap
keys q
wait
## top redraws after the interval [size=100x12]
$ mkdir -p fp; printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\n' > fp/stat; printf 'MemTotal: 16000000 kB\nMemFree: 4000000 kB\nShmem: 2000 kB\nBuffers: 500000 kB\nCached: 2000000 kB\nSwapTotal: 2000000 kB\nSwapFree: 1500000 kB\nSlab: 300000 kB\n' > fp/meminfo; printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg; while read pid pp cm st ut sy rss; do mkdir -p fp/$pid; printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0\n' $pid $cm $st $pp $ut $sy $rss > fp/$pid/stat; printf '/bin/%s\0' $cm > fp/$pid/cmdline; printf '00400000-00500000 r-xp 0 08:01 1 /bin/x\nSize: 1024 kB\nRss: 100 kB\nShared_Clean: 10 kB\nShared_Dirty: 20 kB\nPrivate_Clean: 30 kB\nPrivate_Dirty: 40 kB\n00600000-00700000 rw-p 0 08:01 1 /bin/x\nSize: 2048 kB\nRss: 200 kB\nShared_Clean: 11 kB\nShared_Dirty: 21 kB\nPrivate_Clean: 31 kB\nPrivate_Dirty: 41 kB\n' > fp/$pid/smaps; done <<< $'1 0 init S 10 5 4000\n20 1 bash S 100 50 30000\n300 20 sleeper R 5000 1000 123456\n400 20 alpha S 7 7 777\n500 20 omega S 70000 1 99'
run export -f bb; unshare -rpfm --mount-proc bash -c 'mount --bind fp /proc; bb top -d 1'
sleep 1
sleep 1.3
snap
keys q
wait
## top -n 1 exits by itself [size=100x12]
$ mkdir -p fp; printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\n' > fp/stat; printf 'MemTotal: 16000000 kB\nMemFree: 4000000 kB\nShmem: 2000 kB\nBuffers: 500000 kB\nCached: 2000000 kB\nSwapTotal: 2000000 kB\nSwapFree: 1500000 kB\nSlab: 300000 kB\n' > fp/meminfo; printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg; while read pid pp cm st ut sy rss; do mkdir -p fp/$pid; printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0\n' $pid $cm $st $pp $ut $sy $rss > fp/$pid/stat; printf '/bin/%s\0' $cm > fp/$pid/cmdline; printf '00400000-00500000 r-xp 0 08:01 1 /bin/x\nSize: 1024 kB\nRss: 100 kB\nShared_Clean: 10 kB\nShared_Dirty: 20 kB\nPrivate_Clean: 30 kB\nPrivate_Dirty: 40 kB\n00600000-00700000 rw-p 0 08:01 1 /bin/x\nSize: 2048 kB\nRss: 200 kB\nShared_Clean: 11 kB\nShared_Dirty: 21 kB\nPrivate_Clean: 31 kB\nPrivate_Dirty: 41 kB\n' > fp/$pid/smaps; done <<< $'1 0 init S 10 5 4000\n20 1 bash S 100 50 30000\n300 20 sleeper R 5000 1000 123456\n400 20 alpha S 7 7 777\n500 20 omega S 70000 1 99'
run export -f bb; unshare -rpfm --mount-proc bash -c 'mount --bind fp /proc; bb top -n 1 -d 0.1'
sleep 1
wait
snap
## top SIGTERM restores the terminal and kills top with the signal [size=100x12]
$ mkdir -p fp; printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\n' > fp/stat; printf 'MemTotal: 16000000 kB\nMemFree: 4000000 kB\nShmem: 2000 kB\nBuffers: 500000 kB\nCached: 2000000 kB\nSwapTotal: 2000000 kB\nSwapFree: 1500000 kB\nSlab: 300000 kB\n' > fp/meminfo; printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg; while read pid pp cm st ut sy rss; do mkdir -p fp/$pid; printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0\n' $pid $cm $st $pp $ut $sy $rss > fp/$pid/stat; printf '/bin/%s\0' $cm > fp/$pid/cmdline; printf '00400000-00500000 r-xp 0 08:01 1 /bin/x\nSize: 1024 kB\nRss: 100 kB\nShared_Clean: 10 kB\nShared_Dirty: 20 kB\nPrivate_Clean: 30 kB\nPrivate_Dirty: 40 kB\n00600000-00700000 rw-p 0 08:01 1 /bin/x\nSize: 2048 kB\nRss: 200 kB\nShared_Clean: 11 kB\nShared_Dirty: 21 kB\nPrivate_Clean: 31 kB\nPrivate_Dirty: 41 kB\n' > fp/$pid/smaps; done <<< $'1 0 init S 10 5 4000\n20 1 bash S 100 50 30000\n300 20 sleeper R 5000 1000 123456\n400 20 alpha S 7 7 777\n500 20 omega S 70000 1 99'
run export -f bb; unshare -rpfm --mount-proc bash -c 'mount --bind fp /proc; bb top -d 100'; r=$?; stty -a | grep -ow -e -icanon -e icanon -e -echo -e echo | tr '\n' ' '; echo; (exit $r)
sleep 1
snap
signal TERM top
wait
snap
## top SIGHUP (terminal gone) restores the terminal and kills top [size=100x12]
$ mkdir -p fp; printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\n' > fp/stat; printf 'MemTotal: 16000000 kB\nMemFree: 4000000 kB\nShmem: 2000 kB\nBuffers: 500000 kB\nCached: 2000000 kB\nSwapTotal: 2000000 kB\nSwapFree: 1500000 kB\nSlab: 300000 kB\n' > fp/meminfo; printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg; while read pid pp cm st ut sy rss; do mkdir -p fp/$pid; printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0\n' $pid $cm $st $pp $ut $sy $rss > fp/$pid/stat; printf '/bin/%s\0' $cm > fp/$pid/cmdline; printf '00400000-00500000 r-xp 0 08:01 1 /bin/x\nSize: 1024 kB\nRss: 100 kB\nShared_Clean: 10 kB\nShared_Dirty: 20 kB\nPrivate_Clean: 30 kB\nPrivate_Dirty: 40 kB\n00600000-00700000 rw-p 0 08:01 1 /bin/x\nSize: 2048 kB\nRss: 200 kB\nShared_Clean: 11 kB\nShared_Dirty: 21 kB\nPrivate_Clean: 31 kB\nPrivate_Dirty: 41 kB\n' > fp/$pid/smaps; done <<< $'1 0 init S 10 5 4000\n20 1 bash S 100 50 30000\n300 20 sleeper R 5000 1000 123456\n400 20 alpha S 7 7 777\n500 20 omega S 70000 1 99'
run export -f bb; unshare -rpfm --mount-proc bash -c 'mount --bind fp /proc; bb top -d 100'; r=$?; stty -a | grep -ow -e -icanon -e icanon -e -echo -e echo | tr '\n' ' '; echo; (exit $r)
sleep 1
snap
signal HUP top
wait
snap
## top SIGINT while showing memory: terminal restored, killed by it [size=100x12]
$ mkdir -p fp; printf 'cpu  1000 100 500 8000 200 50 25 0 0 0\ncpu0 600 60 300 4000 100 30 15 0 0 0\ncpu1 400 40 200 4000 100 20 10 0 0 0\n' > fp/stat; printf 'MemTotal: 16000000 kB\nMemFree: 4000000 kB\nShmem: 2000 kB\nBuffers: 500000 kB\nCached: 2000000 kB\nSwapTotal: 2000000 kB\nSwapFree: 1500000 kB\nSlab: 300000 kB\n' > fp/meminfo; printf '0.10 0.20 0.30 2/345 6789\n' > fp/loadavg; while read pid pp cm st ut sy rss; do mkdir -p fp/$pid; printf '%s (%s) %s %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 1000000 %s 0 0 0 0 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0\n' $pid $cm $st $pp $ut $sy $rss > fp/$pid/stat; printf '/bin/%s\0' $cm > fp/$pid/cmdline; printf '00400000-00500000 r-xp 0 08:01 1 /bin/x\nSize: 1024 kB\nRss: 100 kB\nShared_Clean: 10 kB\nShared_Dirty: 20 kB\nPrivate_Clean: 30 kB\nPrivate_Dirty: 40 kB\n00600000-00700000 rw-p 0 08:01 1 /bin/x\nSize: 2048 kB\nRss: 200 kB\nShared_Clean: 11 kB\nShared_Dirty: 21 kB\nPrivate_Clean: 31 kB\nPrivate_Dirty: 41 kB\n' > fp/$pid/smaps; done <<< $'1 0 init S 10 5 4000\n20 1 bash S 100 50 30000\n300 20 sleeper R 5000 1000 123456\n400 20 alpha S 7 7 777\n500 20 omega S 70000 1 99'
run export -f bb; unshare -rpfm --mount-proc bash -c 'mount --bind fp /proc; bb top -d 100'; r=$?; stty -a | grep -ow -e -icanon -e icanon -e -echo -e echo | tr '\n' ' '; echo; (exit $r)
sleep 1
keys m
sleep 0.5
snap
signal INT top
wait
snap
