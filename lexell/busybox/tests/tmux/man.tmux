## man shows a page in the pager
$ mkdir -p m/man1; printf '.TH FOO 1\n.SH NAME\nfoo \\- a test\n.SH DESCRIPTION\nHello world.\n' > m/man1/foo.1
run MANPATH=$PWD/m bb man foo
sleep 0.5
snap
keys q
wait
snap
## man pager scrolls a long page
$ mkdir -p m/man1; (printf '.TH LONG 1\n.SH NAME\nlong \\- page\n.SH DESCRIPTION\n'; for i in $(seq 1 80); do printf 'Line number %d of the page.\n.br\n' $i; done) > m/man1/long.1
run MANPATH=$PWD/m bb man long
sleep 0.5
keys Space
sleep 0.3
snap
keys q
wait
snap
## man on a narrow terminal wraps to the width [size=50x20]
$ mkdir -p m/man1; printf '.TH W 1\n.SH NAME\nw \\- wide\n.SH DESCRIPTION\nThis paragraph is long enough that it has to be wrapped to fit the narrow terminal width that is in use.\n' > m/man1/w.1
run MANPATH=$PWD/m bb man w
sleep 0.5
snap
keys q
wait
snap
## man with a missing page on a terminal
run bb man nosuchpage; echo "rc=$?"
wait
snap
## man -w on a terminal
$ mkdir -p m/man1; : > m/man1/foo.1
run MANPATH=$PWD/m bb man -w foo | sed "s|$PWD|CASE|"
wait
snap
## man cat page through the pager on a terminal
$ mkdir -p m/cat1; printf 'pre-formatted page\nsecond line\n' > m/cat1/pre.1
run MANPATH=$PWD/m bb man pre
sleep 0.5
snap
keys q
wait
snap
