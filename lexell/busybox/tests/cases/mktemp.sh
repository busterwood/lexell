## mktemp bare creates tmp.XXXXXX in TMPDIR
mkdir t; TMPDIR=$PWD/t bb mktemp | sed 's|^.*/t/tmp\.[A-Za-z0-9]\{6\}$|OK|'; ls t | sed 's/[A-Za-z0-9]\{6\}$/XXXXXX/'; rm -rf ./* 2>/dev/null; true
## mktemp template
bb mktemp fooXXXXXX | sed 's/[A-Za-z0-9]\{6\}$/XXXXXX/'; ls | sed 's/[A-Za-z0-9]\{6\}$/XXXXXX/'; rm -rf ./* 2>/dev/null; true
## mktemp -d
bb mktemp -d dXXXXXX | sed 's/[A-Za-z0-9]\{6\}$/XXXXXX/'; ls -ld d* | cut -c1-10; rm -rf ./* 2>/dev/null; true
## mktemp file mode is 600
bb mktemp fXXXXXX >/dev/null; ls -l f* | cut -c1-10; rm -rf ./* 2>/dev/null; true
## mktemp -d mode is 700
bb mktemp -d dXXXXXX >/dev/null; ls -ld d* | cut -c1-10; rm -rf ./* 2>/dev/null; true
## mktemp -u does not create
bb mktemp -u fooXXXXXX | sed 's/[A-Za-z0-9]\{6\}$/XXXXXX/'; ls; rm -rf ./* 2>/dev/null; true
## mktemp -u bad template
bb mktemp -u foo; echo "rc=$?"; rm -rf ./* 2>/dev/null; true
## mktemp bad template
bb mktemp foo; echo "rc=$?"; rm -rf ./* 2>/dev/null; true
## mktemp -q bad template
bb mktemp -q foo; echo "rc=$?"; rm -rf ./* 2>/dev/null; true
## mktemp -t uses TMPDIR
mkdir t; TMPDIR=$PWD/t bb mktemp -t xXXXXXX | sed 's|^.*/t/x[A-Za-z0-9]\{6\}$|OK|'; rm -rf ./* 2>/dev/null; true
## mktemp -t without TMPDIR uses /tmp
bb mktemp -t zzbbXXXXXX | sed 's|^/tmp/zzbb[A-Za-z0-9]\{6\}$|OK|' ; rm -f /tmp/zzbb??????; rm -rf ./* 2>/dev/null; true
## mktemp -p dir
mkdir p; bb mktemp -p p aXXXXXX | sed 's|^p/a[A-Za-z0-9]\{6\}$|OK|'; ls p | wc -l; rm -rf ./* 2>/dev/null; true
## mktemp -p dir with trailing slash
mkdir p; bb mktemp -p p/ aXXXXXX | sed 's|^p/a[A-Za-z0-9]\{6\}$|OK|'; rm -rf ./* 2>/dev/null; true
## mktemp -p empty dir name
bb mktemp -p "" aXXXXXX | sed "s|^a[A-Za-z0-9]\{6\}$|OK|"; echo "rc=$?"; rm -rf ./a?????? 2>/dev/null; true
## mktemp --tmpdir with argument
mkdir p; bb mktemp --tmpdir=p aXXXXXX | sed 's|^p/a[A-Za-z0-9]\{6\}$|OK|'; rm -rf ./* 2>/dev/null; true
## mktemp --tmpdir without argument uses TMPDIR
mkdir p; TMPDIR=$PWD/p bb mktemp --tmpdir aXXXXXX | sed 's|^.*/p/a[A-Za-z0-9]\{6\}$|OK|'; rm -rf ./* 2>/dev/null; true
## mktemp --tmpdir without argument and without TMPDIR
bb mktemp --tmpdir zzbbXXXXXX | sed 's|^/tmp/zzbb[A-Za-z0-9]\{6\}$|OK|'; rm -f /tmp/zzbb??????; rm -rf ./* 2>/dev/null; true
## mktemp -p and --tmpdir last one wins
mkdir p q; bb mktemp -p p --tmpdir=q aXXXXXX | sed 's|^.*/a[A-Za-z0-9]\{6\}$|OK|' | cat; ls p q | sed 's/[A-Za-z0-9]\{6\}$/XXXXXX/'; rm -rf ./* 2>/dev/null; true
## mktemp --tmpdir then -p
mkdir p q; bb mktemp --tmpdir=q -p p aXXXXXX >/dev/null; ls p q | sed 's/[A-Za-z0-9]\{6\}$/XXXXXX/'; rm -rf ./* 2>/dev/null; true
## mktemp --directory --quiet --dry-run
bb mktemp --directory --dry-run dXXXXXX | sed 's/[A-Za-z0-9]\{6\}$/XXXXXX/'; ls; bb mktemp --quiet nodir/XXXXXX; echo "rc=$?"; rm -rf ./* 2>/dev/null; true
## mktemp missing directory
bb mktemp nodir/fooXXXXXX; echo "rc=$?"; rm -rf ./* 2>/dev/null; true
## mktemp -d missing directory quiet
bb mktemp -dq nodir/fooXXXXXX; echo "rc=$?"; rm -rf ./* 2>/dev/null; true
## mktemp two operands
bb mktemp aXXXXXX bXXXXXX; echo "rc=$?"; rm -rf ./* 2>/dev/null; true
## mktemp bad option
bb mktemp -z; echo "rc=$?"; rm -rf ./* 2>/dev/null; true
## mktemp template with more X
bb mktemp fooXXXXXXXXXX | sed 's/[A-Za-z0-9]\{10\}$/XXXXXXXXXX/'; rm -rf ./* 2>/dev/null; true
## mktemp template with X not at the end
bb mktemp fooXXXXXXbar; echo "rc=$?"; rm -rf ./* 2>/dev/null; true
## mktemp template with fewer than 6 X
bb mktemp fooXXX; echo "rc=$?"; rm -rf ./* 2>/dev/null; true
## mktemp empty template
bb mktemp ""; echo "rc=$?"; rm -rf ./* 2>/dev/null; true
## mktemp creates distinct names
a=$(bb mktemp fXXXXXX); b=$(bb mktemp fXXXXXX); test "$a" != "$b" && echo different; rm -rf ./* 2>/dev/null; true
## mktemp -dp
mkdir p; bb mktemp -dp p dXXXXXX | sed 's|^p/d[A-Za-z0-9]\{6\}$|OK|'; rm -rf ./* 2>/dev/null; true
## mktemp template in a subdirectory
mkdir s; bb mktemp s/fXXXXXX | sed 's|^s/f[A-Za-z0-9]\{6\}$|OK|'; rm -rf ./* 2>/dev/null; true
## mktemp TMPDIR empty uses /tmp
TMPDIR= bb mktemp -t zzbbXXXXXX | sed 's|^/tmp/zzbb[A-Za-z0-9]\{6\}$|OK|'; rm -f /tmp/zzbb??????; rm -rf ./* 2>/dev/null; true
