## patch basic stdin
printf 'one\ntwo\nthree\n' > a
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch < p; echo rc=$?; cat a
## patch -i
printf 'one\ntwo\nthree\n' > a
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch -i p; echo rc=$?; cat a
## patch --input
printf 'one\ntwo\nthree\n' > a
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch --input p; echo rc=$?; cat a
## patch --input=
printf 'one\ntwo\nthree\n' > a
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch --input=p; echo rc=$?; cat a
## patch FILE PATCHFILE
printf 'one\ntwo\nthree\n' > a
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch a p; echo rc=$?; cat a
## patch FILE overrides name
printf 'one\ntwo\nthree\n' > other
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch other < p; echo rc=$?; cat other
## patch -R
printf 'one\nTWO\nthree\n' > a
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch -R < p; echo rc=$?; cat a
## patch --reverse
printf 'one\nTWO\nthree\n' > a
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch --reverse < p; echo rc=$?; cat a
## patch -u accepted
printf 'one\ntwo\nthree\n' > a
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch -u < p; echo rc=$?; cat a
## patch --unified accepted
printf 'one\ntwo\nthree\n' > a
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch --unified < p; echo rc=$?; cat a
## patch hunk fails
printf 'one\nXXX\nthree\n' > a
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch < p; echo rc=$?; cat a; ls
## patch hunk fails exit status
printf 'x\n' > a
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch < p 2>/dev/null; echo rc=$?
## patch already applied
printf 'one\nTWO\nthree\n' > a
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch < p; echo rc=$?; cat a
## patch -N already applied
printf 'one\nTWO\nthree\n' > a
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch -N < p; echo rc=$?; cat a
## patch --forward already applied
printf 'one\nTWO\nthree\n' > a
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch --forward < p; echo rc=$?; cat a
## patch -N applies normally
printf 'one\ntwo\nthree\n' > a
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch -N < p; echo rc=$?; cat a
## patch -R -N
printf 'one\ntwo\nthree\n' > a
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch -R -N < p; echo rc=$?; cat a
## patch --dry-run
printf 'one\ntwo\nthree\n' > a
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch --dry-run < p; echo rc=$?; cat a; ls
## patch --dry-run fail
printf 'x\n' > a
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch --dry-run < p; echo rc=$?; cat a; ls
## patch --dry-run create
cat > p <<'EOF'
--- /dev/null
+++ new
@@ -0,0 +1,2 @@
+a
+b
EOF
bb patch --dry-run < p; echo rc=$?; ls
## patch missing target
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch < p; echo rc=$?; ls
## patch -p0
mkdir d; printf 'one\ntwo\nthree\n' > d/a
cat > p <<'EOF'
--- d/a
+++ d/a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch -p0 < p; echo rc=$?; cat d/a
## patch -p1
mkdir d; printf 'one\ntwo\nthree\n' > d/a
cat > p <<'EOF'
--- x/d/a
+++ y/d/a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch -p1 < p; echo rc=$?; cat d/a
## patch -p2
mkdir d; printf 'one\ntwo\nthree\n' > d/a
cat > p <<'EOF'
--- x/y/d/a
+++ x/y/d/a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch -p 2 < p; echo rc=$?; cat d/a
## patch -p too many
printf 'one\ntwo\nthree\n' > a
cat > p <<'EOF'
--- a
+++ a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch -p5 < p; echo rc=$?; cat a
## patch -p negative: the reference segfaults [skip]
mkdir d; printf 'one\ntwo\nthree\n' > d/a
cat > p <<'EOF'
--- d/a
+++ d/a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch -p-1 < p; echo rc=$?; cat d/a
## patch -p bad
echo x | bb patch -px; echo rc=$?
## patch --strip
mkdir d; printf 'one\ntwo\nthree\n' > d/a
cat > p <<'EOF'
--- x/d/a
+++ x/d/a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch --strip=1 < p; echo rc=$?; cat d/a
## patch no -p full path name
mkdir d; printf 'one\ntwo\nthree\n' > a
cat > p <<'EOF'
--- d/a
+++ d/a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch < p; echo rc=$?; ls
## patch dir///dir
mkdir d; printf 'one\ntwo\nthree\n' > d/a
cat > p <<'EOF'
--- d///a
+++ d///a
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
EOF
bb patch < p; echo rc=$?; cat d/a
## patch creates new file
cat > p <<'EOF'
--- /dev/null
+++ new
@@ -0,0 +1,2 @@
+a
+b
EOF
bb patch < p; echo rc=$?; cat new
## patch creates new file in new dirs
cat > p <<'EOF'
--- /dev/null
+++ x/y/new
@@ -0,0 +1,2 @@
+a
+b
EOF
bb patch < p; echo rc=$?; cat x/y/new; ls -R
## patch create existing fails
echo old > new
cat > p <<'EOF'
--- /dev/null
+++ new
@@ -0,0 +1,2 @@
+a
+b
EOF
bb patch < p; echo rc=$?; cat new
## patch create with epoch date
cat > p <<'EOF'
--- old	1970-01-01 00:00:00.000000000 +0000
+++ new	2020-01-01 00:00:00.000000000 +0000
@@ -0,0 +1,1 @@
+a
EOF
bb patch < p; echo rc=$?; cat new
## patch delete file
printf 'a\nb\n' > f
cat > p <<'EOF'
--- f
+++ /dev/null
@@ -1,2 +0,0 @@
-a
-b
EOF
bb patch < p; echo rc=$?; ls; wc -c f
## patch delete file -E
printf 'a\nb\n' > f
cat > p <<'EOF'
--- f
+++ /dev/null
@@ -1,2 +0,0 @@
-a
-b
EOF
bb patch -E < p; echo rc=$?; ls
## patch --remove-empty-files
printf 'a\nb\n' > f
cat > p <<'EOF'
--- f
+++ /dev/null
@@ -1,2 +0,0 @@
-a
-b
EOF
bb patch --remove-empty-files < p; echo rc=$?; ls
## patch -E dry run
printf 'a\nb\n' > f
cat > p <<'EOF'
--- f
+++ /dev/null
@@ -1,2 +0,0 @@
-a
-b
EOF
bb patch -E --dry-run < p; echo rc=$?; ls
## patch -R of creation
printf 'a\nb\n' > new
cat > p <<'EOF'
--- /dev/null
+++ new
@@ -0,0 +1,2 @@
+a
+b
EOF
bb patch -R -E < p; echo rc=$?; ls
## patch two hunks
seq 1 30 > a
cat > p <<'EOF'
--- a
+++ a
@@ -2,3 +2,3 @@
 2
-3
+three
 4
@@ -26,3 +26,3 @@
 26
-27
+twentyseven
 28
EOF
bb patch < p; echo rc=$?; cat a | tr '\n' ' '
## patch second hunk fails
seq 1 30 | grep -v -x 27 > a
cat > p <<'EOF'
--- a
+++ a
@@ -2,3 +2,3 @@
 2
-3
+three
 4
@@ -26,3 +26,3 @@
 26
-27
+twentyseven
 28
EOF
bb patch < p; echo rc=$?; cat a | tr '\n' ' '; ls
## patch first hunk fails second ignored
seq 1 30 | grep -v -x 3 > a
cat > p <<'EOF'
--- a
+++ a
@@ -2,3 +2,3 @@
 2
-3
+three
 4
@@ -26,3 +26,3 @@
 26
-27
+twentyseven
 28
EOF
bb patch < p; echo rc=$?; cat a | tr '\n' ' '; ls
## patch two files
printf 'a\n' > f1; printf 'b\n' > f2
cat > p <<'EOF'
--- f1
+++ f1
@@ -1 +1 @@
-a
+A
--- f2
+++ f2
@@ -1 +1 @@
-b
+B
EOF
bb patch < p; echo rc=$?; cat f1 f2
## patch hunk header without counts
printf 'a\n' > f
cat > p <<'EOF'
--- f
+++ f
@@ -1 +1 @@
-a
+A
EOF
bb patch < p; echo rc=$?; cat f
## patch +++ before ---
printf 'a\n' > f
cat > p <<'EOF'
+++ f
--- f
@@ -1 +1 @@
-a
+A
EOF
bb patch < p; echo rc=$?; cat f
## patch only +++
printf 'a\n' > f
cat > p <<'EOF'
+++ f
@@ -1 +1 @@
-a
+A
EOF
bb patch < p; echo rc=$?; cat f
## patch only ---
printf 'a\n' > f
cat > p <<'EOF'
--- f
@@ -1 +1 @@
-a
+A
EOF
bb patch < p; echo rc=$?; cat f; ls
## patch junk before diff
printf 'a\n' > f
cat > p <<'EOF'
Index: f
=====
diff -u f f
--- f
+++ f
@@ -1 +1 @@
-a
+A
EOF
bb patch < p; echo rc=$?; cat f
## patch trailing junk
printf 'a\n' > f
cat > p <<'EOF'
--- f
+++ f
@@ -1 +1 @@
-a
+A
-- 
2.0
EOF
bb patch < p; echo rc=$?; cat f
## patch tab date in names
printf 'a\n' > f
cat > p <<'EOF'
--- f	2001-01-01 00:00:00
+++ f	2002-01-01 00:00:00
@@ -1 +1 @@
-a
+A
EOF
bb patch < p; echo rc=$?; cat f
## patch name with backslash tab
printf 'a\n' > 'f g'
cat > p <<'EOF'
--- f g
+++ f g
@@ -1 +1 @@
-a
+A
EOF
bb patch < p; echo rc=$?; cat 'f g'
## patch empty context line
printf 'a\n\nb\n' > f
printf -- '--- f\n+++ f\n@@ -1,3 +1,3 @@\n a\n\n-b\n+B\n' > p
bb patch < p; echo rc=$?; cat f
## patch no newline at end of old
printf 'a\nb' > f
cat > p <<'EOF'
--- f
+++ f
@@ -1,2 +1,3 @@
 a
-b
\ No newline at end of file
+b
+c
EOF
bb patch < p; echo rc=$?; od -c f | head -3
## patch no newline at end of new
printf 'a\nb\n' > f
cat > p <<'EOF'
--- f
+++ f
@@ -1,2 +1,2 @@
 a
-b
+B
\ No newline at end of file
EOF
bb patch < p; echo rc=$?; od -c f | head -3
## patch -R no newline
printf 'a\nB' > f
cat > p <<'EOF'
--- f
+++ f
@@ -1,2 +1,2 @@
 a
-b
+B
\ No newline at end of file
EOF
bb patch -R < p; echo rc=$?; od -c f | head -3
## patch no newline context last
printf 'a\nb' > f
cat > p <<'EOF'
--- f
+++ f
@@ -1,2 +1,2 @@
-a
+A
 b
\ No newline at end of file
EOF
bb patch < p; echo rc=$?; od -c f | head -3
## patch file lacks final newline
printf 'a\nb' > f
cat > p <<'EOF'
--- f
+++ f
@@ -1,2 +1,2 @@
-a
+A
 b
EOF
bb patch < p; echo rc=$?; od -c f | head -3
## patch hunk at beginning
seq 1 5 > f
cat > p <<'EOF'
--- f
+++ f
@@ -1,3 +1,2 @@
-1
 2
 3
EOF
bb patch < p; echo rc=$?; cat f | tr '\n' ' '
## patch hunk at end
seq 1 5 > f
cat > p <<'EOF'
--- f
+++ f
@@ -3,3 +3,4 @@
 3
 4
 5
+6
EOF
bb patch < p; echo rc=$?; cat f | tr '\n' ' '
## patch hunk at end needs EOF
seq 1 6 > f
cat > p <<'EOF'
--- f
+++ f
@@ -3,3 +3,4 @@
 3
 4
 5
+X
EOF
bb patch < p; echo rc=$?; cat f | tr '\n' ' '
## patch line numbers ignored
seq 1 10 > f
cat > p <<'EOF'
--- f
+++ f
@@ -100,3 +100,3 @@
 4
-5
+five
 6
EOF
bb patch < p; echo rc=$?; cat f | tr '\n' ' '
## patch hunk matches later occurrence
printf 'x\ny\nx\ny\n' > f
cat > p <<'EOF'
--- f
+++ f
@@ -3,2 +3,2 @@
 x
-y
+Y
EOF
bb patch < p; echo rc=$?; cat f | tr '\n' ' '
## patch pure addition zero context
seq 1 3 > f
cat > p <<'EOF'
--- f
+++ f
@@ -1,0 +2,1 @@
+new
EOF
bb patch < p; echo rc=$?; cat f | tr '\n' ' '
## patch pure deletion
seq 1 5 > f
cat > p <<'EOF'
--- f
+++ f
@@ -2,2 +1,0 @@
-2
-3
EOF
bb patch < p; echo rc=$?; cat f | tr '\n' ' '
## patch really
cat > p <<'EOF'
--- f
+++ f
@@ -1,0 +1,0 @@
EOF
bb patch < p; echo rc=$?
## patch ignored mode kept
printf 'a\n' > f; chmod 751 f
cat > p <<'EOF'
--- f
+++ f
@@ -1 +1 @@
-a
+A
EOF
bb patch < p; echo rc=$?; stat -c %a f; cat f
## patch dev null newname
cat > p <<'EOF'
--- a
+++ /dev/null
@@ -1 +0,0 @@
-x
EOF
echo x > a; bb patch < p; echo rc=$?; ls
## patch reversed hunk warning
printf 'a\nB\nc\n' > f
cat > p <<'EOF'
--- f
+++ f
@@ -1,3 +1,3 @@
 a
-b
+B
 c
EOF
bb patch < p; echo rc=$?; cat f
## patch fuzz not supported
printf 'a\nX\nc\n' > f
cat > p <<'EOF'
--- f
+++ f
@@ -1,3 +1,3 @@
 a
-b
+B
 c
EOF
bb patch < p; echo rc=$?; cat f
## patch from file with -i and FILE
printf 'a\n' > f
cat > p <<'EOF'
--- zzz
+++ zzz
@@ -1 +1 @@
-a
+A
EOF
bb patch -i p f; echo rc=$?; cat f
## patch -i missing
bb patch -i nonexist; echo rc=$?
## patch patch file missing
printf 'a\n' > f; bb patch f nonexist; echo rc=$?
## patch empty patch
: > p; printf 'a\n' > f; bb patch < p; echo rc=$?; cat f
## patch garbage patch
printf 'hello\nworld\n' | bb patch; echo rc=$?
## patch -f -g0 accepted
printf 'a\n' > f
cat > p <<'EOF'
--- f
+++ f
@@ -1 +1 @@
-a
+A
EOF
bb patch -f < p; echo rc=$?; cat f
## patch --force accepted
printf 'a\n' > f
cat > p <<'EOF'
--- f
+++ f
@@ -1 +1 @@
-a
+A
EOF
bb patch --force < p; echo rc=$?; cat f
## patch --backup-if-mismatch
printf 'a\n' > f
cat > p <<'EOF'
--- f
+++ f
@@ -1 +1 @@
-a
+A
EOF
bb patch --backup-if-mismatch < p; echo rc=$?; cat f; ls
## patch --no-backup-if-mismatch
printf 'a\n' > f
cat > p <<'EOF'
--- f
+++ f
@@ -1 +1 @@
-a
+A
EOF
bb patch --no-backup-if-mismatch < p; echo rc=$?; cat f; ls
## patch --get
printf 'a\n' > f
cat > p <<'EOF'
--- f
+++ f
@@ -1 +1 @@
-a
+A
EOF
bb patch --get 0 < p; echo rc=$?; cat f
## patch bad option
bb patch -Z 2>&1 | head -2; echo rc=$?
## patch large file
seq 1 20000 > f
cat > p <<'EOF'
--- f
+++ f
@@ -10000,3 +10000,3 @@
 10000
-10001
+X
 10002
EOF
bb patch < p; echo rc=$?; md5sum f
## patch lines with spaces and tabs
printf 'a b\n\tc\n' > f
printf -- '--- f\n+++ f\n@@ -1,2 +1,2 @@\n a b\n-\tc\n+\td\n' > p
bb patch < p; echo rc=$?; od -c f | head -3
## patch NUL in file line
printf 'a\0b\nc\n' > f
cat > p <<'EOF'
--- f
+++ f
@@ -1,2 +1,2 @@
 a
-c
+C
EOF
bb patch < p; echo rc=$?; od -c f | head -3
## patch mixed context minus plus
printf 'a\nb\nc\nd\ne\n' > f
cat > p <<'EOF'
--- f
+++ f
@@ -1,5 +1,5 @@
 a
-b
+B
 c
-d
+D
 e
EOF
bb patch < p; echo rc=$?; cat f | tr '\n' ' '
## patch -R two hunks
seq 1 30 | sed 's/^3$/three/;s/^27$/twentyseven/' > a
cat > p <<'EOF'
--- a
+++ a
@@ -2,3 +2,3 @@
 2
-3
+three
 4
@@ -26,3 +26,3 @@
 26
-27
+twentyseven
 28
EOF
bb patch -R < p; echo rc=$?; cat a | tr '\n' ' '
## patch prefix match partial repeat
printf 'a\na\na\nb\n' > f
cat > p <<'EOF'
--- f
+++ f
@@ -1,3 +1,3 @@
 a
 a
-b
+B
EOF
bb patch < p; echo rc=$?; cat f | tr '\n' ' '
## patch buffering bug
seq 1 40 | sed 's/$/ line/' > f
cat > p <<'EOF'
--- f
+++ f
@@ -20,6 +20,6 @@
 20 line
 21 line
-22 line
+twentytwo
 23 line
 24 line
 25 line
EOF
bb patch < p; echo rc=$?; sed -n 21,24p f
## patch stdin two hunks partial match
printf '1\n2\n1\n2\n3\n' > f
cat > p <<'EOF'
--- f
+++ f
@@ -1,3 +1,3 @@
 1
 2
-3
+X
EOF
bb patch < p; echo rc=$?; cat f | tr '\n' ' '
