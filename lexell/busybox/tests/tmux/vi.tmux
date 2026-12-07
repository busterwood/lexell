## shows file
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## empty new file
run bb vi newfile
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## no file name
run bb vi
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## file without final newline
$ printf 'abc\ndef' > f
run bb vi f
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## empty file
$ : > f
run bb vi f
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## tabs and control chars
$ printf 'a\tb\tc\n\x01\x02\x7f x\n\tindent\n' > f
run bb vi f
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## high bytes
$ printf 'caf\xc3\xa9 \xff\xfe\n' > f
run bb vi f
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## long line scrolls horizontally
$ python3 -c "print('x'*50 + 'END' + 'y'*100)" > f
$ echo short >> f
run bb vi f
sleep 0.3
type $
snap
type 0
snap
keys Escape
type :q!
keys Enter
wait
## long line 200 cols moves
$ python3 -c "print(''.join(str(i%10) for i in range(300)))" > f
run bb vi f
sleep 0.3
type $
snap
type 30h
snap
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## many lines scroll
$ seq 1 100 > f
run bb vi f
sleep 0.3
snap
keys C-f
snap
keys C-f
snap
keys C-b
snap
type G
snap
type gg
snap
keys Escape
type :q!
keys Enter
wait
## ctrl-d ctrl-u
$ seq 1 100 > f
run bb vi f
sleep 0.3
keys C-d
snap
keys C-d
snap
keys C-u
snap
keys Escape
type :q!
keys Enter
wait
## ctrl-e ctrl-y
$ seq 1 100 > f
run bb vi f
sleep 0.3
keys C-e
keys C-e
keys C-e
snap
keys C-y
snap
keys Escape
type :q!
keys Enter
wait
## page keys
$ seq 1 100 > f
run bb vi f
sleep 0.3
keys NPage
snap
keys PPage
snap
keys Escape
type :q!
keys Enter
wait
## goto line with G
$ seq 1 100 > f
run bb vi f
sleep 0.3
type 50G
snap
type 1G
snap
type G
snap
keys Escape
type :q!
keys Enter
wait
## H M L
$ seq 1 100 > f
run bb vi f
sleep 0.3
type L
snap
type H
snap
type M
snap
type 3L
snap
type 3H
snap
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## z commands
$ seq 1 100 > f
run bb vi f
sleep 0.3
type 50G
type z.
snap
type 50Gz-
snap
type zz
snap
keys Escape
type :q!
keys Enter
wait
## small screen [size=30x8]
$ seq 1 40 > f
run bb vi f
sleep 0.3
snap
keys C-f
snap
type G
snap
keys Escape
type :q!
keys Enter
wait
## wide small screen long lines [size=20x6]
$ python3 -c "print('abcdefghij'*10)" > f
run bb vi f
sleep 0.3
snap
type $
snap
keys Escape
type :q!
keys Enter
wait
## file name shown in status
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 2j
snap
keys C-g
snap
keys Escape
type :q!
keys Enter
wait
## status of new file
run bb vi nofile
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## directory as file
$ mkdir d
run bb vi d
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## file not readable
$ printf 'x\n' > f; chmod 000 f
run bb vi f; chmod 644 f
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## readonly file
$ printf 'x\n' > f; chmod 444 f
run bb vi f
sleep 0.3
snap
type ia
keys Escape
type :w
keys Enter
snap
type :w!
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## -R readonly
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi -R f
sleep 0.3
snap
type ix
keys Escape
type :w
keys Enter
snap
type :wq!
keys Enter
## -c command
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi -c '3' f
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## -c two commands
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi -c '2' -c 's/four/FOUR/' f
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## -c colon with address
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi -c '$' f
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## EXINIT
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run EXINIT='set ai' bb vi f
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## EXINIT commands multiple lines
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run EXINIT=$'3\nset ts=4' bb vi f
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## exrc file
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
$ printf "set ts=4\n2\n" > .exrc
run bb vi f
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## exrc bad perms
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
$ printf "set ts=4\n2\n" > .exrc; chmod 666 .exrc
run bb vi f
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## two files
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
$ printf 'second file\n' > g
run bb vi f g
sleep 0.3
snap
type :n
keys Enter
snap
type :prev
keys Enter
snap
type :q
keys Enter
snap
type :q
keys Enter
## two files quit warns
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
$ printf 'second file\n' > g
run bb vi f g
sleep 0.3
type :q
keys Enter
snap
type :q!
keys Enter
## two files wq
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
$ printf 'second file\n' > g
run bb vi f g
sleep 0.3
type ix
keys Escape
type :wq
keys Enter
snap
type :wq
keys Enter
snap
type :q
keys Enter
## :rewind
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
$ printf 'second file\n' > g
run bb vi f g
sleep 0.3
type :n
keys Enter
type :rewind
keys Enter
snap
type :q!
keys Enter
type :q!
keys Enter
## :next on last file
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :n
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :prev on first file
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :prev
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## ZZ with more files
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
$ printf 'g\n' > g
run bb vi f g
sleep 0.3
type ZZ
snap
type ZZ
## ZQ
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type ix
keys Escape
type ZQ
## ZZ writes
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type ix
keys Escape
type ZZ
## Z bad key
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type Zx
snap
keys Escape
type :q!
keys Enter
wait
## move h l
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 3l
type 2h
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move j k
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 2j
type k
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move w
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type w
type w
type w
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move b
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type $
type b
type b
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move e
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type e
type e
type e
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move W B E
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type W
type W
type E
type B
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move 0 $ ^
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type $
type 0
type j
type ^
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move counts
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 3w
type 2j
type 2b
type 5l
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move space backspace
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 5 
keys BSpace
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move enter plus minus
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
keys Enter
type +
type -
keys Enter
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move | column
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 8|
type j
type 3|
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move arrows
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
keys Right
keys Right
keys Down
keys Left
keys Up
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move home end
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
keys End
keys Home
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move { }
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type }
type }
type {
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move % paren
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move f F t T
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type fe
type ;
type ,
type Fn
type tt
type T 
type ;
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move j keeps column
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type $
type j
type j
type k
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move j keeps column middle
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 6l
type j
type j
type j
type j
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move G and gg
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type G
type gg
type 3G
type 2gg
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move w at end of buffer
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type G
type $
type w
type w
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move b at start
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type b
type b
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move l at end of line
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type $
type l
type l
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move h at start
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type h
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move j on last line
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type G
type j
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move k on first line
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type k
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move 0 as count
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 10l
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move %
$ printf 'if (a[1] && (b)) { x; }\nfoo(bar\n' > f
run bb vi f
sleep 0.3
type %
snap
type ix
keys Escape
type $
type %
type ix
keys Escape
snap
type 2j
type %
keys Escape
type :q!
keys Enter
wait
## move % on braces multi-line
$ printf 'int f() {\n  if (x) {\n    y;\n  }\n}\n' > f
run bb vi f
sleep 0.3
type $
type %
type ix
keys Escape
snap
type %
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## move % unmatched
$ printf '(((\n' > f
run bb vi f
sleep 0.3
type %
snap
keys Escape
type :q!
keys Enter
wait
## move % no brace
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type %
snap
keys Escape
type :q!
keys Enter
wait
## marks
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 2j
type ma
type G
type 'a
type ix
keys Escape
snap
type G
type mb
type gg
type 'b
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## mark previous context
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 3G
type 5G
type ''
type ix
keys Escape
snap
type ''
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## mark not set
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 'z
snap
type 'a
snap
keys Escape
type :q!
keys Enter
wait
## mark bad key
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type m1
snap
keys Escape
type :q!
keys Enter
wait
## / search forward
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type /five
keys Enter
type ix
keys Escape
snap
type n
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## / search wraps
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type G
type /one
keys Enter
snap
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## ? search backward
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type G
type ?e
keys Enter
type ix
keys Escape
snap
type n
type ix
keys Escape
snap
type N
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## search not found
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type /zzz
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## search no previous
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type n
snap
type N
snap
keys Escape
type :q!
keys Enter
wait
## search empty pattern reuses
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type /e
keys Enter
type /
keys Enter
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## search escape cancels
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type /abc
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## search backspace
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type /abx
keys BSpace
type c
keys BSpace
keys BSpace
keys BSpace
keys BSpace
snap
keys Escape
type :q!
keys Enter
wait
## search count
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 2/e
keys Enter
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## search ignorecase
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :set ic
keys Enter
type /FIVE
keys Enter
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## search special chars literal
$ printf 'a.b\naxb\n' > f
run bb vi f
sleep 0.3
type /a.b
keys Enter
type ix
keys Escape
snap
type /.
keys Enter
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## search wraps backward
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type ?six
keys Enter
type ix
keys Escape
snap
type ?six
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## search N after ?
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type G
type ?e
keys Enter
type N
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit i
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type ihello 
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit a
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type aX
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit I
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type $
type Istart 
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit A
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type Aend
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit o
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type onew line
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit O
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type Onew line
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit o on last line
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type G
type oafter
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit O on first line
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type Obefore
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit insert enter splits line
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type wi
keys Enter
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit insert backspace
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type A123
keys BSpace
keys BSpace
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit insert backspace at line start
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type jji
keys BSpace
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit insert ctrl-h
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type A12
keys C-h
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit insert tab
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type i
keys Tab
type x
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit insert ctrl-v
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type i
keys C-v
keys Tab
keys C-v
keys Escape
type x
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit insert arrow keys
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type i
type ab
keys Left
type X
keys Right
type Y
keys Up
type Z
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit R replace
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type Rxyz
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit R at end of line
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type $
type Rabc
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit R backspace
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type Rabc
keys BSpace
keys BSpace
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit R then enter
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type Rab
keys Enter
type cd
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit r
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type rX
type l
type rY
snap
keys Escape
type :q!
keys Enter
wait
## edit 3r
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 3rX
snap
keys Escape
type :q!
keys Enter
wait
## edit r too many
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type $
type 5rX
snap
keys Escape
type :q!
keys Enter
wait
## edit r escape
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type r
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit r enter
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type r
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## edit x
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type x
type x
type 3x
snap
keys Escape
type :q!
keys Enter
wait
## edit X
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 4l
type X
type X
type 2X
snap
keys Escape
type :q!
keys Enter
wait
## edit x at line end
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type $
type x
type x
snap
keys Escape
type :q!
keys Enter
wait
## edit s
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type sXY
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit 3s
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 3sXY
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit S not implemented
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type S
snap
keys Escape
type :q!
keys Enter
wait
## edit ~
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type ~
type ~
type 5~
snap
keys Escape
type :q!
keys Enter
wait
## edit ~ non alpha
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type wwi
keys Escape
type ~
snap
keys Escape
type :q!
keys Enter
wait
## edit J
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type J
snap
keys Escape
type :q!
keys Enter
wait
## edit 3J
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 3J
snap
keys Escape
type :q!
keys Enter
wait
## edit J last line
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type G
type J
snap
keys Escape
type :q!
keys Enter
wait
## edit J strips leading blanks
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 5j
type J
snap
keys Escape
type :q!
keys Enter
wait
## edit D
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type wD
snap
keys Escape
type :q!
keys Enter
wait
## edit C
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type wCnew
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit d$
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type wd$
snap
keys Escape
type :q!
keys Enter
wait
## edit d0
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type $d0
snap
keys Escape
type :q!
keys Enter
wait
## edit dw
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type dw
type dw
snap
keys Escape
type :q!
keys Enter
wait
## edit 2dw
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 2dw
snap
keys Escape
type :q!
keys Enter
wait
## edit dd
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type dd
snap
keys Escape
type :q!
keys Enter
wait
## edit 2dd
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 2dd
snap
keys Escape
type :q!
keys Enter
wait
## edit 3dd last lines
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type G
type 2k
type 3dd
snap
keys Escape
type :q!
keys Enter
wait
## edit dG
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 2jdG
snap
keys Escape
type :q!
keys Enter
wait
## edit dgg
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 3jdgg
snap
keys Escape
type :q!
keys Enter
wait
## edit dj
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type dj
snap
keys Escape
type :q!
keys Enter
wait
## edit dk
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type jdk
snap
keys Escape
type :q!
keys Enter
wait
## edit d5l
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type d5l
snap
keys Escape
type :q!
keys Enter
wait
## edit dh
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type $dh
snap
keys Escape
type :q!
keys Enter
wait
## edit de
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type de
snap
keys Escape
type :q!
keys Enter
wait
## edit db
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type $db
snap
keys Escape
type :q!
keys Enter
wait
## edit dW
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type dW
snap
keys Escape
type :q!
keys Enter
wait
## edit cw
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type cwNEW
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit cc
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type jccreplaced
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit c$
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type wc$tail
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit cb
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type $cbX
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit c2w
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type c2wX
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit cj
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type cjX
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit cG
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 2jcGall gone
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit yw p
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type yw
type $
type p
snap
keys Escape
type :q!
keys Enter
wait
## edit yy p
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type yy
type G
type p
snap
keys Escape
type :q!
keys Enter
wait
## edit yy P
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type jyy
type P
snap
keys Escape
type :q!
keys Enter
wait
## edit Y p
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type Y
type jp
snap
keys Escape
type :q!
keys Enter
wait
## edit yw P
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type wyw
type P
snap
keys Escape
type :q!
keys Enter
wait
## edit 2yy p
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 2yy
type G
type p
snap
keys Escape
type :q!
keys Enter
wait
## edit y$ p
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type wy$
type jp
snap
keys Escape
type :q!
keys Enter
wait
## edit yy 3p
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type yy
type 3p
snap
keys Escape
type :q!
keys Enter
wait
## edit p on last line
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type G
type yy
type p
snap
keys Escape
type :q!
keys Enter
wait
## edit p empty register
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type p
snap
keys Escape
type :q!
keys Enter
wait
## edit P empty register
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type P
snap
keys Escape
type :q!
keys Enter
wait
## edit dd p
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type dd
type p
snap
keys Escape
type :q!
keys Enter
wait
## edit dw p
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type dw
type p
snap
keys Escape
type :q!
keys Enter
wait
## edit x p
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type x
type p
snap
keys Escape
type :q!
keys Enter
wait
## edit named register
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type "ayy
type j
type "byy
type G
type "ap
type "bp
snap
keys Escape
type :q!
keys Enter
wait
## edit named register delete
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type "add
type "ap
snap
keys Escape
type :q!
keys Enter
wait
## edit bad register
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type "1
snap
keys Escape
type :q!
keys Enter
wait
## edit y with marks
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type jma
type jj
type y'a
type G
type p
snap
keys Escape
type :q!
keys Enter
wait
## edit d with marks
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type jma
type jj
type d'a
snap
keys Escape
type :q!
keys Enter
wait
## edit > shift
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type >>
snap
keys Escape
type :q!
keys Enter
wait
## edit << shift
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type >>
type <<
snap
keys Escape
type :q!
keys Enter
wait
## edit >j
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type >j
snap
keys Escape
type :q!
keys Enter
wait
## edit 3>>
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 3>>
snap
keys Escape
type :q!
keys Enter
wait
## edit > then <
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type >>
type >>
type <<
snap
keys Escape
type :q!
keys Enter
wait
## edit << spaces
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type I    
keys Escape
type <<
snap
keys Escape
type :q!
keys Enter
wait
## edit > on empty line
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 3j
type >>
snap
keys Escape
type :q!
keys Enter
wait
## edit >G
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type >G
snap
keys Escape
type :q!
keys Enter
wait
## edit u undo
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type dd
type u
snap
keys Escape
type :q!
keys Enter
wait
## edit u after insert
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type ihello
keys Escape
type u
snap
keys Escape
type :q!
keys Enter
wait
## edit u twice
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type dd
type dd
type u
type u
snap
keys Escape
type :q!
keys Enter
wait
## edit u past oldest
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type u
snap
keys Escape
type :q!
keys Enter
wait
## edit u after x
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type x
type x
type x
type u
snap
keys Escape
type :q!
keys Enter
wait
## edit u after p
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type yy
type p
type u
snap
keys Escape
type :q!
keys Enter
wait
## edit u after J
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type J
type u
snap
keys Escape
type :q!
keys Enter
wait
## edit u after ~
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 5~
type u
snap
keys Escape
type :q!
keys Enter
wait
## edit u after R
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type Rabc
keys Escape
type u
snap
keys Escape
type :q!
keys Enter
wait
## edit u after o
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type ofoo
keys Escape
type u
snap
keys Escape
type :q!
keys Enter
wait
## edit u after cw
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type cwfoo
keys Escape
type u
snap
keys Escape
type :q!
keys Enter
wait
## edit u after :s
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :s/one/ONE/
keys Enter
type u
snap
keys Escape
type :q!
keys Enter
wait
## edit u after :d
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :2d
keys Enter
type u
snap
keys Escape
type :q!
keys Enter
wait
## edit U
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type xxx
type U
snap
keys Escape
type :q!
keys Enter
wait
## edit U after move
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type xx
type j
type U
type k
type U
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat x
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type x
type .
type .
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat dw
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type dw
type .
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat with count
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type dw
type 3.
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat insert
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type ihi 
keys Escape
type j
type .
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat A
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type Aend
keys Escape
type j
type .
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat o
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type onew
keys Escape
type .
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat cw
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type cwX
keys Escape
type w
type .
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat dd
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type dd
type .
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat r
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type rX
type l
type .
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat p
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type yy
type p
type .
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat J
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type J
type .
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat ~
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 3~
type .
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat >>
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type >>
type j
type .
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat s
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type sX
keys Escape
type l
type .
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat 3x
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 3x
type .
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat nothing
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type .
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat D
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type wD
type j
type .
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat C
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type wCX
keys Escape
type j
type .
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat O
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type Ox
keys Escape
type .
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat X
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type $X
type .
snap
keys Escape
type :q!
keys Enter
wait
## edit dot repeat R
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type Rab
keys Escape
type jb
type .
snap
keys Escape
type :q!
keys Enter
wait
## edit count insert
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 3ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit count o
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 3ox
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## edit and show cursor after insert
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type wiXX
keys Escape
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## autoindent
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :set ai
keys Enter
type 5j
type A
keys Enter
type x
keys Enter
keys Enter
type y
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## autoindent o
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :set ai
keys Enter
type 5j
type onew
keys Escape
type Onew2
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## autoindent cc
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :set ai
keys Enter
type 5j
type ccX
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## autoindent ctrl-d
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :set ai
keys Enter
type 5j
type A
keys Enter
keys C-d
type z
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## ctrl-d in insert
$ printf '\t\tx\n' > f
run bb vi f
sleep 0.3
type A
keys C-d
type y
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## expandtab
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :set et
keys Enter
type i
keys Tab
type x
keys Escape
snap
type :set ts=4
keys Enter
type ji
keys Tab
type x
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## showmatch
$ printf 'a(b)\n' > f
run bb vi f
sleep 0.3
type :set sm
keys Enter
type A)
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## tabstop
$ printf 'a\tb\n' > f
run bb vi f
sleep 0.3
type :set ts=4
keys Enter
snap
type :set ts=2
keys Enter
snap
type :set ts=0
keys Enter
snap
type :set ts=40
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## set options
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :set ai et ic sm
keys Enter
type :set
keys Enter
snap
type :set all
keys Enter
snap
type :set noai noet
keys Enter
type :set all
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## set bad option
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :set foo
keys Enter
snap
type :set noai=3
keys Enter
snap
type :set ai=1
keys Enter
snap
type :set ts
keys Enter
snap
type :set nots
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## set flash
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :set fl
keys Enter
snap
type xxxxx
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## set tabstop value
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :set ts=abc
keys Enter
snap
type :set ts=5x
keys Enter
snap
type :set ts=-3
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :w
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type ix
keys Escape
type :w
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :w newfile
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :w g
keys Enter
snap
type :w g
keys Enter
snap
type :w! g
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :w no name
run bb vi
sleep 0.3
type ix
keys Escape
type :w
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :wq
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type ix
keys Escape
type :wq
keys Enter
## :x
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type ix
keys Escape
type :x
keys Enter
## :x unmodified
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :x
keys Enter
## :q modified
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type ix
keys Escape
type :q
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :q! modified
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type ix
keys Escape
type :q!
keys Enter
## :w range
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :2,3w part
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :w range then q
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :2,3w part
keys Enter
type :q
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :e other
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
$ printf 'other\nfile\n' > g
run bb vi f
sleep 0.3
type :e g
keys Enter
snap
type :e
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :e modified
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
$ printf 'other\n' > g
run bb vi f
sleep 0.3
type x
type :e g
keys Enter
snap
type :e! g
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :e nonexistent
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :e nofile
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :e % and #
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
$ printf 'other\n' > g
run bb vi f
sleep 0.3
type :e g
keys Enter
type :e #
keys Enter
snap
type :e %
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :e no alternate
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :e #
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :r file
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
$ printf 'inserted1\ninserted2\n' > g
run bb vi f
sleep 0.3
type :r g
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :r file at line
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
$ printf 'inserted1\ninserted2\n' > g
run bb vi f
sleep 0.3
type :2r g
keys Enter
snap
type :0r g
keys Enter
snap
type :$r g
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :r missing
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :r nofile
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :r no arg
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi
sleep 0.3
type :r
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :r directory
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
$ mkdir d
run bb vi f
sleep 0.3
type :r d
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :r % 
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :r %
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :file
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :f
keys Enter
snap
type :f newname
keys Enter
snap
type :f
keys Enter
snap
type :1f
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :file %
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :f %.bak
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :number
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :3
keys Enter
type ix
keys Escape
snap
type :$
keys Enter
type ix
keys Escape
snap
type :1
keys Enter
type ix
keys Escape
snap
type :100
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## := 
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :=
keys Enter
snap
type :3=
keys Enter
snap
type :$=
keys Enter
snap
type :.=
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :d
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :2d
keys Enter
snap
type :d
keys Enter
snap
type :1,2d
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :d range
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :2,4d
keys Enter
snap
type u
snap
keys Escape
type :q!
keys Enter
wait
## :%d
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :%d
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :d with marks
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type jma
type jj
type mb
type :'a,'bd
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :y and p
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :2,3y
keys Enter
snap
type G
type p
snap
keys Escape
type :q!
keys Enter
wait
## :y named
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type "ayy
snap
type :y
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :list
$ printf 'a\tb\x01c\xffd\n' > f
run bb vi f
sleep 0.3
type :l
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :list range
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :2l
keys Enter
snap
type :3,4list
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :list long line
$ python3 -c "print('x'*300)" > f
run bb vi f
sleep 0.3
type :list
keys Enter
snap
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :s
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :s/one/1/
keys Enter
snap
type :s/two/2/
keys Enter
snap
type :s/zzz/3/
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :s g
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :s/e/E/g
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :s g all lines
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :%s/e/E/g
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :s range
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :2,3s/e/E/
keys Enter
snap
type :2,3s/n/N/g
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :s other delimiter
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :s#one#1#
keys Enter
snap
type :s|two|2|
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :s empty replacement
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :s/one //
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :s missing delimiters
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :s/one
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :s empty find reuses
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type /e
keys Enter
type :s//E/
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :s empty find no previous
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :s//E/
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :s spaces
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :s /one/1/
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :s no flags g only first line
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :s/e/E
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :s multiple substitutions status
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :%s/e/E/g
keys Enter
snap
type u
snap
keys Escape
type :q!
keys Enter
wait
## :s one line many
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :s/e/EE/g
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :s replace with longer shorter
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :%s/seven/7/
keys Enter
type :%s/one/ONEONE/
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :s ignorecase
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :set ic
keys Enter
type :%s/ONE/1/
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :s with marks and search addr
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :/four/,/ten/s/e/E/
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## :s with backslash
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :s/one/a\\b/
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## colon address forms
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :.,+2d
keys Enter
snap
type :$-1d
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## colon address search
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :/five/d
keys Enter
snap
type :?one?d
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## colon address pattern not found
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :/zzz/d
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## colon address semicolon
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :2;+1d
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## colon invalid range
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :5,2d
keys Enter
snap
type :100d
keys Enter
snap
type :0d
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## colon unknown command
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :foo
keys Enter
snap
type :zz
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## colon empty
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :
keys Enter
snap
type :   
keys Enter
snap
type :"comment
keys Enter
snap
type ::3
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## colon escape cancels
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :3
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## colon backspace
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :3x
keys BSpace
keys Enter
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## colon backspace out
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :
keys BSpace
snap
keys Escape
type :q!
keys Enter
wait
## colon version
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :version
keys Enter
snap
type :ve
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## colon features
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :features
keys Enter
snap
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## colon shell
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :!echo hello
keys Enter
snap
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## colon shell exit code
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :!exit 3
keys Enter
snap
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## colon shell with %
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :!echo % x
keys Enter
snap
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## colon shell with range
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :1,2!cat
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## colon shell with # none
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :!echo #
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## colon shell escape backslash
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :!echo a\\%b
keys Enter
snap
keys Enter
keys Escape
type :q!
keys Enter
wait
## colon shell quoted percent
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :!echo 100%%
keys Enter
snap
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## colon prefix quit abbreviations
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :qu
keys Enter
## colon yank register status
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type "ayy
snap
type "Ayy
snap
keys Escape
type :q!
keys Enter
wait
## quit q! twice
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type x
type :q
keys Enter
snap
type :q!
keys Enter
## yank status
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 3yy
snap
type yw
snap
type dd
snap
type 2dd
snap
keys Escape
type :q!
keys Enter
wait
## put status
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type yy
type p
snap
type 3p
snap
keys Escape
type :q!
keys Enter
wait
## verbose status of undo
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type x
type u
snap
type x
type x
type u
snap
keys Escape
type :q!
keys Enter
wait
## not implemented
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type K
snap
keys C-x
snap
type &
snap
keys Escape
type :q!
keys Enter
wait
## not implemented bell chars
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
keys C-a
snap
type =
snap
type *
snap
type (
snap
type )
snap
keys Escape
type :q!
keys Enter
wait
## g bad
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type gx
snap
type g
keys Up
snap
keys Escape
type :q!
keys Enter
wait
## status modified
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type x
snap
keys Escape
type :q!
keys Enter
wait
## status percent
$ seq 1 100 > f
run bb vi f
sleep 0.3
type 50G
snap
type G
snap
keys Escape
type :q!
keys Enter
wait
## status long file name
$ printf 'x\n' > aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
run bb vi aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## status long message hit return
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :s/xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx/y/
keys Enter
snap
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## hit return redraw
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :!echo hi
keys Enter
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## ctrl-l redraw
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
keys C-l
snap
keys C-r
snap
keys Escape
type :q!
keys Enter
wait
## ctrl-c restart
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 3j
type ihello
keys C-c
snap
keys Escape
type :q!
keys Enter
wait
## ctrl-c in command mode
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 3j
keys C-c
snap
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## esc in command mode bell
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## insert key
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
keys IC
type ab
keys IC
type cd
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## delete key
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
keys DC
keys DC
snap
keys Escape
type :q!
keys Enter
wait
## delete key at end
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type $
keys DC
keys DC
snap
keys Escape
type :q!
keys Enter
wait
## replace mode enter and eol
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type $
type Rab
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## b e w over punctuation
$ printf 'a.b,c  (d)  e_f-g\n' > f
run bb vi f
sleep 0.3
type w
type ix
keys Escape
type w
type ix
keys Escape
type e
type ix
keys Escape
type b
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## w over lines
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type w
type w
type w
type w
type w
type w
type w
type w
type w
type w
type w
type w
type w
type w
type w
type w
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## b over lines
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type G
type $
type b
type b
type b
type b
type b
type b
type b
type b
type b
type b
type b
type b
type b
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## e over lines
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type e
type e
type e
type e
type e
type e
type e
type e
type e
type e
type e
type e
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## dw at end of line
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type $
type dw
snap
type j
type $
type dw
keys Escape
type :q!
keys Enter
wait
## dw on last word of file
$ printf 'a b\n' > f
run bb vi f
sleep 0.3
type w
type dw
snap
keys Escape
type :q!
keys Enter
wait
## cw on blanks
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type wl
type cw
type X
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## de db dB dE
$ printf 'ab.cd ef.gh ij\n' > f
run bb vi f
sleep 0.3
type de
type w
type dE
snap
type u
type u
type $
type dB
snap
keys Escape
type :q!
keys Enter
wait
## dt df dT dF
$ printf 'abcdefghij\n' > f
run bb vi f
sleep 0.3
type dtd
snap
type u
type $
type dFc
snap
type u
type dfd
snap
type u
type $dTc
snap
keys Escape
type :q!
keys Enter
wait
## ct and cf
$ printf 'abcdefghij\n' > f
run bb vi f
sleep 0.3
type ctdX
keys Escape
snap
type u
type cfdY
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## d/ pattern
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type d/five
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## d? pattern
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type G
type d?seven
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## dn
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type /e
keys Enter
type dn
snap
keys Escape
type :q!
keys Enter
wait
## d%
$ printf 'f(a, (b))\n' > f
run bb vi f
sleep 0.3
type f(
type d%
snap
keys Escape
type :q!
keys Enter
wait
## d}
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type d}
snap
type u
type 3j
type d{
snap
keys Escape
type :q!
keys Enter
wait
## y}
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type y}
type G
type p
snap
keys Escape
type :q!
keys Enter
wait
## d with ctrl-c
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type d
keys C-c
snap
keys Escape
type :q!
keys Enter
wait
## d escape
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type d
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## d bad motion
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type dz
snap
keys Escape
type :q!
keys Enter
wait
## yy count from number
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 2
type 3
type yy
snap
keys Escape
type :q!
keys Enter
wait
## d count motion count
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 2d2w
snap
keys Escape
type :q!
keys Enter
wait
## p P with count and lines
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type yy
type 2P
snap
keys Escape
type :q!
keys Enter
wait
## named register upper
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type "ayy
type j
type "Ayy
type G
type "ap
snap
keys Escape
type :q!
keys Enter
wait
## "A append not supported
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type "Ayy
snap
type "ap
snap
keys Escape
type :q!
keys Enter
wait
## quote then escape
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type "
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## J with count and trailing spaces
$ printf 'a  \n   b\n  c\n' > f
run bb vi f
sleep 0.3
type 3J
snap
keys Escape
type :q!
keys Enter
wait
## ~ at end
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type $
type ~
type ~
snap
keys Escape
type :q!
keys Enter
wait
## empty line operations
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 3j
type x
type dw
type D
type yy
type p
snap
keys Escape
type :q!
keys Enter
wait
## o on empty file
$ : > f
run bb vi f
sleep 0.3
type ohello
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## i on empty file
$ : > f
run bb vi f
sleep 0.3
type ihello
keys Escape
type dd
type dd
snap
keys Escape
type :q!
keys Enter
wait
## dd on only line
$ printf 'only\n' > f
run bb vi f
sleep 0.3
type dd
snap
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## dd all lines
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type 7dd
snap
type u
snap
keys Escape
type :q!
keys Enter
wait
## dG all
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type dG
snap
type u
snap
keys Escape
type :q!
keys Enter
wait
## x on empty file
$ : > f
run bb vi f
sleep 0.3
type x
snap
keys Escape
type :q!
keys Enter
wait
## new file write
run bb vi newfile
sleep 0.3
type ihello
keys Escape
type :w
keys Enter
snap
type :q
keys Enter
## new file wq
run bb vi newfile
sleep 0.3
type ihello
keys Escape
type :wq
keys Enter
## write to unwritable
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
$ mkdir d
run bb vi f
sleep 0.3
type :w d
keys Enter
snap
type :w! d
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## write to missing dir
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :w nodir/x
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## write full file prompts exists
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
$ printf "x\n" > g
run bb vi f
sleep 0.3
type :w g
keys Enter
snap
type :w! g
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## line numbers through undo
$ seq 1 30 > f
run bb vi f
sleep 0.3
type 3dd
snap
type u
snap
type u
snap
keys Escape
type :q!
keys Enter
wait
## replace mode undo chain
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type Rabc
keys Escape
type u
snap
type u
snap
keys Escape
type :q!
keys Enter
wait
## typed text with backspace and undo
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type ihello
keys BSpace
keys BSpace
type p
keys Escape
type u
snap
keys Escape
type :q!
keys Enter
wait
## long insert undo queue
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type iaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
keys Escape
type u
snap
keys Escape
type :q!
keys Enter
wait
## insert and delete undo queue mix
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type iabc
keys BSpace
type de
keys BSpace
keys BSpace
keys BSpace
keys BSpace
type f
keys Escape
type u
snap
type u
snap
keys Escape
type :q!
keys Enter
wait
## multi line text sizes
$ seq 1 3000 > f
run bb vi f
sleep 0.3
type G
snap
type ggdG
snap
type u
snap
keys Escape
type :q!
keys Enter
wait
## vi big file
$ seq 1 20000 > f
run bb vi f
sleep 0.3
type G
snap
type 10000G
snap
type :$
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## search over long file
$ seq 1 5000 > f
run bb vi f
sleep 0.3
type /4999
keys Enter
snap
type ?1234
keys Enter
snap
keys Escape
type :q!
keys Enter
wait
## window scroll jump
$ seq 1 500 > f
run bb vi f
sleep 0.3
type 250G
snap
type 10G
snap
type 490G
snap
type kkkkkkkkkkkkkkkkkkkkkkkkkkkkkk
snap
keys Escape
type :q!
keys Enter
wait
## cursor in tab
$ printf '\tabc\n\t\tx\n' > f
run bb vi f
sleep 0.3
type 0
type ix
keys Escape
snap
type j
type $
type ix
keys Escape
snap
type k
type l
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## cursor on control chars
$ printf 'a\x01b\x02c\n' > f
run bb vi f
sleep 0.3
type l
type ix
keys Escape
snap
type l
type l
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## j with tabs keeps column
$ printf 'abcdefgh\n\tx\nabc\n' > f
run bb vi f
sleep 0.3
type 5l
type j
type ix
keys Escape
snap
type j
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## $ then j then k
$ printf 'abc\nde\nfghijk\n' > f
run bb vi f
sleep 0.3
type $
type j
type ix
keys Escape
snap
type j
type ix
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## append at end then arrows
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type A
keys Left
keys Left
type X
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## typing at last line end
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type G
type $
type a
type x
keys Enter
type y
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## insert line wrap beyond screen width
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type Azzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## insert at column beyond screen
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type Azzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
keys Escape
type 0
snap
type $
snap
keys Escape
type :q!
keys Enter
wait
## autoindent esc removes indent
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :set ai
keys Enter
type 5j
type A
keys Enter
keys Escape
snap
keys Escape
type :q!
keys Enter
wait
## flash on error
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f
sleep 0.3
type :set fl
keys Enter
type k
snap
keys Escape
type :q!
keys Enter
wait
## vi -H
run bb vi -H 2>&1 | head -20; true
sleep 0.3
## vi -h
run bb vi -h 2>&1 | head -5; true
sleep 0.3
## vi bad option
run bb vi -z 2>&1 | head -5; true
sleep 0.3
## vi view readonly warning
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi -R f
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## vi -c with search
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi -c '/five' f
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## vi -c quits
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi -c 'x' -c 'q' f
sleep 0.3
snap
## vi -c bad
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi -c 'bogus' f
sleep 0.3
snap
keys Escape
type :q!
keys Enter
wait
## vi stdin not tty
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
# Silence PTY echo so tmux's async DSR reply (^[[24;80R) to vi's ESC[6n does not race with clear-to-EOL / rc=1
run stty -echo; printf ':q\n' | bb vi f; echo rc=$?
sleep 0.3
## vi stdout not tty
$ printf 'one two three\nfour five six\nseven eight nine\n\nten eleven twelve\n  indented line\nlast one\n' > f
run bb vi f | cat | head -c 300 | od -c | head -3; true
sleep 0.3
## vi redraws when the window is resized
$ seq 1 60 | sed 's/$/ some text to wrap around when the window gets narrow enough here/' > f
run bb vi f
sleep 0.4
snap
resize 40x12
sleep 0.4
snap
resize 80x24
sleep 0.4
snap
type :q
keys Enter
wait
## vi resized in insert mode
$ seq 1 30 > f
run bb vi f
sleep 0.4
type 5Gihello 
resize 50x10
sleep 0.4
snap
keys Escape
type :wq
keys Enter
wait
## vi SIGINT restarts the command loop
$ seq 1 100 > f
run bb vi f
sleep 0.4
type 50G
snap
signal INT vi
sleep 0.3
snap
type x
snap
type :q!
keys Enter
wait
## vi dies of TERM and leaves the terminal raw, as in C
$ seq 1 10 > f
run { bb vi f; } 2>/dev/null; r=$?; stty -a | grep -ow -e icanon -e -icanon -e echo -e -echo -e isig -e -isig | tr '\n' ' '; echo "rc=$r"; stty sane
sleep 0.4
signal TERM vi
wait
snap
## vi HUP kills it
$ seq 1 10 > f
run { bb vi f; } 2>/dev/null; r=$?; stty sane; echo "rc=$r"
sleep 0.4
signal HUP vi
wait
snap
## vi ctrl-z stops it and fg brings it back
$ seq 1 10 > f
run set -m; bb vi f; echo "rc=$?"; stty -a | grep -ow -e icanon -e -icanon -e echo -e -echo | tr '\n' ' '; echo; fg; echo "rc=$?"
sleep 0.4
type 3G
keys C-z
sleep 0.4
snap
type dd
snap
type :wq
keys Enter
wait
snap
$ :
## vi SIGTSTP from outside stops it
$ seq 1 10 > f
run set -m; bb vi f; echo "rc=$?"; fg; echo "rc=$?"
sleep 0.4
signal TSTP vi
sleep 0.4
snap
type :q
keys Enter
wait
snap
## vi colon shell: ctrl-c ends the command, not vi
$ seq 1 10 > f
run bb vi f; echo "rc=$?"
sleep 0.4
type :!sleep 10; echo after
keys Enter
sleep 0.5
keys C-c
sleep 0.3
snap
keys Enter
sleep 0.2
snap
type :q
keys Enter
wait
snap
## vi colon shell: ctrl-backslash ends the command, not vi
$ seq 1 10 > f
run bb vi f; echo "rc=$?"
sleep 0.4
type :!sleep 10
keys Enter
sleep 0.5
keys 'C-\'
sleep 0.3
snap
keys Enter
sleep 0.2
type :q
keys Enter
wait
snap
## vi colon shell: the command gets default signals
$ seq 1 10 > f
run bb vi f; echo "rc=$?"
sleep 0.4
type :!grep -E 'SigBlk|SigIgn' /proc/self/status
keys Enter
sleep 0.4
snap
keys Enter
type :q
keys Enter
wait
