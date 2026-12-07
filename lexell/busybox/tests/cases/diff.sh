## diff identical
printf 'a\nb\n' > x; cp x y; bb diff x y; echo rc=$?
## diff change one line
printf 'a\nb\nc\n' > x; printf 'a\nB\nc\n' > y; bb diff x y; echo rc=$?
## diff add line
printf 'a\nc\n' > x; printf 'a\nb\nc\n' > y; bb diff x y
## diff delete line
printf 'a\nb\nc\n' > x; printf 'a\nc\n' > y; bb diff x y
## diff add at start
printf 'b\n' > x; printf 'a\nb\n' > y; bb diff x y
## diff add at end
printf 'a\n' > x; printf 'a\nb\n' > y; bb diff x y
## diff all different
printf 'a\nb\n' > x; printf 'c\nd\ne\n' > y; bb diff x y
## diff first empty
printf '' > x; printf 'a\nb\n' > y; bb diff x y
## diff second empty
printf 'a\nb\n' > x; printf '' > y; bb diff x y
## diff both empty
printf '' > x; printf '' > y; bb diff x y; echo rc=$?
## diff one hunk
seq 1 10 > x; seq 1 10 | grep -v '^5$' > y; bb diff x y
## diff two far hunks
seq 1 40 > x; seq 1 40 | grep -v -e '^3$' -e '^35$' > y; bb diff x y
## diff two near hunks merge
seq 1 20 > x; seq 1 20 | grep -v -e '^5$' -e '^10$' > y; bb diff x y
## diff hunks exactly 2U+1 apart
seq 1 30 > x; seq 1 30 | grep -v -e '^5$' -e '^12$' > y; bb diff x y
## diff hunks 2U+2 apart
seq 1 30 > x; seq 1 30 | grep -v -e '^5$' -e '^13$' > y; bb diff x y
## diff -U 0
seq 1 10 > x; seq 1 10 | grep -v '^5$' > y; bb diff -U 0 x y
## diff -U 1
seq 1 10 > x; seq 1 10 | grep -v '^5$' > y; bb diff -U 1 x y
## diff -U9
seq 1 10 > x; seq 1 10 | grep -v '^5$' > y; bb diff -U9 x y
## diff --unified
seq 1 10 > x; seq 1 10 | grep -v '^5$' > y; bb diff --unified 1 x y
## diff --unified=2
seq 1 10 > x; seq 1 10 | grep -v '^5$' > y; bb diff --unified=2 x y
## diff -u accepted
printf 'a\n' > x; printf 'b\n' > y; bb diff -u x y
## diff -U bad
printf 'a\n' > x; printf 'b\n' > y; bb diff -U x x y; echo rc=$?
## diff -U negative
printf 'a\n' > x; printf 'b\n' > y; bb diff -U -1 x y 2>&1; echo rc=$?
## diff -L labels
printf 'a\n' > x; printf 'b\n' > y; bb diff -L one -L two x y
## diff -L one label
printf 'a\n' > x; printf 'b\n' > y; bb diff -L one x y
## diff --label
printf 'a\n' > x; printf 'b\n' > y; bb diff --label A --label B x y
## diff -L three labels
printf 'a\n' > x; printf 'b\n' > y; bb diff -L 1 -L 2 -L 3 x y
## diff -q different
printf 'a\n' > x; printf 'b\n' > y; bb diff -q x y; echo rc=$?
## diff -q same
printf 'a\n' > x; cp x y; bb diff -q x y; echo rc=$?
## diff --brief
printf 'a\n' > x; printf 'b\n' > y; bb diff --brief x y
## diff -s same
printf 'a\n' > x; cp x y; bb diff -s x y; echo rc=$?
## diff --report-identical-files
printf 'a\n' > x; cp x y; bb diff --report-identical-files x y
## diff -s different
printf 'a\n' > x; printf 'b\n' > y; bb diff -s x y
## diff -i
printf 'Hello\nWorld\n' > x; printf 'hello\nWORLD\n' > y; bb diff -i x y; echo rc=$?
## diff --ignore-case
printf 'Hello\n' > x; printf 'hello\n' > y; bb diff --ignore-case x y; echo rc=$?
## diff without -i
printf 'Hello\n' > x; printf 'hello\n' > y; bb diff x y
## diff -b
printf 'a  b\nc\n' > x; printf 'a b\nc\n' > y; bb diff -b x y; echo rc=$?
## diff -b trailing space
printf 'a b  \n' > x; printf 'a b\n' > y; bb diff -b x y; echo rc=$?
## diff -b leading space
printf '  a\n' > x; printf 'a\n' > y; bb diff -b x y; echo rc=$?
## diff -b tabs
printf 'a\tb\n' > x; printf 'a   b\n' > y; bb diff -b x y; echo rc=$?
## diff without -b
printf 'a  b\n' > x; printf 'a b\n' > y; bb diff x y
## diff -w
printf 'a b\n' > x; printf 'ab\n' > y; bb diff -w x y; echo rc=$?
## diff -w with real change
printf 'a b\nc\n' > x; printf 'ab\nd\n' > y; bb diff -w x y; echo rc=$?
## diff --ignore-all-space
printf 'a b\n' > x; printf 'ab\n' > y; bb diff --ignore-all-space x y; echo rc=$?
## diff --ignore-space-change
printf 'a  b\n' > x; printf 'a b\n' > y; bb diff --ignore-space-change x y; echo rc=$?
## diff -B blank lines only
printf 'a\n\nb\n' > x; printf 'a\nb\n' > y; bb diff -B x y; echo rc=$?
## diff -B mixed
printf 'a\n\nb\nc\n' > x; printf 'a\nb\nd\n' > y; bb diff -B x y; echo rc=$?
## diff without -B blank
printf 'a\n\nb\n' > x; printf 'a\nb\n' > y; bb diff x y
## diff --ignore-blank-lines
printf 'a\n\nb\n' > x; printf 'a\nb\n' > y; bb diff --ignore-blank-lines x y; echo rc=$?
## diff -t expand tabs
printf 'a\tb\n' > x; printf 'a\tc\n' > y; bb diff -t x y | od -c | head -8
## diff -T initial tab
printf 'a\n' > x; printf 'b\n' > y; bb diff -T x y | od -c | head -8
## diff -tT
printf '\ta\n' > x; printf '\tb\n' > y; bb diff -tT x y | od -c | head -8
## diff --expand-tabs
printf '\ta\n' > x; printf '\tb\n' > y; bb diff --expand-tabs x y | od -c | head -8
## diff --initial-tab
printf 'a\n' > x; printf 'b\n' > y; bb diff --initial-tab x y | od -c | head -8
## diff -d
seq 1 100 > x; seq 1 100 | grep -v '7' > y; bb diff -d x y
## diff --minimal
seq 1 50 > x; seq 1 50 | grep -v '3' > y; bb diff --minimal x y
## diff no newline at end first
printf 'a\nb' > x; printf 'a\nb\n' > y; bb diff x y
## diff no newline at end second
printf 'a\nb\n' > x; printf 'a\nb' > y; bb diff x y
## diff no newline at end both
printf 'a\nb' > x; printf 'a\nc' > y; bb diff x y
## diff no newline both same
printf 'a\nb' > x; printf 'a\nb' > y; bb diff x y; echo rc=$?
## diff no newline single line
printf 'a' > x; printf 'b' > y; bb diff x y
## diff single line empty vs no newline
printf '' > x; printf 'a' > y; bb diff x y
## diff binary
printf 'a\0b\n' > x; printf 'a\0c\n' > y; bb diff x y; echo rc=$?
## diff binary one side
printf 'a\0b\n' > x; printf 'abc\n' > y; bb diff x y; echo rc=$?
## diff binary -a
printf 'a\0b\n' > x; printf 'a\0c\n' > y; bb diff -a x y | od -c | head -8
## diff --text
printf 'a\0b\n' > x; printf 'a\0c\n' > y; bb diff --text x y | od -c | head -8
## diff binary identical
printf 'a\0b\n' > x; cp x y; bb diff x y; echo rc=$?
## diff missing file
printf 'a\n' > x; bb diff x nonexist; echo rc=$?
## diff missing first file
printf 'a\n' > x; bb diff nonexist x; echo rc=$?
## diff missing -N
printf 'a\n' > x; bb diff -N x nonexist; echo rc=$?
## diff missing both -N
bb diff -N a b; echo rc=$?
## diff -N with first missing
printf 'a\n' > x; bb diff -N nonexist x; echo rc=$?
## diff one arg
printf 'a\n' > x; bb diff x 2>&1 | head -3; echo rc=$?
## diff three args
printf 'a\n' > x; bb diff x x x 2>&1 | head -3
## diff stdin first
printf 'a\n' > y; printf 'b\n' | bb diff - y; echo rc=$?
## diff stdin second
printf 'a\n' > x; printf 'b\n' | bb diff x -; echo rc=$?
## diff stdin both
printf 'a\n' | bb diff - -; echo rc=$?
## diff stdin same content
printf 'a\n' > x; printf 'a\n' | bb diff - x; echo rc=$?
## diff stdin redirected file
printf 'a\n' > x; printf 'b\n' > y; bb diff - x < y; echo rc=$?
## diff stdin and dir
mkdir d; bb diff - d < /dev/null; echo rc=$?
## diff same file
printf 'a\n' > x; bb diff x x; echo rc=$?
## diff hard link
printf 'a\n' > x; ln x y; bb diff x y; echo rc=$?
## diff symlink
printf 'a\n' > x; ln -s x y; bb diff x y; echo rc=$?
## diff file against dir
mkdir d; printf 'a\n' > x; printf 'b\n' > d/x; bb diff x d
## diff dir against file
mkdir d; printf 'a\n' > x; printf 'b\n' > d/x; bb diff d x
## diff file against dir missing
mkdir d; printf 'a\n' > x; bb diff x d; echo rc=$?
## diff dirs same
mkdir a b; echo 1 > a/f; echo 1 > b/f; bb diff a b; echo rc=$?
## diff dirs different file
mkdir a b; echo 1 > a/f; echo 2 > b/f; bb diff a b; echo rc=$?
## diff dirs only in
mkdir a b; echo 1 > a/f; echo 1 > b/g; bb diff a b; echo rc=$?
## diff dirs -N
mkdir a b; echo 1 > a/f; echo 1 > b/g; bb diff -N a b; echo rc=$?
## diff dirs subdirs not recursive
mkdir -p a/s b/s; echo 1 > a/s/f; echo 2 > b/s/f; bb diff a b; echo rc=$?
## diff dirs -r
mkdir -p a/s b/s; echo 1 > a/s/f; echo 2 > b/s/f; bb diff -r a b; echo rc=$?
## diff --recursive
mkdir -p a/s b/s; echo 1 > a/s/f; echo 2 > b/s/f; bb diff --recursive a b; echo rc=$?
## diff -r only in subdir
mkdir -p a/s b; echo 1 > a/s/f; bb diff -r a b; echo rc=$?
## diff -r only in subdir -N
mkdir -p a/s b; echo 1 > a/s/f; bb diff -rN a b; echo rc=$?
## diff -r nested
mkdir -p a/s/t b/s/t; echo 1 > a/s/t/f; echo 2 > b/s/t/f; echo x > a/top; echo x > b/top; bb diff -r a b; echo rc=$?
## diff -r several files sorted
mkdir a b; for n in z y x w; do echo $n > a/$n; echo $n$n > b/$n; done; bb diff -r a b
## diff dir listing order dots
mkdir a b; for n in .h b B a _x 1; do echo $n > a/$n; done; bb diff a b
## diff dir file vs dir entry
mkdir -p a/s b; echo 1 > b/s; bb diff a b; echo rc=$?
## diff dir entry types differ
mkdir -p a/s b; echo 1 > b/s; mkdir b/t; echo 1 > a/t; bb diff a b; echo rc=$?
## diff dir file against subdir
mkdir -p a/s b/s; echo 1 > a/n; mkdir b/n; bb diff a b; echo rc=$?
## diff dir fifo
mkdir a b; mkfifo a/p; mkfifo b/p; bb diff a b; echo rc=$?
## diff dir symlink to file
mkdir a b; echo 1 > a/f; ln -s f a/l; echo 1 > b/f; echo 1 > b/l; bb diff a b; echo rc=$?
## diff dir dangling symlink
mkdir a b; ln -s nowhere a/l; bb diff a b; echo rc=$?
## diff --no-dereference
mkdir a b; echo 1 > a/f; ln -s f a/l; echo 1 > b/f; echo 1 > b/l; bb diff --no-dereference a b; echo rc=$?
## diff -S start
mkdir a b; for n in a b c d; do echo 1 > a/$n; echo 2 > b/$n; done; bb diff -S c a b; echo rc=$?
## diff --starting-file
mkdir a b; for n in a b c d; do echo 1 > a/$n; echo 2 > b/$n; done; bb diff --starting-file=c a b
## diff dir with trailing slash
mkdir a b; echo 1 > a/f; echo 2 > b/f; bb diff a/ b/
## diff dir to dir with double slashes
mkdir a b; echo 1 > a/f; echo 2 > b/f; bb diff a// b//; echo rc=$?
## diff -r -N tree
mkdir -p a/s b; echo 1 > a/s/f; bb diff -rN a b; echo rc=$?
## diff -q dirs
mkdir a b; echo 1 > a/f; echo 2 > b/f; echo 3 > a/g; bb diff -q a b; echo rc=$?
## diff -s dirs
mkdir a b; echo 1 > a/f; echo 1 > b/f; bb diff -s a b; echo rc=$?
## diff -r -q
mkdir -p a/s b/s; echo 1 > a/s/f; echo 2 > b/s/f; bb diff -rq a b; echo rc=$?
## diff dir empty vs empty
mkdir a b; bb diff a b; echo rc=$?
## diff dir binary files
mkdir a b; printf 'a\0' > a/f; printf 'b\0' > b/f; bb diff a b; echo rc=$?
## diff dir unreadable file
mkdir a b; echo 1 > a/f; echo 2 > b/f; chmod 000 a/f; bb diff a b 2>&1; echo rc=$?; chmod 644 a/f
## diff unreadable file -s
echo 1 > x; echo 2 > y; chmod 000 x; bb diff -s x y 2>&1; echo rc=$?; chmod 644 x
## diff dev null
printf 'a\n' > x; bb diff /dev/null x
## diff long common prefix suffix
seq 1 1000 > x; seq 1 1000 | grep -v -x 500 > y; bb diff x y
## diff many changes
seq 1 200 > x; seq 1 200 | awk 'NR%7!=0' > y; bb diff x y | md5sum
## diff many changes -U1
seq 1 200 > x; seq 1 200 | awk 'NR%7!=0' > y; bb diff -U1 x y | md5sum
## diff moved block
seq 1 20 > x; (seq 11 20; seq 1 10) > y; bb diff x y
## diff repeated lines
printf 'a\na\na\nb\n' > x; printf 'a\nb\na\na\n' > y; bb diff x y
## diff all same lines vs fewer
printf 'a\na\na\na\n' > x; printf 'a\na\n' > y; bb diff x y
## diff swapped
printf 'a\nb\n' > x; printf 'b\na\n' > y; bb diff x y
## diff interleaved
printf '1\n3\n5\n7\n' > x; printf '2\n3\n4\n7\n8\n' > y; bb diff x y
## diff empty lines
printf '\n\n\na\n' > x; printf '\n\nb\n' > y; bb diff x y
## diff long lines
head -c 5000 /dev/zero | tr '\0' a > x; echo >> x; head -c 5000 /dev/zero | tr '\0' b > y; echo >> y; bb diff x y | md5sum
## diff CRLF
printf 'a\r\nb\r\n' > x; printf 'a\nb\n' > y; bb diff x y | od -c | head
## diff high bytes
printf '\xff\xfe\n' > x; printf '\xff\xfd\n' > y; bb diff x y | od -c | head
## diff output closed pipe
seq 1 5000 > x; seq 2 5001 > y; bb diff x y | head -2
## diff to /dev/full
printf 'a\n' > x; printf 'b\n' > y; bb diff x y > /dev/full; echo rc=$?
## diff bad option
printf 'a\n' > x; bb diff -Z x x 2>&1 | head -2; echo rc=$?
## diff -p accepted
printf 'a\n' > x; printf 'b\n' > y; bb diff -p x y
## diff -E accepted
printf 'a\n' > x; printf 'b\n' > y; bb diff -E x y
## diff --show-c-function
printf 'a\n' > x; printf 'b\n' > y; bb diff --show-c-function x y
## diff --ignore-tab-expansion
printf 'a\n' > x; printf 'b\n' > y; bb diff --ignore-tab-expansion x y
## diff -ibw combined
printf 'A  b\nX\n' > x; printf 'a b\nY\n' > y; bb diff -ibw x y
## diff -r file args
echo 1 > x; echo 2 > y; bb diff -r x y
## diff -N dir with missing dir
mkdir a; echo 1 > a/f; bb diff -N a b; echo rc=$?
## diff tab alignment
printf 'ab\tc\n' > x; printf 'ab\td\n' > y; bb diff -t x y | od -c | head
## diff -t 8 col wrap
printf '12345678\tc\n' > x; printf '12345678\td\n' > y; bb diff -t x y | od -c | head
## diff hunk header single line
printf 'a\n' > x; printf 'a\nb\n' > y; bb diff -U0 x y
## diff hunk header zero length
seq 1 3 > x; seq 1 3 | grep -v -x 2 > y; bb diff -U0 x y
## diff hunk header add middle
seq 1 3 > x; (echo 1; echo 1.5; echo 2; echo 3) > y; bb diff -U0 x y
## diff context beyond file
seq 1 4 > x; seq 1 4 | grep -v -x 2 > y; bb diff -U10 x y
