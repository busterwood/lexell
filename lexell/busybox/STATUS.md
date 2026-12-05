# Status

| Applet | Source | testsuite | difftest | tmux |
|---|---|---|---|---|
| bunzip2 | archival/bbunzip.c | 12/12 (+5 bzcat) | 44/44 (with bzcat) |  |
| bzcat | archival/bbunzip.c | 5/5 | in bunzip2 cases |  |
| bzip2 | archival/bzip2.c | no upstream tests | 61/61 | 4/4 |
| cat | coreutils/cat.c | 6/6 | 17/17 | 1/1 |
| cpio | archival/cpio.c | 8/9 + 1 skipped (hardlinks listing fails on the reference too) | 115/115 | |
| dpkg-deb | archival/dpkg_deb.c | 2/2 | 55/55 | |
| false | coreutils/false.c | 2/2 | 1/1 | |
| gunzip | archival/bbunzip.c | 6/6 | 56/56 (with zcat) |  |
| gzip | archival/gzip.c | 3/3, 1 untested (levels off) | 55/55 | 4/4 |
| lzcat | archival/bbunzip.c | in unlzma | in unlzma cases |  |
| lzma | archival/bbunzip.c | in unlzma | in unlzma cases |  |
| lzop | archival/lzop.c | 3/3 | 99/99 | |
| rpm | archival/rpm.c | none upstream | 45/45 | |
| rpm2cpio | archival/rpm.c | none upstream | 16/16 | |
| tar | archival/tar.c | 31/33 with the uudecode shim (read-only dir fails on the reference too; "Symlink attack" differs only by GNU ls vs BusyBox ls error text) | 147/147 | |
| true | coreutils/true.c | 2/2 | 1/1 | |
| unlzma | archival/bbunzip.c | 3/3 | 34/34 (with lzcat, lzma) |  |
| unxz | archival/bbunzip.c | no upstream tests | 55/55 (with xzcat, xz) |  |
| unzip | archival/unzip.c | 2/4 (the 2 lzma tests fail the same way on the reference) | 132/132 | 7/7 |
| xz | archival/bbunzip.c | no upstream tests | in unxz cases |  |
| xzcat | archival/bbunzip.c | no upstream tests | in unxz cases |  |
| zcat | archival/bbunzip.c | in gunzip | in gunzip cases |  |
