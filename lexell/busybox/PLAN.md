# Plan

BusyBox 1.39.0.git `defconfig` has 410 applet names (399 distinct
programs, the rest aliases such as `zcat` and `egrep`). The first target is
about 200, chosen for what can be tested on an ordinary Linux workstation
without root or special hardware. The rest follow if wanted; the last
section says what blocks them.

## Wave 0: the base (done)

The multi-call binary (`busybox.lxl`, appletlib.c's dispatch, `--list`,
`--install`, `--help`), libbb's core (errors, usage, getopt32, number
parsing, the libc layer, file I/O, user database, mode strings, POSIX
regex, recursive_action, time), the generated usage texts of all 410
applets, and the three harnesses (BusyBox's testsuite, side-by-side cases,
tmux screens). Applets: cat, true, false.

## Wave 1 (running; four agents, one worktree each)

| Agent | Area | Applets |
|---|---|---|
| A | coreutils: files | basename dirname pwd mkdir rmdir unlink link rm ln readlink realpath mknod mkfifo mktemp chmod chown chgrp cp mv install ls stat du df sync fsync truncate tee split dd shred tree which chroot id groups whoami logname (38) |
| B | coreutils: text | echo printf yes seq head tail wc cut paste tr uniq comm fold expand unexpand nl tac sort join shuf tsort sum cksum crc32 md5sum sha1sum sha256sum sha384sum sha512sum sha3sum base32 base64 uuencode uudecode dos2unix unix2dos od factor expr test [ [[ env printenv sleep usleep date touch nice nohup nproc hostid tty uname arch timeout (56) |
| C | editors, findutils | cmp rev strings grep egrep fgrep xargs find sed diff patch ed awk (13) |
| D | archival | gunzip zcat gzip bunzip2 bzcat bzip2 unxz xzcat xz unlzma lzcat lzma cpio tar unzip rpm2cpio rpm dpkg-deb lzop (19) |

## Wave 2 (next; about 75)

| Area | Applets |
|---|---|
| procps | free kill killall killall5 pgrep pkill pidof ps pstree pwdx uptime watch pmap sysctl iostat mpstat vmstat top fuser lsof nmeter smemcap |
| util-linux (user level) | cal more getopt flock hexdump hd xxd script scriptreplay setsid nsenter unshare taskset renice ionice chrt mesg uuidgen mountpoint dmesg last lsblk lspci lsusb fallocate ipcs ipcrm setarch linux32 linux64 nologin wall |
| miscutils | less bc dc time ts ascii hexedit man crontab ttysize mim |
| coreutils (rest) | stty who w users |
| debianutils | run-parts start-stop-daemon pipe_progress |
| editors | vi |

## Wave 3: shells and networking clients (about 30)
Networking: agent H (worktree ~/Work/lexell-bb-h, branch bb/h), started
2026-12-05. ash/sh and cttyhack: agent I (~/Work/lexell-bb-i, bb/i),
started 2026-12-05. Both merged 2026-12-05 (bb/i 80f8cf77, bb/h); hush given
to agent I, and agent H then migrates its applets to the signal model
(SIGNALS.md) and ports wave 5.

## Wave 5: network configuration in a network namespace (agent H)
ip (ipaddr iplink iproute iprule ipneigh iptunnel), ifconfig, route, arp,
netstat, nameif, brctl, vconfig, tunctl, traceroute(6), arping, hostname,
dnsdomainname, udhcpc(6), udhcpd, dumpleases, dhcprelay, ntpd, rdate, dnsd,
fakeidentd, pscan, ether-wake, ifenslave, ifplugd, ifup/ifdown, zcip,
slattach, nbd-client, microcom, chat, lpd/lpr/lpq; tested under unshare -rn
with veth pairs.

## Wave 4: testable without root (agent J, ~/Work/lexell-bb-j, bb/j)
runit (chpst envdir envuidgid setuidgid softlimit svlogd runsv runsvdir sv
svc svok), file-system tools on image files (mkswap mkfs.minix fsck.minix
mke2fs mkfs.ext2 mkfs.vfat mkdosfs blkid findfs fdisk chattr lsattr
fatattr), logging (logger syslogd klogd logread), crond, mail (makemime
reformime sendmail popmaildir).

ash/sh, hush, cttyhack; wget, nc, nslookup, telnet, ftpget, ftpput, tftp,
whois, ipcalc, ping, ping6 (user namespace), httpd, ftpd, telnetd, tcpsvd,
udpsvd, inetd (servers tested on localhost ports).

## Later: needs root, a device, or a kernel feature

These can be ported (Lexell reaches every libc call) but are tested only in
a user namespace, a container (podman) or a VM, and some not at all here:

- **file systems and mounts:** mount, umount, losetup, swapon, swapoff,
  mkswap, mke2fs, mkfs.*, fsck.minix, fdisk, blkid, findfs, fstrim,
  fsfreeze, switch_root, pivot_root, chroot-heavy init pieces
- **kernel modules and devices:** insmod, rmmod, modprobe, lsmod, depmod,
  modinfo, mdev, uevent, hwclock, rtcwake, i2c*, ubi*, nand*, flash*,
  watchdog, devmem, setserial, fbset, fbsplash, beep, eject, hdparm
- **network configuration:** ip, ifconfig, route, brctl, vconfig, nameif,
  udhcpc, udhcpd, zcip, ntpd, arping, ether-wake, ifup/ifdown, tunctl
- **system services:** init, halt/poweroff/reboot, getty, login, su,
  passwd, sulogin, adduser/deluser, syslogd, klogd, logger, crond,
  runsv/runsvdir/sv/svlogd/chpst, acpid
- **console tools:** chvt, deallocvt, openvt, loadkmap, setfont, showkey,
  setkeycodes, kbd_mode, setlogcons, conspy
- **SELinux** (off in defconfig): not ported.
