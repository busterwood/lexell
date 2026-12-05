# Status

| Applet | Source | testsuite | difftest | tmux |
|---|---|---|---|---|
| cat | coreutils/cat.c | 6/6 | 17/17 | 1/1 |
| cmp | editors/cmp.c | 8/8 | 47/47 | |
| diff | editors/diff.c | 18/18 | 146/146 | 1/1 |
| ed | editors/ed.c | 2/2 | 153/153 | 26/26 |
| egrep | findutils/grep.c | | (see grep) | |
| false | coreutils/false.c | 2/2 | 1/1 | |
| fgrep | findutils/grep.c | | (see grep) | |
| find | findutils/find.c | 13/13 | 113/113 | 3/3 |
| grep | findutils/grep.c | 48/48 (3 skipped as in the reference) | 156/156 | 3/3 |
| patch | editors/patch.c | 14/14 | 87/87 (1 skipped: the reference segfaults on -p-1) | 1/1 |
| rev | util-linux/rev.c | 4/4 | 23/23 | |
| sed | editors/sed.c | 93/96 (the 3 failures are known bugs and fail in the reference too) | 250/250 | 4/4 |
| strings | miscutils/strings.c | 1/1 | 36/36 | |
| true | coreutils/true.c | 2/2 | 1/1 | |
| xargs | findutils/xargs.c | 12/12 | 97/97 | 6/6 |
