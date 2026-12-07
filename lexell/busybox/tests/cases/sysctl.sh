## sysctl reads a key
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl kernel.ostype; echo "rc=$?"
EOS
## sysctl with slashes in the name
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl kernel/ostype; echo "rc=$?"
EOS
## sysctl -n hides the key name
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl -n kernel.ostype; echo "rc=$?"
EOS
## sysctl several keys
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl kernel.ostype kernel.pid_max; echo "rc=$?"
EOS
## sysctl -n several keys
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl -n kernel.ostype kernel.pid_max
EOS
## sysctl unknown key
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl nosuch.key; echo "rc=$?"
EOS
## sysctl -e unknown key
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl -e nosuch.key; echo "rc=$?"
EOS
## sysctl unknown among known
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl kernel.ostype nosuch.key kernel.pid_max; echo "rc=$?"
EOS
## sysctl a directory lists its keys
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl kernel.random | sed -E 's/= .*/= V/'
EOS
## sysctl with a trailing dot
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl kernel.ostype.; echo "rc=$?"
EOS
## sysctl a tab separated value
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl net.ipv4.ip_local_port_range | od -c | head -3
EOS
## sysctl no arguments
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl; echo "rc=$?"
EOS
## sysctl bad option
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl -x kernel.ostype; echo "rc=$?"
EOS
## sysctl --help
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl --help; echo "rc=$?"
EOS
## sysctl option after a key is a key
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl kernel.ostype -n; echo "rc=$?"
EOS
## sysctl -a lists many keys
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl -a | grep -c ' = '
EOS
## sysctl -a has the key kernel.ostype
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl -a | grep -F 'kernel.ostype = '
EOS
## sysctl -a -n
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl -a -n | grep -c '^Linux$'
EOS
## sysctl -A is the same as -a
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl -A | grep -F 'kernel.ostype = '
EOS
## sysctl -a ignores other operands
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl -a kernel.ostype | grep -c 'kernel.ostype = '
EOS
## sysctl a key with a name that has a dot and a slash
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl net.ipv4.conf.lo/rp_filter; echo "rc=$?"
EOS
## sysctl -w without a value
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl -w kernel.ostype; echo "rc=$?"
EOS
## sysctl -w with an empty name
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl -w =5; echo "rc=$?"
EOS
## sysctl a write to a read only key
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl -w kernel.ostype=Foo; echo "rc=$?"
EOS
## sysctl key=value writes
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl kernel.ostype=Foo; echo "rc=$?"
EOS
## sysctl write to an unknown key
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl -w nosuch.key=1; echo "rc=$?"
EOS
## sysctl write to an unknown key with -e
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb sysctl -e -w nosuch.key=1; echo "rc=$?"
EOS
## sysctl writes in a network namespace
export -f bb
unshare -rn bash <<'EOS'
bb sysctl -w net.ipv4.ip_forward=1; echo "rc=$?"
bb sysctl net.ipv4.ip_forward
bb sysctl -w net.ipv4.ip_forward=0; bb sysctl net.ipv4.ip_forward
EOS
## sysctl -q write
export -f bb
unshare -rn bash <<'EOS'
bb sysctl -q -w net.ipv4.ip_forward=1; echo "rc=$?"; bb sysctl -n net.ipv4.ip_forward
EOS
## sysctl -n write
export -f bb
unshare -rn bash <<'EOS'
bb sysctl -n -w net.ipv4.ip_forward=1; echo "rc=$?"
EOS
## sysctl key=value without -w
export -f bb
unshare -rn bash <<'EOS'
bb sysctl net.ipv4.ip_forward=1; echo "rc=$?"; bb sysctl net.ipv4.ip_forward=0
EOS
## sysctl several writes
export -f bb
unshare -rn bash <<'EOS'
bb sysctl -w net.ipv4.ip_forward=1 net.ipv4.conf.all.arp_ignore=2; echo "rc=$?"; bb sysctl net.ipv4.ip_forward net.ipv4.conf.all.arp_ignore
EOS
## sysctl write with spaces in the value
export -f bb
unshare -rn bash <<'EOS'
bb sysctl -w 'net.ipv4.ip_local_port_range=33000 34000'; echo "rc=$?"; bb sysctl net.ipv4.ip_local_port_range
EOS
## sysctl write an empty value
export -f bb
unshare -rn bash <<'EOS'
bb sysctl -w net.ipv4.ip_forward=; echo "rc=$?"
EOS
## sysctl write a bad value
export -f bb
unshare -rn bash <<'EOS'
bb sysctl -w net.ipv4.ip_forward=abc; echo "rc=$?"
EOS
## sysctl write value containing an equals sign
export -f bb
unshare -rn bash <<'EOS'
bb sysctl -w net.ipv4.ip_local_port_range=3=4; echo "rc=$?"
EOS
## sysctl dots and slashes swapped syntax for interface names
export -f bb
unshare -rn bash <<'EOS'
ip link add eth0 type dummy; ip link add eth0.100 type dummy
bb sysctl net.ipv4.conf.eth0.100.rp_filter; bb sysctl net.ipv4.conf.eth0/100.rp_filter; bb sysctl net.ipv4.conf.eth0.rp_filter
EOS
## sysctl write with a dotted interface name
export -f bb
unshare -rn bash <<'EOS'
ip link add eth0 type dummy; ip link add eth0.100 type dummy
bb sysctl -w net.ipv4.conf.eth0.100.rp_filter=2; echo "rc=$?"; bb sysctl net.ipv4.conf.eth0.100.rp_filter net.ipv4.conf.eth0.rp_filter
EOS
## sysctl a directory with a dotted interface name
export -f bb
unshare -rn bash <<'EOS'
ip link add eth0 type dummy; ip link add eth0.100 type dummy
bb sysctl net.ipv4.conf.eth0.100 | head -3; bb sysctl net.ipv4.conf.eth0.100 | wc -l
EOS
## sysctl -p reads a file
export -f bb
unshare -rn bash <<'EOS'
printf 'net.ipv4.ip_forward = 1\n# comment\n; other comment\n\nnet.ipv4.conf.all.arp_ignore=2\n' > conf
bb sysctl -p conf; echo "rc=$?"; bb sysctl net.ipv4.ip_forward net.ipv4.conf.all.arp_ignore
EOS
## sysctl -p with -q and -n
export -f bb
unshare -rn bash <<'EOS'
printf 'net.ipv4.ip_forward = 1\n' > conf
bb sysctl -pq conf; echo "rc=$?"; bb sysctl -pn conf; bb sysctl -n -p conf
EOS
## sysctl -p with several files
export -f bb
unshare -rn bash <<'EOS'
printf 'net.ipv4.ip_forward = 1\n' > c1; printf 'net.ipv4.conf.all.arp_ignore = 1\n' > c2
bb sysctl -p c1 c2; echo "rc=$?"
EOS
## sysctl -p a missing file
export -f bb
unshare -rn bash <<'EOS'
bb sysctl -p nosuchfile; echo "rc=$?"
EOS
## sysctl -p without a file reads /etc/sysctl.conf
export -f bb
unshare -rn bash <<'EOS'
bb sysctl -p > out 2>&1; echo "rc=$?"; head -c 0 out
EOS
## sysctl -p comments and blanks
export -f bb
unshare -rn bash <<'EOS'
printf '  # indented comment\n\t; tab comment\n\n   \nnet.ipv4.ip_forward=1   \n' > conf
bb sysctl -p conf; echo "rc=$?"
EOS
## sysctl -p line without value
export -f bb
unshare -rn bash <<'EOS'
printf 'net.ipv4.ip_forward\nnet.ipv4.conf.all.arp_ignore = 1\n' > conf
bb sysctl -p conf; echo "rc=$?"
EOS
## sysctl -p with continuation lines
export -f bb
unshare -rn bash <<'EOS'
printf 'net.ipv4.ip_local_port_range = 33000 \\\n 34000\n' > conf
bb sysctl -p conf; echo "rc=$?"; bb sysctl net.ipv4.ip_local_port_range
EOS
## sysctl -p value with an equals sign and trailing spaces
export -f bb
unshare -rn bash <<'EOS'
printf 'net.ipv4.ip_forward =  1  \n' > conf
bb sysctl -p conf | od -c | head -3
EOS
## sysctl -p unknown key in the file
export -f bb
unshare -rn bash <<'EOS'
printf 'nosuch.key = 1\nnet.ipv4.ip_forward = 1\n' > conf
bb sysctl -p conf; echo "rc=$?"
EOS
## sysctl -p unknown key with -e
export -f bb
unshare -rn bash <<'EOS'
printf 'nosuch.key = 1\nnet.ipv4.ip_forward = 1\n' > conf
bb sysctl -e -p conf; echo "rc=$?"
EOS
## sysctl -p relative file is found after the chdir
export -f bb
unshare -rn bash <<'EOS'
mkdir d; printf 'net.ipv4.ip_forward = 1\n' > d/conf
bb sysctl -p d/conf; echo "rc=$?"; bb sysctl -p ./d/conf d/conf
EOS
## sysctl -p from standard input
export -f bb
unshare -rn bash <<'EOS'
printf 'net.ipv4.ip_forward = 1\n' | bb sysctl -p -; echo "rc=$?"
EOS
## sysctl -p a file with slashes in names
export -f bb
unshare -rn bash <<'EOS'
printf 'net/ipv4/ip_forward = 1\nnet.ipv4.conf.all.arp_ignore=1\n' > conf
bb sysctl -p conf; echo "rc=$?"
EOS
## sysctl -p a directory as the file
export -f bb
unshare -rn bash <<'EOS'
mkdir dd; bb sysctl -p dd; echo "rc=$?"
EOS
## sysctl -p semicolon in value
export -f bb
unshare -rn bash <<'EOS'
printf 'net.ipv4.ip_local_port_range = 33000 34000 ; comment\n' > conf
bb sysctl -p conf; echo "rc=$?"
EOS
## sysctl -w and a numeric key file path
export -f bb
unshare -rn bash <<'EOS'
bb sysctl -w net.ipv4.conf.lo.arp_ignore=1; bb sysctl net.ipv4.conf.lo.arp_ignore
EOS
