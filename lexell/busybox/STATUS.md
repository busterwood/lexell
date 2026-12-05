# Status

| Applet | Source | testsuite | difftest | tmux |
|---|---|---|---|---|
| [ | coreutils/test.c | (as test) | (as test: every case runs `[`) | (as test) |
| [[ | coreutils/test.c | (as test) | (as test: every case runs `[[`) | (as test) |
| arch | coreutils/uname.c | - | (as uname: cases run `arch`) |  |
| base32 | coreutils/uudecode.c |  | 35/35 |  |
| base64 | coreutils/uudecode.c |  | 33/33 |  |
| basename | coreutils/basename.c | 2/2 | 20/20 |  |
| bunzip2 | archival/bbunzip.c | 12/12 (+5 bzcat) | 44/44 (with bzcat) |  |
| bzcat | archival/bbunzip.c | 5/5 | in bunzip2 cases |  |
| bzip2 | archival/bzip2.c | no upstream tests | 61/61 | 4/4 |
| cat | coreutils/cat.c | 6/6 | 17/17 | 1/1 |
| chgrp | coreutils/chgrp.c | n/a | 16/16 |  |
| chmod | coreutils/chmod.c | n/a | 40/40 |  |
| chown | coreutils/chown.c | n/a | 26/26 |  |
| chroot | coreutils/chroot.c | n/a | 27/27 |  |
| cksum | coreutils/cksum.c |  | 16/16 |  |
| cmp | editors/cmp.c | 8/8 | 47/47 | |
| comm | coreutils/comm.c | 8/8 | 28/28 |  |
| cp | coreutils/cp.c | 30/30 | 98/98 | 6/6 |
| cpio | archival/cpio.c | 8/9 + 1 skipped (hardlinks listing fails on the reference too) | 115/115 | |
| crc32 | coreutils/cksum.c |  | 16/16 |  |
| cut | coreutils/cut.c | 46/46 | 61/61 |  |
| date | coreutils/date.c | 7/7 | 206/206 | - |
| dd | coreutils/dd.c | 6/6 | 171/171 |  |
| df | coreutils/df.c | n/a | 70/70 |  |
| diff | editors/diff.c | 18/18 | 146/146 | 1/1 |
| dirname | coreutils/dirname.c | 7/7 | 13/13 |  |
| dos2unix | coreutils/dos2unix.c |  | 30/30 |  |
| dpkg-deb | archival/dpkg_deb.c | 2/2 | 55/55 | |
| du | coreutils/du.c | 6/6 | 94/94 |  |
| echo | coreutils/echo.c | 11/11 | 25/26 |  |
| ed | editors/ed.c | 2/2 | 153/153 | 26/26 |
| egrep | findutils/grep.c | | (see grep) | |
| env | coreutils/env.c |  | 38/38 | 3/3 |
| expand | coreutils/expand.c | 2/2 | 41/41 |  |
| expr | coreutils/expr.c | 2/2 | 52/52 |  |
| factor | coreutils/factor.c | 13/13 | 27/27 |  |
| false | coreutils/false.c | 2/2 | 1/1 | |
| fgrep | findutils/grep.c | | (see grep) | |
| find | findutils/find.c | 13/13 | 113/113 | 3/3 |
| fold | coreutils/fold.c | 4/4 | 32/32 |  |
| fsync | coreutils/sync.c | n/a | 21/21 |  |
| ftpget | networking/ftpgetput.c | n/a | 39/39 |  |
| ftpput | networking/ftpgetput.c | n/a | 14/14 |  |
| grep | findutils/grep.c | 48/48 (3 skipped as in the reference) | 156/156 | 3/3 |
| groups | coreutils/id.c | n/a | 14/14 |  |
| gunzip | archival/bbunzip.c | 6/6 | 56/56 (with zcat) |  |
| gzip | archival/gzip.c | 3/3, 1 untested (levels off) | 55/55 | 4/4 |
| head | coreutils/head.c | 3/3 | 42/42 | 4/4 |
| hostid | coreutils/hostid.c | 1/1 | 7/7 |  |
| httpd | networking/httpd.c | - | 209/209 | - |
| id | coreutils/id.c | 4/4 | 53/53 |  |
| install | coreutils/install.c | n/a | 48/48 |  |
| ipcalc | networking/ipcalc.c | n/a | 39/39 |  |
| join | coreutils/join.c | 11/11 | 48/48 |  |
| link | coreutils/link.c | n/a | 10/10 |  |
| ln | coreutils/ln.c | 6/6 | 36/36 | n/a |
| logname | coreutils/logname.c | n/a | 8/8 |  |
| ls | coreutils/ls.c | 9/9 | 235/235 | 18/18 |
| lzcat | archival/bbunzip.c | in unlzma | in unlzma cases |  |
| lzma | archival/bbunzip.c | in unlzma | in unlzma cases |  |
| lzop | archival/lzop.c | 3/3 | 99/99 | |
| md5sum | coreutils/md5_sha1_sum.c | 3/3 | 28/28 |  |
| mkdir | coreutils/mkdir.c | 2/2 | 33/33 |  |
| mkfifo | coreutils/mkfifo.c | n/a | 16/16 |  |
| mknod | coreutils/mknod.c | n/a | 18/18 |  |
| mktemp | coreutils/mktemp.c | n/a | 32/32 |  |
| mv | coreutils/mv.c | 14/14 | 67/67 | 5/5 |
| nc | networking/nc.c (nc_bloaty) | n/a | 57/57 |  |
| nice | coreutils/nice.c |  | 35/35 | 3/3 |
| nl | coreutils/nl.c | 3/3 | 30/30 |  |
| nohup | coreutils/nohup.c |  | 21/21 | 7/7 |
| nproc | coreutils/nproc.c |  | 20/20 |  |
| nslookup | networking/nslookup.c | n/a | 82/82 |  |
| od | coreutils/od.c | 22/22 | 65/65 |  |
| paste | coreutils/paste.c | 7/7 | 32/32 |  |
| patch | editors/patch.c | 14/14 | 87/87 (1 skipped: the reference segfaults on -p-1) | 1/1 |
| ping | networking/ping.c | n/a | 95/95 | n/a |
| ping6 | networking/ping.c | n/a | (shared with ping) | n/a |
| printenv | coreutils/printenv.c |  | 17/17 |  |
| printf | coreutils/printf.c | 25/25 | 70/70 |  |
| pwd | coreutils/pwd.c | 1/1 | 16/16 |  |
| readlink | coreutils/readlink.c | 6/6 | 26/26 |  |
| realpath | coreutils/realpath.c | 10/10 | 19/19 |  |
| rev | util-linux/rev.c | 4/4 | 23/23 | |
| rm | coreutils/rm.c | 1/1 | 39/39 | 4/4 |
| rmdir | coreutils/rmdir.c | 1/1 | 24/24 |  |
| rpm | archival/rpm.c | none upstream | 45/45 | |
| rpm2cpio | archival/rpm.c | none upstream | 16/16 | |
| sed | editors/sed.c | 93/96 (the 3 failures are known bugs and fail in the reference too) | 250/250 | 4/4 |
| seq | coreutils/seq.c | 25/25 | 44/44 |  |
| sha1sum | coreutils/md5_sha1_sum.c | 6/6 | 28/28 |  |
| sha256sum | coreutils/md5_sha1_sum.c | 2/2 | 28/28 |  |
| sha384sum | coreutils/md5_sha1_sum.c | 2/2 | 28/28 |  |
| sha3sum | coreutils/md5_sha1_sum.c | 10/10 | 33/33 |  |
| sha512sum | coreutils/md5_sha1_sum.c | 2/2 | 28/28 |  |
| shred | coreutils/shred.c | n/a | 49/49 |  |
| shuf | coreutils/shuf.c |  | 29/29 |  |
| sleep | coreutils/sleep.c |  | 31/31 | 4/4 |
| sort | coreutils/sort.c | 26/26 | 80/80 |  |
| split | coreutils/split.c | n/a | 80/80 |  |
| stat | coreutils/stat.c | n/a | 95/95 |  |
| strings | miscutils/strings.c | 1/1 | 36/36 | |
| sum | coreutils/sum.c | 3/3 | 18/18 |  |
| sync | coreutils/sync.c | n/a | 24/24 |  |
| tac | coreutils/tac.c |  | 19/19 |  |
| tail | coreutils/tail.c | 4/4 | 62/62 | 4/4 |
| tar | archival/tar.c | 31/33 with the uudecode shim (read-only dir fails on the reference too; "Symlink attack" differs only by GNU ls vs BusyBox ls error text) | 147/147 | |
| tcpsvd | networking/tcpsvd.c | no upstream tests | 85/85 |  |
| tee | coreutils/tee.c | 2/2 | 54/54 |  |
| telnet | networking/telnet.c | n/a | 39/39 | 7/7 |
| test | coreutils/test.c | 19/19 | 44/44 | 3/3 |
| tftp | networking/tftp.c | n/a | 37/37 | 3/3 |
| tftpd | networking/tftp.c | n/a | 22/22 |  |
| timeout | coreutils/timeout.c |  | 48/48 | 6/6 |
| touch | coreutils/touch.c | 3/3 | 84/84 |  |
| tr | coreutils/tr.c | 11/11 | 60/60 |  |
| tree | miscutils/tree.c | 4/4 | 45/45 |  |
| true | coreutils/true.c | 2/2 | 1/1 | |
| truncate | coreutils/truncate.c | n/a | 66/66 |  |
| tsort | coreutils/tsort.c | 20/20 | 28/28 |  |
| tty | coreutils/tty.c |  | 13/13 | 3/3 |
| udpsvd | networking/tcpsvd.c | no upstream tests | in tcpsvd cases |  |
| uname | coreutils/uname.c |  | 27/27 |  |
| unexpand | coreutils/expand.c | 24/24 |  |  |
| uniq | coreutils/uniq.c | 14/14 | 38/38 |  |
| unix2dos | coreutils/dos2unix.c |  | 30/30 |  |
| unlink | coreutils/unlink.c | n/a | 10/10 |  |
| unlzma | archival/bbunzip.c | 3/3 | 34/34 (with lzcat, lzma) |  |
| unxz | archival/bbunzip.c | no upstream tests | 55/55 (with xzcat, xz) |  |
| unzip | archival/unzip.c | 2/4 (the 2 lzma tests fail the same way on the reference) | 132/132 | 7/7 |
| usleep | coreutils/usleep.c |  | 15/15 | 2/2 |
| uudecode | coreutils/uudecode.c |  | 39/39 |  |
| uuencode | coreutils/uuencode.c | 19/19 | 18/18 |  |
| wc | coreutils/wc.c | 5/5 | 40/40 |  |
| wget | networking/wget.c | n/a | 136/136 | 7/7 |
| which | debianutils/which.c | 1/1 | 43/43 |  |
| whoami | coreutils/whoami.c | n/a | 8/8 |  |
| whois | networking/whois.c | n/a | 27/27 |  |
| xargs | findutils/xargs.c | 12/12 | 97/97 | 6/6 |
| xz | archival/bbunzip.c | no upstream tests | in unxz cases |  |
| xzcat | archival/bbunzip.c | no upstream tests | in unxz cases |  |
| yes | coreutils/yes.c |  | 12/12 | 2/2 |
| zcat | archival/bbunzip.c | in gunzip | in gunzip cases |  |
