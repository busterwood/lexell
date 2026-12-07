## whoami
bb whoami | awk '{print ($1 == "'"$(id -un)"'")}'
## whoami with argument
bb whoami x; echo "rc=$?"
## whoami with option
bb whoami -u; echo "rc=$?"
## whoami as root [root]
bb whoami
## whoami unknown uid [root]
bb whoami; unshare -U true 2>/dev/null; echo "rc=$?"
## whoami output closed
bb whoami >&-; echo "rc=$?"
## whoami full device
bb whoami > /dev/full; echo "rc=$?"
## whoami -- 
bb whoami --; echo "rc=$?"
