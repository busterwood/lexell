## ipcs limits all
bb ipcs -l
## ipcs limits shm
bb ipcs -ml
## ipcs limits sem
bb ipcs -sl
## ipcs limits msg
bb ipcs -ql
## ipcs summary
bb ipcs -u | sed -E 's/(= |allocated |resident  |swapped   )[0-9]+/\1N/g; s/: [0-9]+ attempts\t[0-9]+/: N attempts\tN/'
## ipcs shm list
id=$(ipcmk -M 4096 | sed 's/.*: //'); bb ipcs -m | grep -E "^---|^key|$id" | tr -s ' ' | sed -E 's/^0x[0-9a-f]{8} /KEY /' | sed "s/ $id / ID /; s/ $USER / OWNER /; s/ $(id -un) / OWNER /"; ipcrm -m $id
## ipcs shm creator
id=$(ipcmk -M 4096 | sed 's/.*: //'); bb ipcs -mc | grep -E "^---|^shmid|^$id" | tr -s ' ' | sed -E 's/^0x[0-9a-f]{8} /KEY /' | sed -E "s/^$id /ID /; s/$(id -un)/OWNER/g; s/$(id -gn)/GROUP/g"; ipcrm -m $id
## ipcs shm pids
id=$(ipcmk -M 4096 | sed 's/.*: //'); bb ipcs -mp | grep -E "^---|^shmid|^$id" | tr -s ' ' | sed -E 's/^0x[0-9a-f]{8} /KEY /' | sed -E "s/^$id /ID /; s/$(id -un)/OWNER/g; s/ [0-9]+ [0-9]+ ?$/ PIDS/"; ipcrm -m $id
## ipcs shm times
id=$(ipcmk -M 4096 | sed 's/.*: //'); bb ipcs -mt | grep -E "^---|^shmid|^$id" | tr -s ' ' | sed -E 's/^0x[0-9a-f]{8} /KEY /' | sed -E "s/^$id /ID /; s/$(id -un)/OWNER/g; s/[A-Z][a-z]{2} [0-9 ]{2} [0-9:]{8}/TIME/g"; ipcrm -m $id
## ipcs shm -i
id=$(ipcmk -M 4096 | sed 's/.*: //'); bb ipcs -m -i $id | sed -E "s/shmid=$id/shmid=ID/; s/(uid|gid|cuid|cgid|lpid|cpid)=[0-9]+/\1=N/g; s/_time=[A-Za-z]{3} .*/_time=TIME/"; ipcrm -m $id
## ipcs shm -i bad id
bb ipcs -m -i 99999999; echo "rc=$?"
## ipcs sem list
id=$(ipcmk -S 3 | sed 's/.*: //'); bb ipcs -s | grep -E "^---|^key|$id" | tr -s ' ' | sed -E 's/^0x[0-9a-f]{8} /KEY /' | sed "s/ $id / ID /; s/$(id -un)/OWNER/"; ipcrm -s $id
## ipcs sem creator
id=$(ipcmk -S 2 | sed 's/.*: //'); bb ipcs -sc | grep -E "^---|^semid|^$id" | tr -s ' ' | sed -E 's/^0x[0-9a-f]{8} /KEY /' | sed -E "s/^$id /ID /; s/$(id -un)/OWNER/g; s/$(id -gn)/GROUP/g"; ipcrm -s $id
## ipcs sem times
id=$(ipcmk -S 2 | sed 's/.*: //'); bb ipcs -st | grep -E "^---|^shmid|^$id" | tr -s ' ' | sed -E 's/^0x[0-9a-f]{8} /KEY /' | sed -E "s/^$id /ID /; s/$(id -un)/OWNER/g; s/[A-Z][a-z]{2} [A-Z][a-z]{2} [0-9 ]{2} [0-9:]{8} [0-9]{4}/TIME/g"; ipcrm -s $id
## ipcs sem pids prints nothing for pid format
bb ipcs -sp | head -3
## ipcs sem -i
id=$(ipcmk -S 3 | sed 's/.*: //'); bb ipcs -s -i $id | sed -E "s/semid=$id/semid=ID/; s/(uid|gid|cuid|cgid)=[0-9]+/\1=N/g; s/time = .*/time = TIME/"; ipcrm -s $id
## ipcs sem -i bad id
bb ipcs -s -i 99999999; echo "rc=$?"
## ipcs msg list
id=$(ipcmk -Q | sed 's/.*: //'); bb ipcs -q | grep -E "^---|^key|$id" | tr -s ' ' | sed -E 's/^0x[0-9a-f]{8} /KEY /' | sed "s/ $id / ID /; s/$(id -un)/OWNER/"; ipcrm -q $id
## ipcs msg creator
id=$(ipcmk -Q | sed 's/.*: //'); bb ipcs -qc | grep -E "^---|^msqid|^$id" | tr -s ' ' | sed -E 's/^0x[0-9a-f]{8} /KEY /' | sed -E "s/^$id /ID /; s/$(id -un)/OWNER/g; s/$(id -gn)/GROUP/g"; ipcrm -q $id
## ipcs msg pids
id=$(ipcmk -Q | sed 's/.*: //'); bb ipcs -qp | grep -E "^---|^msqid|^$id" | tr -s ' ' | sed -E 's/^0x[0-9a-f]{8} /KEY /' | sed -E "s/^$id /ID /; s/$(id -un)/OWNER/g"; ipcrm -q $id
## ipcs msg times
id=$(ipcmk -Q | sed 's/.*: //'); bb ipcs -qt | grep -E "^---|^msqid|^$id" | tr -s ' ' | sed -E 's/^0x[0-9a-f]{8} /KEY /' | sed -E "s/^$id /ID /; s/$(id -un)/OWNER/g; s/[A-Z][a-z]{2} [0-9 ]{2} [0-9:]{8}/TIME/g"; ipcrm -q $id
## ipcs msg -i
id=$(ipcmk -Q | sed 's/.*: //'); bb ipcs -q -i $id | sed -E "s/msqid=$id/msqid=ID/; s/(uid|gid|cuid|cgid)=[0-9]+/\1=N/g; s/_time=[A-Za-z]{3} .*/_time=TIME/"; ipcrm -q $id
## ipcs msg -i bad id
bb ipcs -q -i 99999999; echo "rc=$?"
## ipcs -i without resource
bb ipcs -i 1; echo "rc=$?"
## ipcs -i bad number
bb ipcs -m -i abc; echo "rc=$?"
## ipcs all
bb ipcs -a | grep -c '^------'
## ipcs bad option
bb ipcs -z; echo "rc=$?"
## ipcs --help
bb ipcs --help; echo "rc=$?"
