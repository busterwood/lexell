## ipcrm no arguments
bb ipcrm; echo "rc=$?"
## ipcrm remove shm by id
id=$(ipcmk -M 4096 | sed 's/.*: //'); bb ipcrm -m $id; echo "rc=$?"; bb ipcrm -m $id 2>&1 | sed "s/$id/ID/"; echo "rc=$?"
## ipcrm remove msg by id
id=$(ipcmk -Q | sed 's/.*: //'); bb ipcrm -q $id; echo "rc=$?"; bb ipcrm -q $id 2>&1 | sed "s/$id/ID/"; echo "rc=$?"
## ipcrm remove sem by id
id=$(ipcmk -S 1 | sed 's/.*: //'); bb ipcrm -s $id; echo "rc=$?"; bb ipcrm -s $id 2>&1 | sed "s/$id/ID/"; echo "rc=$?"
## ipcrm remove shm by key
id=$(ipcmk -M 4096 | sed 's/.*: //'); key=$(ipcs -m | awk -v i=$id '$2==i{print $1}'); bb ipcrm -M $key; echo "rc=$?"; ipcs -m | grep -c " $id "
## ipcrm key zero is illegal
bb ipcrm -M 0; echo "rc=$?"
## ipcrm key zero for queue
bb ipcrm -Q 0; echo "rc=$?"
## ipcrm key zero for semaphore
bb ipcrm -S 0; echo "rc=$?"
## ipcrm key not found
bb ipcrm -Q 0x7ffffff1; echo "rc=$?"
## ipcrm key not found shm
bb ipcrm -M 0x7ffffff2; echo "rc=$?"
## ipcrm key not found sem
bb ipcrm -S 0x7ffffff3; echo "rc=$?"
## ipcrm key not a number
bb ipcrm -M zz; echo "rc=$?"
## ipcrm id not a number
bb ipcrm -m zz; echo "rc=$?"
## ipcrm id invalid
bb ipcrm -m 99999999; echo "rc=$?"
## ipcrm id invalid queue
bb ipcrm -q 99999999; echo "rc=$?"
## ipcrm id invalid sem
bb ipcrm -s 99999999; echo "rc=$?"
## ipcrm several errors counted
bb ipcrm -m 99999999 -q 99999999 -s 99999999; echo "rc=$?"
## ipcrm negative id
bb ipcrm -m -- -1; echo "rc=$?"
## ipcrm legacy shm
id=$(ipcmk -M 4096 | sed 's/.*: //'); bb ipcrm shm $id; echo "rc=$?"
## ipcrm legacy msg
id=$(ipcmk -Q | sed 's/.*: //'); bb ipcrm msg $id; echo "rc=$?"
## ipcrm legacy sem
id=$(ipcmk -S 1 | sed 's/.*: //'); bb ipcrm sem $id; echo "rc=$?"
## ipcrm legacy several ids
a=$(ipcmk -Q | sed 's/.*: //'); b=$(ipcmk -Q | sed 's/.*: //'); bb ipcrm msg $a $b; echo "rc=$?"
## ipcrm legacy missing id
bb ipcrm shm; echo "rc=$?"
## ipcrm legacy bad id
bb ipcrm shm abc; echo "rc=$?"
## ipcrm legacy unknown id
bb ipcrm msg 99999999; echo "rc=$?"
## ipcrm legacy mixed
id=$(ipcmk -Q | sed 's/.*: //'); bb ipcrm msg abc $id; echo "rc=$?"
## ipcrm legacy huge id
bb ipcrm shm 4294967296; echo "rc=$?"
## ipcrm leftover operand
bb ipcrm -m 99999999 extra; echo "rc=$?"
## ipcrm only an operand
bb ipcrm extra; echo "rc=$?"
## ipcrm bad option
bb ipcrm -z; echo "rc=$?"
## ipcrm missing option argument
bb ipcrm -m; echo "rc=$?"
## ipcrm --help
bb ipcrm --help; echo "rc=$?"
## ipcrm remove shm by a key with bit 31 set (key_t is a 32-bit int)
python3 -c "import ctypes; l=ctypes.CDLL(None); print(l.shmget(ctypes.c_int(0x9abcdef0 - (1<<32)), 4096, 0o1600) >= 0)"; bb ipcrm -M 0x9abcdef0; echo "rc=$?"; ipcs -m | grep -c '^0x9abcdef0 '
## ipcrm key that truncates to zero is illegal
bb ipcrm -M 0x100000000; echo "rc=$?"
## ipcrm missing key above 31 bits
bb ipcrm -S 0x80000001; echo "rc=$?"
