# Status

| [ | coreutils/test.c | (as test) | (as test: every case runs `[`) | (as test) |
| [[ | coreutils/test.c | (as test) | (as test: every case runs `[[`) | (as test) |
|---|---|---|---|---|
| Applet | Source | testsuite | difftest | tmux |
| arch | coreutils/uname.c | - | (as uname: cases run `arch`) |  |
| base32 | coreutils/uudecode.c |  | 35/35 |  |
| base64 | coreutils/uudecode.c |  | 33/33 |  |
| cat | coreutils/cat.c | 6/6 | 17/17 | 1/1 |
| cksum | coreutils/cksum.c |  | 16/16 |  |
| cmp | editors/cmp.c | 8/8 | 47/47 | |
| comm | coreutils/comm.c | 8/8 | 28/28 |  |
| crc32 | coreutils/cksum.c |  | 16/16 |  |
| cut | coreutils/cut.c | 46/46 | 61/61 |  |
| date | coreutils/date.c | 7/7 | 206/206 | - |
| diff | editors/diff.c | 18/18 | 146/146 | 1/1 |
| dos2unix | coreutils/dos2unix.c |  | 30/30 |  |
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
| free | procps/free.c |  | 26/26 |  |
| grep | findutils/grep.c | 48/48 (3 skipped as in the reference) | 156/156 | 3/3 |
| head | coreutils/head.c | 3/3 | 42/42 | 4/4 |
| hostid | coreutils/hostid.c | 1/1 | 7/7 |  |
| join | coreutils/join.c | 11/11 | 48/48 |  |
| kill | procps/kill.c |  | 54/54 |  |
| killall | procps/kill.c |  | 38/38 |  |
| killall5 | procps/kill.c |  | 23/23 |  |
| md5sum | coreutils/md5_sha1_sum.c | 3/3 | 28/28 |  |
| nice | coreutils/nice.c |  | 35/35 | 3/3 |
| nl | coreutils/nl.c | 3/3 | 30/30 |  |
| nohup | coreutils/nohup.c |  | 21/21 | 7/7 |
| nproc | coreutils/nproc.c |  | 20/20 |  |
| od | coreutils/od.c | 22/22 | 65/65 |  |
| paste | coreutils/paste.c | 7/7 | 32/32 |  |
| patch | editors/patch.c | 14/14 | 87/87 (1 skipped: the reference segfaults on -p-1) | 1/1 |
| pgrep | procps/pgrep.c |  | 51/51 |  |
| pidof | procps/pidof.c | 4/4 | 25/25 |  |
| pkill | procps/pgrep.c |  | 37/37 |  |
| printenv | coreutils/printenv.c |  | 17/17 |  |
| printf | coreutils/printf.c | 25/25 | 70/70 |  |
| pwdx | procps/pwdx.c |  | 14/14 |  |
| rev | util-linux/rev.c | 4/4 | 23/23 | |
| sed | editors/sed.c | 93/96 (the 3 failures are known bugs and fail in the reference too) | 250/250 | 4/4 |
| seq | coreutils/seq.c | 25/25 | 44/44 |  |
| sha1sum | coreutils/md5_sha1_sum.c | 6/6 | 28/28 |  |
| sha256sum | coreutils/md5_sha1_sum.c | 2/2 | 28/28 |  |
| sha384sum | coreutils/md5_sha1_sum.c | 2/2 | 28/28 |  |
| sha3sum | coreutils/md5_sha1_sum.c | 10/10 | 33/33 |  |
| sha512sum | coreutils/md5_sha1_sum.c | 2/2 | 28/28 |  |
| shuf | coreutils/shuf.c |  | 29/29 |  |
| sleep | coreutils/sleep.c |  | 31/31 | 4/4 |
| sort | coreutils/sort.c | 26/26 | 80/80 |  |
| strings | miscutils/strings.c | 1/1 | 36/36 | |
| sum | coreutils/sum.c | 3/3 | 18/18 |  |
| tac | coreutils/tac.c |  | 19/19 |  |
| tail | coreutils/tail.c | 4/4 | 62/62 | 4/4 |
| test | coreutils/test.c | 19/19 | 44/44 | 3/3 |
| timeout | coreutils/timeout.c |  | 48/48 | 6/6 |
| touch | coreutils/touch.c | 3/3 | 84/84 |  |
| tr | coreutils/tr.c | 11/11 | 60/60 |  |
| true | coreutils/true.c | 2/2 | 1/1 | |
| tsort | coreutils/tsort.c | 20/20 | 28/28 |  |
| tty | coreutils/tty.c |  | 13/13 | 3/3 |
| uname | coreutils/uname.c |  | 27/27 |  |
| unexpand | coreutils/expand.c | 24/24 |  |  |
| uniq | coreutils/uniq.c | 14/14 | 38/38 |  |
| unix2dos | coreutils/dos2unix.c |  | 30/30 |  |
| uptime | procps/uptime.c | 1/1 | 15/15 |  |
| usleep | coreutils/usleep.c |  | 15/15 | 2/2 |
| uudecode | coreutils/uudecode.c |  | 39/39 |  |
| uuencode | coreutils/uuencode.c | 19/19 | 18/18 |  |
| wc | coreutils/wc.c | 5/5 | 40/40 |  |
| xargs | findutils/xargs.c | 12/12 | 97/97 | 6/6 |
| yes | coreutils/yes.c |  | 12/12 | 2/2 |
