## wget progress bar on a terminal
$ seq 1 100000 > big; echo hello > small
run unshare -rn bash -c 'ip link set lo up; python3 -m http.server 8080 --bind 127.0.0.1 >/dev/null 2>&1 & for i in $(seq 100); do (exec 3<>/dev/tcp/127.0.0.1/8080) 2>/dev/null && break; sleep 0.05; done; "$BB_LINKS/wget" http://127.0.0.1:8080/big; echo rc=$?; kill %1; ls'
wait
sleep 0.3
snap
## wget progress bar on a narrow terminal [size=50x10]
$ seq 1 100000 > big; echo hello > small
run unshare -rn bash -c 'ip link set lo up; python3 -m http.server 8080 --bind 127.0.0.1 >/dev/null 2>&1 & for i in $(seq 100); do (exec 3<>/dev/tcp/127.0.0.1/8080) 2>/dev/null && break; sleep 0.05; done; "$BB_LINKS/wget" http://127.0.0.1:8080/big; echo rc=$?; kill %1; ls'
wait
sleep 0.3
snap
## wget progress bar on a wide terminal [size=120x10]
$ seq 1 100000 > big; echo hello > small
run unshare -rn bash -c 'ip link set lo up; python3 -m http.server 8080 --bind 127.0.0.1 >/dev/null 2>&1 & for i in $(seq 100); do (exec 3<>/dev/tcp/127.0.0.1/8080) 2>/dev/null && break; sleep 0.05; done; "$BB_LINKS/wget" http://127.0.0.1:8080/big; echo rc=$?; kill %1; ls'
wait
sleep 0.3
snap
## wget progress bar with the file name cut to 20 columns
$ seq 1 100000 > big; echo hello > small
run unshare -rn bash -c 'ip link set lo up; python3 -m http.server 8080 --bind 127.0.0.1 >/dev/null 2>&1 & for i in $(seq 100); do (exec 3<>/dev/tcp/127.0.0.1/8080) 2>/dev/null && break; sleep 0.05; done; "$BB_LINKS/wget" -O a_very_long_file_name_for_wget.txt http://127.0.0.1:8080/big; echo rc=$?; kill %1; ls'
wait
sleep 0.3
snap
## wget quiet on a terminal
$ seq 1 100000 > big; echo hello > small
run unshare -rn bash -c 'ip link set lo up; python3 -m http.server 8080 --bind 127.0.0.1 >/dev/null 2>&1 & for i in $(seq 100); do (exec 3<>/dev/tcp/127.0.0.1/8080) 2>/dev/null && break; sleep 0.05; done; "$BB_LINKS/wget" -q http://127.0.0.1:8080/big; echo rc=$?; kill %1; ls'
wait
sleep 0.3
snap
## wget writing to a terminal stdout
$ seq 1 100000 > big; echo hello > small
run unshare -rn bash -c 'ip link set lo up; python3 -m http.server 8080 --bind 127.0.0.1 >/dev/null 2>&1 & for i in $(seq 100); do (exec 3<>/dev/tcp/127.0.0.1/8080) 2>/dev/null && break; sleep 0.05; done; "$BB_LINKS/wget" -O - http://127.0.0.1:8080/small; echo rc=$?; kill %1; ls'
wait
sleep 0.3
snap
## wget terminal error message
$ seq 1 100000 > big; echo hello > small
run unshare -rn bash -c 'ip link set lo up; python3 -m http.server 8080 --bind 127.0.0.1 >/dev/null 2>&1 & for i in $(seq 100); do (exec 3<>/dev/tcp/127.0.0.1/8080) 2>/dev/null && break; sleep 0.05; done; "$BB_LINKS/wget" http://127.0.0.1:8080/nosuch; echo rc=$?; kill %1; ls'
wait
sleep 0.3
snap
