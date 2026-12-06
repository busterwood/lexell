# Status

| Applet | Source | testsuite | difftest | tmux |
|---|---|---|---|---|
| [ | coreutils/test.c | (as test) | (as test: every case runs `[`) | (as test) |
| [[ | coreutils/test.c | (as test) | (as test: every case runs `[[`) | (as test) |
| add-shell | loginutils/add-remove-shell.c | no upstream tests | 13/13 + 1 skipped (refusing non-root callers can only be tested outside the namespace, where the applet would see the host /etc) | n/a |
| addgroup | loginutils/addgroup.c | no upstream tests | 24/24 + 1 skipped (same; cases include group and gshadow updates, user-to-group, missing files) | n/a |
| adduser | loginutils/adduser.c | no upstream tests | 36/36 + 1 skipped (same; home ownership is not exercised: chown to an unmapped uid fails in the user namespace on both sides; the passwd-exec path is run against a stub) | n/a |
| adjtimex | miscutils/adjtimex.c | - | 17/17 (timex fields masked; write modes return EPERM in the namespace on both sides) | - |
| arch | coreutils/uname.c | - | (as uname: cases run `arch`) |  |
| arp | networking/arp.c | - | 56/56 | - |
| arping | networking/arping.c | - | 45/45 | - |
| ascii | miscutils/ascii.c | - | 6/6 |  |
| ash | shell/ash.c | 0 tests (the reference's ash.tests guards itself out: `test x"CONFIG_SCRIPT"` lacks `$`; both binaries run none) | 252/252 + 1 skipped (Lexell stack overflow exits 4, C dies of SIGSEGV) | 46/46 |
| awk | editors/awk.c | 148/148 | 540/540 |  |
| base32 | coreutils/uudecode.c |  | 35/35 |  |
| base64 | coreutils/uudecode.c |  | 33/33 |  |
| basename | coreutils/basename.c | 2/2 | 20/20 |  |
| bc | miscutils/bc.c | 69/69 | 274/274 | 26/26 |
| blkid | util-linux/blkid.c, util-linux/volume_id/*.c | 3/3 | 68/68 (random ids masked; synthetic images, truncation sweeps, 1500 seeded mutations) |  |
| brctl | networking/brctl.c | - | 73/73 | - |
| bunzip2 | archival/bbunzip.c | 12/12 (+5 bzcat) | 44/44 (with bzcat) |  |
| bzcat | archival/bbunzip.c | 5/5 | in bunzip2 cases |  |
| bzip2 | archival/bzip2.c | no upstream tests | 61/61 | 4/4 |
| cal | util-linux/cal.c | 1/1 | 33/33 |  |
| cat | coreutils/cat.c | 6/6 | 17/17 | 1/1 |
| chat | miscutils/chat.c | - | 56/56 | - |
| chattr | e2fsprogs/chattr.c | no upstream tests | 41/41 | n/a |
| chgrp | coreutils/chgrp.c | n/a | 16/16 |  |
| chmod | coreutils/chmod.c | n/a | 40/40 |  |
| chown | coreutils/chown.c | n/a | 26/26 |  |
| chpasswd | loginutils/chpasswd.c | no upstream tests | 29/29 + 1 skipped (same; password hashes are masked or fixed with -e; -R is tested in a bare chroot) | n/a |
| chpst | runit/chpst.c | no upstream tests | 84/84 (also covers envdir, envuidgid, setuidgid, softlimit) |  |
| chroot | coreutils/chroot.c | n/a | 27/27 |  |
| chrt | util-linux/chrt.c | - | 35/35 (RT policies fail with EPERM in the user namespace on both sides) |  |
| cksum | coreutils/cksum.c |  | 16/16 |  |
| clear | console-tools/clear.c | - | 6/6 | 1/1 (in reset.tmux) |
| cmp | editors/cmp.c | 8/8 | 47/47 | |
| comm | coreutils/comm.c | 8/8 | 28/28 |  |
| cp | coreutils/cp.c | 30/30 | 98/98 | 6/6 |
| cpio | archival/cpio.c | 8/9 + 1 skipped (hardlinks listing fails on the reference too) | 115/115 | |
| crc32 | coreutils/cksum.c |  | 16/16 |  |
| crond | miscutils/crond.c | no upstream tests | 24/25 on bb/p (the multi-minute "picks up a changed crontab" case was last run before the signal work; jobs fire at a minute boundary; the hourly rescan and the time-jump branch are not reachable) | n/a |
| crontab | miscutils/crontab.c | - | 30/30 (the -e editor path stops at initgroups: EPERM in the harness namespace, on both sides) |  |
| cryptpw | loginutils/cryptpw.c | 20/20 | 37/37 (with mkpasswd; -S/-m vectors incl. yescrypt; the random-salt paths can only be checked by shape) | 2/2 (in cryptpw.tmux: the mkpasswd tty prompt) |
| cttyhack | shell/cttyhack.c | n/a | 11/11 |  |
| cut | coreutils/cut.c | 46/46 | 61/61 |  |
| date | coreutils/date.c | 7/7 | 206/206 | - |
| dc | miscutils/bc.c | 36/36 | 228/228 | 12/12 |
| dd | coreutils/dd.c | 6/6 | 175/175 |  |
| delgroup | loginutils/deluser.c | no upstream tests | 19/19 + 1 skipped (same; covers removing users from groups and primary-group refusal) | n/a |
| deluser | loginutils/deluser.c | no upstream tests | 21/21 + 1 skipped (same; covers --remove-home, groups, same-named groups, missing files) | n/a |
| df | coreutils/df.c | n/a | 70/70 |  |
| dhcprelay | networking/udhcp/dhcprelay.c | no upstream tests | 12/12 + 2 skipped (xid entries live 120 s; the 15 s select timeout has no observable effect) | - |
| diff | editors/diff.c | 18/18 | 146/146 | 1/1 |
| dirname | coreutils/dirname.c | 7/7 | 13/13 |  |
| dmesg | util-linux/dmesg.c | - | 18/18 (klogctl is not permitted for the harness user: only the error path is exercised) |  |
| dnsd | networking/dnsd.c | - | 51/51 | - |
| dos2unix | coreutils/dos2unix.c |  | 30/30 |  |
| dpkg-deb | archival/dpkg_deb.c | 2/2 | 55/55 | |
| du | coreutils/du.c | 6/6 | 94/94 |  |
| dumpleases | networking/udhcp/dumpleases.c | - | 29/29 | - |
| echo | coreutils/echo.c | 11/11 | 25/26 |  |
| ed | editors/ed.c | 2/2 | 153/153 | 26/26 |
| egrep | findutils/grep.c | | (see grep) | |
| env | coreutils/env.c |  | 38/38 | 3/3 |
| envdir | runit/chpst.c | no upstream tests | in chpst cases |  |
| envuidgid | runit/chpst.c | no upstream tests | in chpst cases |  |
| ether-wake | networking/ether-wake.c | - | 20/20 | - |
| expand | coreutils/expand.c | 2/2 | 41/41 |  |
| expr | coreutils/expr.c | 2/2 | 52/52 |  |
| factor | coreutils/factor.c | 13/13 | 27/27 |  |
| fakeidentd | networking/isrv_identd.c | - | 25/25 | - |
| fallocate | util-linux/fallocate.c | - | 22/22 |  |
| false | coreutils/false.c | 2/2 | 1/1 | |
| fatattr | util-linux/fatattr.c | no upstream tests | 15/15 (error paths only: the FAT ioctls need a mounted FAT) | n/a |
| fatlabel | util-linux/fatlabel.c | no upstream tests | 22/22 (mkfs.vfat images with the volume serial zeroed; FAT12/16, zeroed sectors, backup-sector mismatch) | - |
| fdisk | util-linux/fdisk.c | 1/1 | 107/108 (+1 skip: the C crashes past ptes[60]) | 15/15 |
| fgrep | findutils/grep.c | | (see grep) | |
| find | findutils/find.c | 13/13 | 113/113 | 3/3 |
| findfs | util-linux/findfs.c | no upstream tests | 6/6 (no block devices in a user namespace: only /dev pass-through, usage, failures) |  |
| flock | util-linux/flock.c | - | 26/26 | 4/4 |
| fold | coreutils/fold.c | 4/4 | 32/32 |  |
| free | procps/free.c |  | 26/26 |  |
| fsck | e2fsprogs/fsck.c | no upstream tests | 49/49 (FSTAB_FILE fixtures and fsck.<type> stubs in PATH: pass order, -A/-N/-P/-R/-T/-V/-s, -t lists/opts/no-prefixes, exit-code OR-ing, signaled children, fstab parsing and its 1023-byte line buffer, FSCK_MAX_INST/FSCK_FORCE_ALL_PARALLEL; LABEL=/UUID= stay unresolved because no block device is readable here; the C's SIGINT/SIGTERM record_signo handler is not ported, so a signal ends fsck by its default action instead of the OR-ed status) | n/a |
| fsck.minix | util-linux/fsck_minix.c | no upstream tests | 174/174 | 30/30 |
| fsync | coreutils/sync.c | n/a | 21/21 |  |
| ftpd | networking/ftpd.c | - | 103/103 | - |
| ftpget | networking/ftpgetput.c | n/a | 39/39 |  |
| ftpput | networking/ftpgetput.c | n/a | 14/14 |  |
| fuser | procps/fuser.c |  | 42/42 |  |
| getfattr | miscutils/getfattr.c | no upstream tests | 32/32 (with setfattr; user.* attributes on the test filesystem) | - |
| getopt | util-linux/getopt.c | - | 91/91 |  |
| getty | loginutils/getty.c | no upstream tests | 10/10 (argument errors only: a tty needs a pty) | 7/7 (issue/-n/-i/-f, -t timeout, speed parsing, utmp via `who`; a `script` pty is used because TIOCSCTTY force is denied in an unprivileged user namespace. The C's die_func sleep(10) and CRLF error endings after the tty is open are not reproduced) |
| grep | findutils/grep.c | 48/48 (3 skipped as in the reference) | 156/156 | 3/3 |
| groups | coreutils/id.c | n/a | 14/14 |  |
| gunzip | archival/bbunzip.c | 6/6 | 56/56 (with zcat) |  |
| gzip | archival/gzip.c | 3/3, 1 untested (levels off) | 55/55 | 4/4 |
| hd | util-linux/hexdump.c | in hexdump | in hexdump cases |  |
| head | coreutils/head.c | 3/3 | 42/42 | 4/4 |
| hexdump | util-linux/hexdump.c | 10/10 (3 big-endian skipped by the test itself) | 107/107 |  |
| hexedit | miscutils/hexedit.c | - | 16/16 | 13/13 |
| hostid | coreutils/hostid.c | 1/1 | 7/7 |  |
| hostname | networking/hostname.c | - | 30/30 | - |
| httpd | networking/httpd.c | - | 209/209 | - |
| hush | shell/hush.c | 0 tests (the reference has no hush.tests, and its ash.tests guards itself out) | 169/169 | 47/47 |
| id | coreutils/id.c | 4/4 | 53/53 |  |
| ifconfig | networking/ifconfig.c | - | 77/77 | - |
| ifdown | networking/ifupdown.c | - | (in ifup.sh) | - |
| ifenslave | networking/ifenslave.c | - | 40/40 | - |
| ifplugd | networking/ifplugd.c | - | 35/35 (veth pair; mount namespace with a tmpfs /run for the pidfile; -m mii/priv/wlan only on their error paths, a veth has none of them) | - |
| ifup | networking/ifupdown.c | - | 89/89 (with ifdown; mount namespace with a tmpfs /run for the state file, stub run-parts/udhcpc in PATH) | - |
| inetd | networking/inetd.c | - | 86/86 | - |
| install | coreutils/install.c | n/a | 48/48 |  |
| ionice | util-linux/ionice.c | - | 23/23 |  |
| iostat | procps/iostat.c |  | 32/32 |  |
| ip | networking/ip.c, networking/libiproute/*.c | - | 194/194 (ip.sh: addr, link, options) + the ip*.sh files below | - |
| ipaddr | networking/ip.c | - | (in ip.sh) | - |
| ipcalc | networking/ipcalc.c | n/a | 39/39 |  |
| ipcrm | util-linux/ipcrm.c | - | 32/32 |  |
| ipcs | util-linux/ipcs.c | - | 28/28 |  |
| iplink | networking/ip.c | - | (in ip.sh; CAN parsing tested on a dummy device, no vcan) | - |
| ipneigh | networking/ip.c | - | 31/31 | - |
| iproute | networking/ip.c | - | 133/133 | - |
| iprule | networking/ip.c | - | 49/49 | - |
| iptunnel | networking/ip.c | - | 52/52 (sit only: the ipip and gre modules are not loaded, so only their error paths) | - |
| join | coreutils/join.c | 11/11 | 48/48 |  |
| kill | procps/kill.c |  | 54/54 |  |
| killall | procps/kill.c |  | 38/38 |  |
| killall5 | procps/kill.c |  | 23/23 |  |
| klogd | sysklogd/klogd.c | no upstream tests | 5/5 (error path only: reading the kernel log needs CAP_SYSLOG) | n/a |
| last | util-linux/last_fancy.c | - | 20/20 |  |
| less | miscutils/less.c | - | 27/27 | 263/263 + 7 new signal/resize cases (7/7 on bb/p) |
| link | coreutils/link.c | n/a | 10/10 |  |
| linux32 | util-linux/setarch.c | - | in setarch cases |  |
| linux64 | util-linux/setarch.c | - | in setarch cases |  |
| ln | coreutils/ln.c | 6/6 | 36/36 | n/a |
| logger | sysklogd/logger.c | no upstream tests | 22/22 | n/a |
| login | loginutils/login.c | no upstream tests | 19/19 (suid refusal as non-root; no-tty, bad LOGIN_TIMEOUT and usage paths as root) | 12/12 (auth, motd, utmp+host, -f, -p, nologin, securetty, retries, LOGIN_TIMEOUT, .hushlogin). No PAM; in the test user namespace setgroups(2) is stubbed, so the group list is not applied; the suid split (getuid != geteuid) and non-root -f need a real root/setuid install, and /proc must be mounted for the port's shell environment |
| logname | coreutils/logname.c | n/a | 8/8 |  |
| logread | sysklogd/logread.c | no upstream tests | 11/11 | n/a |
| lpd | printutils/lpd.c | - | in lp cases | - |
| lpq | printutils/lpr.c | - | 10/10 | - |
| lpr | printutils/lpr.c | - | 23/23 | - |
| ls | coreutils/ls.c | 9/9 | 235/235 | 18/18 |
| lsattr | e2fsprogs/lsattr.c | no upstream tests | 21/21 | n/a |
| lsblk | util-linux/lsblk.c | - | 19/19 |  |
| lsof | procps/lsof.c |  | 11/11 |  |
| lspci | util-linux/lspci.c | - | 14/14 |  |
| lsscsi | miscutils/lsscsi.c | - | 19/19 (private tmpfs /sys fixtures; the table's early end and the shared 256-byte buffer are covered) |  |
| lsusb | util-linux/lsusb.c | - | 8/8 |  |
| lzcat | archival/bbunzip.c | in unlzma | in unlzma cases |  |
| lzma | archival/bbunzip.c | in unlzma | in unlzma cases |  |
| lzop | archival/lzop.c | 3/3 | 99/99 | |
| makemime | mailutils/makemime.c | no upstream tests | 11/11 | n/a |
| man | miscutils/man.c | - | 34/34, tmux 6/6 |  |
| md5sum | coreutils/md5_sha1_sum.c | 3/3 | 28/28 |  |
| mesg | util-linux/mesg.c | - | 7/7 | 4/4 |
| microcom | miscutils/microcom.c | - | 28/28 | - |
| mim | miscutils/mim.c (applets_sh/mim) | - | 25/25 (the generated script is checked through a fake sh, then run by the host sh) |  |
| mkdir | coreutils/mkdir.c | 2/2 | 33/33 |  |
| mkdosfs | util-linux/mkfs_vfat.c | in mkfs.vfat | in mkfs.vfat cases |  |
| mke2fs | util-linux/mkfs_ext2.c | no upstream tests | in mkfs.ext2 cases |  |
| mkfifo | coreutils/mkfifo.c | n/a | 16/16 |  |
| mkfs.ext2 | util-linux/mkfs_ext2.c | no upstream tests | 81/81 (time, UUID, hash seed masked) |  |
| mkfs.minix | util-linux/mkfs_minix.c | 1/1 | 45/45 + 1 skipped (the reference crashes) |  |
| mkfs.vfat | util-linux/mkfs_vfat.c | 10/10 (with the port's blkid) | 220/220 (volume ID masked) |  |
| mkpasswd | loginutils/cryptpw.c | (as cryptpw) | (as cryptpw) | - |
| mknod | coreutils/mknod.c | n/a | 18/18 |  |
| mkswap | util-linux/mkswap.c | no upstream tests | 30/30 (UUID zeroed in the image before comparing) |  |
| mktemp | coreutils/mktemp.c | n/a | 32/32 |  |
| more | util-linux/more.c | - | 21/21 | 69/69 + 3 new signal cases (3/3 on bb/p) |
| mount | util-linux/mount.c, libbb/match_fstype.c, libbb/match_fsopts.c, libbb/simplify_path.c | skipped (mount.tests needs root and loop devices; the reference skips too) | 32/32 (unshare -rm: private /proc tables and fstab fixtures, bind/rbind/move, remount via /proc/mounts, -a/-O/-t, CIFS/NFS failures; /etc/mtab code is not built, FEATURE_MTAB_SUPPORT is off; loop device setup is not ported: a regular file source goes to mount(2) as is) |  |
| mountpoint | util-linux/mountpoint.c | - | 24/24 |  |
| mpstat | procps/mpstat.c |  | 36/36 |  |
| mv | coreutils/mv.c | 14/14 | 67/67 | 5/5 |
| nameif | networking/nameif.c | - | 44/44 | - |
| nc | networking/nc.c (nc_bloaty) | n/a | 57/57 |  |
| netstat | networking/netstat.c | - | 72/72 | - |
| nice | coreutils/nice.c |  | 35/35 | 3/3 |
| nl | coreutils/nl.c | 3/3 | 30/30 |  |
| nmeter | procps/nmeter.c |  | 48/48 |  |
| nohup | coreutils/nohup.c |  | 21/21 | 7/7 |
| nologin | util-linux/nologin.c (applets_sh/nologin) | - | 3/3 |  |
| nproc | coreutils/nproc.c |  | 20/20 |  |
| nsenter | util-linux/nsenter.c | - | 23/23 |  |
| nslookup | networking/nslookup.c | n/a | 82/82 |  |
| od | coreutils/od.c | 22/22 | 65/65 |  |
| partprobe | miscutils/partprobe.c | no upstream tests | 10/10 (argument handling and the BLKRRPART error paths on files, directories and /dev/null; a user namespace has no block device to rescan) | n/a |
| passwd | loginutils/passwd.c | no upstream tests | 18/18 (-l/-u/-d, missing /etc/shadow, unknown user, retype mismatch, bad shadow records; masked dates) | 11/11 (interactive change, weak warning, mismatch, lock/unlock/delete). Random-salt results are checked by shape; the old-password check and weak-password refusal need a non-root caller (root only sees the warning) |
| paste | coreutils/paste.c | 7/7 | 32/32 |  |
| patch | editors/patch.c | 14/14 | 87/87 (1 skipped: the reference segfaults on -p-1) | 1/1 |
| pgrep | procps/pgrep.c |  | 51/51 |  |
| pidof | procps/pidof.c | 4/4 | 25/25 |  |
| ping | networking/ping.c | n/a | 95/95 | n/a |
| ping6 | networking/ping.c | n/a | (shared with ping) | n/a |
| pipe_progress | debianutils/pipe_progress.c | - | 10/10 |  |
| pivot_root | util-linux/pivot_root.c | no upstream tests | 7/7 (errors, plus a real pivot_root in a mount namespace) |  |
| pkill | procps/pgrep.c |  | 37/37 |  |
| pmap | procps/pmap.c |  | 19/19 |  |
| popmaildir | mailutils/popmaildir.c | no upstream tests | 14/14 | 4/4 (prompts, ctrl-c, end of file) |
| printenv | coreutils/printenv.c |  | 17/17 |  |
| printf | coreutils/printf.c | 25/25 | 70/70 |  |
| ps | procps/ps.c |  | 49/49 | 4/4 |
| pscan | networking/pscan.c | - | 23/23 | - |
| pstree | procps/pstree.c |  | 24/24 | 3/3 |
| pwd | coreutils/pwd.c | 1/1 | 16/16 |  |
| pwdx | procps/pwdx.c |  | 14/14 |  |
| rdate | util-linux/rdate.c | - | 26/26 | - |
| rdev | util-linux/rdev.c | no upstream tests | 4/4 + 1 skipped (the success path needs a block node whose st_rdev matches "/", and an unprivileged user namespace cannot mknod device nodes - CAP_MKNOD is checked in the initial namespace; cases cover the failure path, an empty /dev, operands and --help) | n/a |
| readahead | miscutils/readahead.c | - | 13/13 | - |
| readlink | coreutils/readlink.c | 6/6 | 26/26 |  |
| readprofile | util-linux/readprofile.c | - | 30/30 (synthetic profile + System.map fixtures; -M/-r only reach the hardcoded /proc/profile error path here; a zero sampling step or a profile shorter than one word is C undefined behaviour and is not covered) |  |
| realpath | coreutils/realpath.c | 10/10 | 19/19 |  |
| reformime | mailutils/reformime.c | no upstream tests | 14/14 (a file name with a slash in a part aborts the C: not reproduced, not tested) | n/a |
| remove-shell | loginutils/add-remove-shell.c | no upstream tests | 13/13 + 1 skipped (same) | n/a |
| renice | util-linux/renice.c | - | 25/25 |  |
| reset | console-tools/reset.c | - | 4/4 (stdout is a pipe in the harness, so the escape codes are not reached; the tty path is in reset.tmux) | 2/2 (in reset.tmux) |
| rev | util-linux/rev.c | 4/4 | 23/23 | |
| rm | coreutils/rm.c | 1/1 | 39/39 | 4/4 |
| rmdir | coreutils/rmdir.c | 1/1 | 24/24 |  |
| route | networking/route.c | - | 66/66 | - |
| rpm | archival/rpm.c | none upstream | 45/45 | |
| rpm2cpio | archival/rpm.c | none upstream | 16/16 | |
| run-init | util-linux/switch_root.c | no upstream tests | 24/24 (unshare -rm chroots for the /init and root-fs checks; -n needs no PID 1; -d drops capabilities in a user namespace, where the usermodehelper sysctls and the bounding set are per-namespace; one unshare -rmpf PID-1 case executes NEW_INIT with its arguments) | n/a |
| run-parts | debianutils/run_parts.c | - | 33/33 |  |
| runlevel | miscutils/runlevel.c | - | 16/16 (utmp fixtures; the default /var/run/utmp case runs in unshare -rm with a private /run) |  |
| runsv | runit/runsv.c | no upstream tests | 33/33 |  |
| runsvdir | runit/runsvdir.c | no upstream tests | 14/14 |  |
| rx | miscutils/rx.c | 1/1 | 21/21 (canned XMODEM frames on stdin: SOH/STX blocks, EOT, padding, repeats, block 0, bad complement/number/CRC, truncation, the ten-error give-up; the checksum fallback needs a sender that stops answering, which a canned stream cannot produce) | n/a |
| script | util-linux/script.c | - | 35/35 | 7/7 |
| scriptreplay | util-linux/scriptreplay.c | - | 21/21 |  |
| sed | editors/sed.c | 93/96 (the 3 failures are known bugs and fail in the reference too) | 250/250 | 4/4 |
| sendmail | mailutils/sendmail.c | no upstream tests | 20/20 (a helper that dies is reported as "helper exited (N)"; the C races that against "NOOP failed") | n/a |
| seq | coreutils/seq.c | 25/25 | 44/44 |  |
| setarch | util-linux/setarch.c | - | 19/19 (with linux32, linux64) |  |
| setfattr | miscutils/setfattr.c | no upstream tests | (in getfattr cases) | - |
| setpriv | util-linux/setpriv.c, libbb/capability.c | no upstream tests | 29/29 (unprivileged: --dump, --nnp, capability errors; setting caps and uids/gids needs root) | - |
| setsid | util-linux/setsid.c | - | 10/10 |  |
| setuidgid | runit/chpst.c | no upstream tests | in chpst cases |  |
| sh | shell/ash.c | (as ash) | 21/21 | (as ash) |
| sha1sum | coreutils/md5_sha1_sum.c | 6/6 | 28/28 |  |
| sha256sum | coreutils/md5_sha1_sum.c | 2/2 | 28/28 |  |
| sha384sum | coreutils/md5_sha1_sum.c | 2/2 | 28/28 |  |
| sha3sum | coreutils/md5_sha1_sum.c | 10/10 | 33/33 |  |
| sha512sum | coreutils/md5_sha1_sum.c | 2/2 | 28/28 |  |
| shred | coreutils/shred.c | n/a | 49/49 |  |
| shuf | coreutils/shuf.c |  | 29/29 |  |
| sleep | coreutils/sleep.c |  | 31/31 | 4/4 |
| smemcap | procps/smemcap.c |  | 10/10 |  |
| softlimit | runit/chpst.c | no upstream tests | in chpst cases |  |
| sort | coreutils/sort.c | 26/26 | 80/80 |  |
| split | coreutils/split.c | n/a | 80/80 |  |
| start-stop-daemon | debianutils/start_stop_daemon.c | - | 52/52 |  |
| stat | coreutils/stat.c | n/a | 95/95 |  |
| strings | miscutils/strings.c | 1/1 | 36/36 | |
| stty | coreutils/stty.c | - | 189/189 | 10/10 |
| su | loginutils/su.c | no upstream tests | 15/15 (-c, -l, -m, -s, operands, exit status, unknown user, unmapped uid) | 8/8 (command and shell modes). The password prompt, blank-password and CHECK_SHELLS restricted-shell refusal need a non-root caller (the test userns has one uid); setgroups is stubbed and setuid to an unmapped uid fails on both sides |
| sulogin | loginutils/sulogin.c | no upstream tests | 14/14 (password on a pipe, wrong password, EOF, -t timeout, empty password, SUSHELL, tty operand, missing root entry) | 7/7 (shell, -p, retry, timeout, empty password, SUSHELL, tty operand) |
| sum | coreutils/sum.c | 3/3 | 18/18 |  |
| sv | runit/sv.c | no upstream tests | 22/22 |  |
| svc | runit/sv.c | no upstream tests | 9/9 |  |
| svlogd | runit/svlogd.c | no upstream tests | 54/54 |  |
| svok | runit/sv.c | no upstream tests | 9/9 |  |
| swaplabel | util-linux/swaplabel.c | no upstream tests | 22/22 (mkswap images with a fixed UUID; label set/read/truncation, non-swap and short files, permission errors) | n/a |
| switch_root | util-linux/switch_root.c | no upstream tests | 9/9 (unshare -rmpf with the applet as PID 1: a real switch to a tmpfs root with a fake init, and the usage, /init and ramfs/tmpfs error paths) |  |
| sync | coreutils/sync.c | n/a | 24/24 |  |
| sysctl | procps/sysctl.c |  | 56/56 |  |
| syslogd | sysklogd/syslogd.c | no upstream tests | 36/36 | n/a |
| tac | coreutils/tac.c |  | 19/19 |  |
| tail | coreutils/tail.c | 4/4 | 62/62 | 4/4 |
| tar | archival/tar.c | 31/33 with the uudecode shim (read-only dir fails on the reference too; "Symlink attack" differs only by GNU ls vs BusyBox ls error text) | 147/147 | |
| taskset | util-linux/taskset.c | - | 41/41 |  |
| tcpsvd | networking/tcpsvd.c | no upstream tests | 101/101 | - |
| tee | coreutils/tee.c | 2/2 | 54/54 |  |
| telnet | networking/telnet.c | n/a | 39/39 | 11/11 |
| telnetd | networking/telnetd.c | - | 78/78 | - |
| test | coreutils/test.c | 19/19 | 44/44 | 3/3 |
| tftp | networking/tftp.c | n/a | 37/37 | 3/3 |
| tftpd | networking/tftp.c | n/a | 22/22 |  |
| time | miscutils/time.c | 6/6 | 39/39 |  |
| timeout | coreutils/timeout.c |  | 48/48 | 6/6 |
| top | procps/top.c |  | 37/37 | 15/15 (3 signal cases: TERM, HUP and INT restore the terminal and kill top) |
| touch | coreutils/touch.c | 3/3 | 84/84 |  |
| tr | coreutils/tr.c | 11/11 | 60/60 |  |
| traceroute | networking/traceroute.c | - | 68/68 (with traceroute6; three namespaces with a router) | - |
| traceroute6 | networking/traceroute.c | - | (shared with traceroute) | - |
| tree | miscutils/tree.c | 4/4 | 45/45 |  |
| true | coreutils/true.c | 2/2 | 1/1 | |
| truncate | coreutils/truncate.c | n/a | 66/66 |  |
| ts | miscutils/ts.c | - | 22/22 |  |
| tsort | coreutils/tsort.c | 20/20 | 28/28 |  |
| tty | coreutils/tty.c |  | 13/13 | 3/3 |
| ttysize | miscutils/ttysize.c | - | 13/13, tmux 5/5 |  |
| tunctl | networking/tunctl.c | - | 21/21 | - |
| udhcpc | networking/udhcp/dhcpc.c, networking/udhcp/common.lxl | no upstream tests | 38/38 + 2 skipped (-b: the daemon outlives the case process group; -vv: the packet dump prints the random xid) | - |
| udhcpc6 | networking/udhcp/d6_dhcpc.c, networking/udhcp/common.lxl | no upstream tests | 29/29 + 2 skipped (-vv: the packet dump prints the random xid; no -f: the daemon outlives the case process group) | - |
| udhcpd | networking/udhcp/dhcpd.c, networking/udhcp/common.lxl | no upstream tests | 25/25 + 3 skipped (-vv: the packet dump prints the random xid; no -f: the daemon outlives the case process group; -S: no syslog socket to observe) | - |
| udpsvd | networking/tcpsvd.c | no upstream tests | in tcpsvd cases |  |
| uevent | util-linux/uevent.c | - | 13/13 (events injected over netlink in a user+net namespace, where CAP_NET_ADMIN allows it; the ENOBUFS overrun path is not reachable) |  |
| umount | util-linux/umount.c | no upstream tests | 20/20 (private /proc tables, -r busy, -l, -f, -d on a non-loop device; no /etc/mtab erasing: FEATURE_MTAB_SUPPORT is off) |  |
| uname | coreutils/uname.c |  | 27/27 |  |
| unexpand | coreutils/expand.c | 24/24 |  |  |
| uniq | coreutils/uniq.c | 14/14 | 38/38 |  |
| unix2dos | coreutils/dos2unix.c |  | 30/30 |  |
| unlink | coreutils/unlink.c | n/a | 10/10 |  |
| unlzma | archival/bbunzip.c | 3/3 | 34/34 (with lzcat, lzma) |  |
| unshare | util-linux/unshare.c | - | 39/39 |  |
| unxz | archival/bbunzip.c | no upstream tests | 55/55 (with xzcat, xz) |  |
| unzip | archival/unzip.c | 2/4 (the 2 lzma tests fail the same way on the reference) | 132/132 | 7/7 |
| uptime | procps/uptime.c | 1/1 | 15/15 |  |
| users | coreutils/who.c | - | 6/6 |  |
| usleep | coreutils/usleep.c |  | 15/15 | 2/2 |
| uudecode | coreutils/uudecode.c |  | 39/39 |  |
| uuencode | coreutils/uuencode.c | 19/19 | 18/18 |  |
| uuidgen | util-linux/uuidgen.c | - | 8/8 (random output checked by pattern) |  |
| vconfig | networking/vconfig.c | - | 31/31 | - |
| vi | editors/vi.c | - | 87/87 | 386/386 + 10 new signal/WINCH/`:!` cases (10/10 on bb/p) |
| vmstat | procps/vmstat.c |  | 27/27 |  |
| volname | miscutils/volname.c | - | 10/10 | - |
| w | coreutils/who.c | - | 8/8 |  |
| wall | util-linux/wall.c | - | 10/10 (the [root] cases run in a mount namespace with a tmpfs /dev) |  |
| watch | procps/watch.c |  | 29/29 + tmux 4 | tmux header-with-clock case skipped |
| wc | coreutils/wc.c | 5/5 | 40/40 |  |
| wget | networking/wget.c | n/a | 136/136 | 7/7 |
| which | debianutils/which.c | 1/1 | 43/43 |  |
| who | coreutils/who.c | - | 12/12 |  |
| whoami | coreutils/whoami.c | n/a | 8/8 |  |
| whois | networking/whois.c | n/a | 27/27 |  |
| xargs | findutils/xargs.c | 12/12 | 97/97 | 6/6 |
| xxd | util-linux/hexdump_xxd.c | 10/10 | 90/90 |  |
| xz | archival/bbunzip.c | no upstream tests | in unxz cases |  |
| xzcat | archival/bbunzip.c | no upstream tests | in unxz cases |  |
| yes | coreutils/yes.c |  | 12/12 | 2/2 |
| zcat | archival/bbunzip.c | in gunzip | in gunzip cases |  |
| zcip | networking/zcip.c | - | 27/27 | - |
