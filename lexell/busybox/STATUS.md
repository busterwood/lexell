# Status

|---|---|---|---|---|
| Applet | Source | testsuite | difftest | tmux |
| bunzip2 | archival/bunzip2.c | 12/12 (+5 bzcat) | 44/44 (with bzcat) |  |
| bzcat | archival/bunzip2.c | 5/5 | in bunzip2 cases |  |
| cat | coreutils/cat.c | 6/6 | 17/17 | 1/1 |
| false | coreutils/false.c | 2/2 | 1/1 | |
| gunzip | archival/gzip.c | 6/6 | 56/56 (with zcat) |  |
| gzip | archival/gzip.c | 3/3, 1 untested (levels off) | 55/55 | 4/4 |
| lzcat | archival/unlzma.c | in unlzma | in unlzma cases |  |
| lzma | archival/unlzma.c | in unlzma | in unlzma cases |  |
| true | coreutils/true.c | 2/2 | 1/1 | |
| unlzma | archival/unlzma.c | 3/3 | 34/34 (with lzcat, lzma) |  |
| unxz | archival/unxz.c | no upstream tests | 55/55 (with xzcat, xz) |  |
| xz | archival/unxz.c | no upstream tests | in unxz cases |  |
| xzcat | archival/unxz.c | no upstream tests | in unxz cases |  |
| zcat | archival/gzip.c | in gunzip | in gunzip cases |  |
