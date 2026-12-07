## ipcalc default netmask class A
bb ipcalc -m 10.1.2.3
## ipcalc default netmask class B
bb ipcalc -m 130.1.2.3
## ipcalc default netmask class C
bb ipcalc -m 192.168.1.5
## ipcalc default netmask class D
bb ipcalc -m 224.1.2.3
## ipcalc default netmask 255.x
bb ipcalc -m 255.255.255.255
## ipcalc broadcast
bb ipcalc -b 192.168.1.5
## ipcalc network
bb ipcalc -n 192.168.1.5
## ipcalc all three
bb ipcalc -bnm 192.168.1.5/24
## ipcalc long options
bb ipcalc --netmask --broadcast --network 172.16.5.9
## ipcalc prefix from netmask
bb ipcalc -p 10.0.0.1 255.255.240.0
## ipcalc --prefix long
bb ipcalc --prefix 10.0.0.1 255.0.0.0
## ipcalc prefix from /N
bb ipcalc -p 10.0.0.1/20
## ipcalc /0 means netmask zero
bb ipcalc -bnmp 10.0.0.1/0
## ipcalc /32
bb ipcalc -bnmp 10.0.0.1/32
## ipcalc /N and netmask argument
bb ipcalc -b 1.2.3.4/24 255.0.0.0; echo rc=$?
## ipcalc empty prefix after slash
bb ipcalc -bnm 1.2.3.4/
## ipcalc prefix too large
bb ipcalc -b 1.2.3.4/33; echo rc=$?
## ipcalc prefix not a number
bb ipcalc -b 1.2.3.4/x; echo rc=$?
## ipcalc prefix negative
bb ipcalc -b 1.2.3.4/-1; echo rc=$?
## ipcalc bad address
bb ipcalc -b 1.2.3.x; echo rc=$?
## ipcalc bad address with prefix names the part before slash
bb ipcalc -b 1.2.3.x/24; echo rc=$?
## ipcalc bad netmask
bb ipcalc -b 1.2.3.4 300.1.1.1; echo rc=$?
## ipcalc silent hides the message
bb ipcalc -sb 1.2.3.x; echo rc=$?
## ipcalc --silent
bb ipcalc --silent -b 1.2.3.4 999.0.0.0; echo rc=$?
## ipcalc silent alone is usage
bb ipcalc -s 1.2.3.4; echo rc=$?
## ipcalc inet_aton forms: hex octal short
bb ipcalc -n 0x7f.1/8; bb ipcalc -n 0300.0250.1.1/24; bb ipcalc -bn 10.1/16; bb ipcalc -n 2130706433/8
## ipcalc inet_aton three parts
bb ipcalc -bn 10.1.258/24
## ipcalc no option is usage
bb ipcalc 1.2.3.4; echo rc=$?
## ipcalc no address is usage
bb ipcalc -b; echo rc=$?
## ipcalc two addresses without b n p is usage
bb ipcalc -m 1.2.3.4 255.0.0.0; echo rc=$?
## ipcalc three operands is usage
bb ipcalc -b 1.2.3.4 255.0.0.0 x; echo rc=$?
## ipcalc bad option
bb ipcalc -x 1.2.3.4; echo rc=$?
## ipcalc --help
bb ipcalc --help; echo rc=$?
## ipcalc broadcast of a non-contiguous netmask
bb ipcalc -bn 10.1.2.3 255.0.255.0
## ipcalc broadcast with netmask 0
bb ipcalc -bn 10.1.2.3 0.0.0.0
## ipcalc hostname of localhost
bb ipcalc -h 127.0.0.1; echo rc=$?
## ipcalc hostname not found
unshare -rn "$BB_LINKS/ipcalc" -h 10.9.8.7; echo rc=$?
## ipcalc hostname with other options
bb ipcalc -nph 127.0.0.1/8; echo rc=$?
## ipcalc hostname with prefix error names the address part
unshare -rn "$BB_LINKS/ipcalc" -h 10.9.8.7/8; echo rc=$?
