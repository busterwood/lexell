## ls default (not a tty: one per line)
touch b a c; bb ls
## ls skips dotfiles
touch a .h; bb ls
## ls -a
touch a .h; bb ls -a
## ls -A
touch a .h; bb ls -A
## ls -1
touch a b; bb ls -1
## ls -C columns
touch a b c d e f g h; COLUMNS=20 bb ls -C
## ls -x across
touch a b c d e f g h; COLUMNS=20 bb ls -x
## ls -C with long names
touch aaaaaaaaaaaaaaa bbbbbbbbbbbbbbb ccccccccccccccc d; COLUMNS=40 bb ls -C
## ls -w
touch a b c d e f g h; bb ls -C -w 12
## ls -w 0
touch a b c d e f g h; bb ls -C -w 0
## ls -w bad
bb ls -w x; echo "rc=$?"
## ls COLUMNS tiny
touch a b c; COLUMNS=1 bb ls -C
## ls missing file
bb ls nofile; echo "rc=$?"
## ls missing and present
touch a; bb ls nofile a; echo "rc=$?"
## ls -d dir
mkdir d; touch d/a; bb ls -d d
## ls -d dot
bb ls -d .
## ls dir shows contents
mkdir d; touch d/a d/b; bb ls d
## ls two dirs shows headers
mkdir d e; touch d/a e/b; bb ls d e
## ls file and dir
mkdir d; touch d/a f; bb ls f d
## ls dir and file
mkdir d; touch d/a f; bb ls d f
## ls -l
echo hello > f; mkdir d; touch -d '2001-02-03 04:05:06' f d; bb ls -l
## ls -l total
echo hello > f; echo hi > g; bb ls -l | sed 1q
## ls -l symlink
touch -d '2001-02-03 04:05:06' f; ln -s f l; ln -s nonexistent dang; bb ls -l | sed 's/^\(.\{10\}\) *[0-9]* [a-z0-9_-]* *[a-z0-9_-]* *\([0-9]* \)[A-Z][a-z][a-z] .. [ 0-9:]* /\1 \2 /'
## ls -l symlink name only
ln -s f l; ln -s nonexistent dang; bb ls -l | awk '{print $NF, $(NF-1), $(NF-2)}'
## ls -F
mkdir d; touch f x; chmod +x x; ln -s f l; mkfifo p; bb ls -F
## ls -p
mkdir d; touch f x; chmod +x x; ln -s f l; mkfifo p; bb ls -p
## ls -F symlink to dir -l
mkdir d; ln -s d l; bb ls -lF | awk '{print $(NF-2), $(NF-1), $NF}'
## ls -F follows link target type
mkdir d; ln -s d l; ln -s f m; touch f; bb ls -F l m
## ls link to dir on command line shows contents
mkdir d; touch d/a; ln -s d l; bb ls l
## ls -l link to dir on command line shows the link
mkdir d; touch d/a; ln -s d l; bb ls -l l | awk '{print $(NF-2), $(NF-1), $NF}'
## ls -H link to dir
mkdir d; touch d/a; ln -s d l; bb ls -lH l | sed 1q | cut -c1-1
## ls -L
mkdir d; touch d/a; ln -s d l; ln -s a dd; bb ls -L
## ls -L broken link
ln -s nonexistent dang; bb ls -L; echo "rc=$?"
## ls -lL
touch f; ln -s f l; bb ls -lL | awk '{print $1, $NF}'
## ls -i
touch a; bb ls -i | awk '{print ($1 > 0), $2}'
## ls -s
head -c 5000 /dev/zero > big; touch small; bb ls -s
## ls -sh
head -c 5000 /dev/zero > big; touch small; bb ls -sh
## ls -lh
head -c 5000 /dev/zero > big; head -c 3000000 /dev/zero > bigger; : > z; touch -d '2001-02-03 04:05:06' big bigger z; bb ls -lh
## ls -lh total
head -c 5000 /dev/zero > big; bb ls -lh | sed 1q
## ls -ls
head -c 5000 /dev/zero > big; touch -d '2001-02-03 04:05:06' big; bb ls -ls
## ls -n
touch -d '2001-02-03 04:05:06' f; bb ls -n | sed 's/^\([^ ]* *[0-9]*\) *[0-9]* *[0-9]*/\1 U G/'
## ls -n numeric ids
touch f; bb ls -ln | awk '{print ($3 == '"$(id -u)"'), ($4 == '"$(id -g)"')}'
## ls -g
touch f; bb ls -g | awk '{print NF}'
## ls -ng
touch f; bb ls -ng | awk '{print NF, ($3 == '"$(id -g)"')}'
## ls -l user names
touch f; bb ls -l | awk '{print ($3 == "'"$(id -un)"'"), ($4 == "'"$(id -gn)"'")}'
## ls --full-time
touch -d '2001-02-03 04:05:06' f; TZ=UTC bb ls --full-time
## ls --full-time other zone
touch -d '2001-02-03 04:05:06' f; TZ=EST5 bb ls -l --full-time
## ls -l old date
touch -d '2001-02-03 04:05:06' f; TZ=UTC bb ls -l | cut -c15-
## ls -l recent date
touch -d "$(date -d '1 hour ago' +%Y-%m-%dT%H:00:00)" f; bb ls -l | awk '{print $6, $7, ($8 ~ /^[0-9][0-9]:00$/)}' | sed 's/^[A-Z][a-z][a-z] [ 0-9][0-9]/D/'
## ls -l future date
touch -d '2099-02-03 04:05:06' f; TZ=UTC bb ls -l | cut -c15-
## ls -l slightly future date
touch -d "$(date -d '5 minutes' +%Y-%m-%dT%H:%M:00)" f; bb ls -l | awk '{print NF, ($8 ~ /:/)}'
## ls -l 5 months old
touch -d "$(date -d '5 months ago' +%Y-%m-%dT%H:00:00)" f; bb ls -l | awk '{print ($8 ~ /:/)}'
## ls -l 7 months old
touch -d "$(date -d '7 months ago' +%Y-%m-%dT%H:00:00)" f; bb ls -l | awk '{print ($8 ~ /:/)}'
## ls -t
touch -d '2001-01-01' a; touch -d '2003-01-01' b; touch -d '2002-01-01' c; bb ls -t
## ls -tr
touch -d '2001-01-01' a; touch -d '2003-01-01' b; touch -d '2002-01-01' c; bb ls -tr
## ls -r
touch a b c; bb ls -r
## ls -S
echo aaa > a; echo a > b; echo aaaaaa > c; bb ls -S
## ls -Sr
echo aaa > a; echo a > b; echo aaaaaa > c; bb ls -Sr
## ls -S ties by name
echo a > c; echo a > a; echo a > b; bb ls -S
## ls -t ties by name
touch -d '2001-01-01' c a b; bb ls -t
## ls -X
touch a.z b.a c d.b e.a; bb ls -X
## ls -X hidden dot
touch -- .a x.y; bb ls -aX
## ls -v
touch f1 f10 f2 f100 f20; bb ls -v
## ls -vr
touch f1 f10 f2 f100 f20; bb ls -vr
## ls default sort is strcmp
touch B a C b A c _x 1; bb ls
## ls --group-directories-first
mkdir d1 d2; touch a z; bb ls --group-directories-first
## ls --group-directories-first reversed
mkdir d1 d2; touch a z; bb ls -r --group-directories-first
## ls -u
touch -a -d '2001-01-01' a; touch -a -d '2003-01-01' b; touch -a -d '2002-01-01' c; bb ls -u
## ls -lu time shown
touch -a -d '2001-02-03 04:05:06' a; TZ=UTC bb ls -lu | cut -c15-
## ls -c
touch a b; bb ls -c
## ls -lc
touch a; bb ls -lc | awk '{print NF}'
## ls -R
mkdir -p d/e d/f; touch d/a d/e/b d/f/c top; bb ls -R
## ls -R sorted
mkdir -p z y x; touch z/1 y/2 x/3; bb ls -R
## ls -R on dir arg
mkdir -p d/e; touch d/a d/e/b; bb ls -R d
## ls -R skips dotdirs
mkdir -p d/.hid; touch d/.hid/x d/a; bb ls -R d
## ls -aR
mkdir -p d/e; touch d/a d/e/b; bb ls -aR d
## ls -AR
mkdir -p d/e; touch d/a d/e/b; bb ls -AR d
## ls -R -d
mkdir -p d/e; touch d/a; bb ls -Rd d
## ls -lR
mkdir -p d/e; touch -d '2001-02-03 04:05:06' d/a d/e/b; bb ls -lR d | sed 's/^\(.\{10\}\) *[0-9]* [a-z0-9_-]* *[a-z0-9_-]* */\1 /'
## ls -R symlink to dir not followed
mkdir -p d; touch d/a; ln -s d l; bb ls -R
## ls -R unreadable directory [root]
mkdir -p d/e d/f; touch d/f/x; chmod 000 d/e; bb ls -R d; echo "rc=$?"
## ls unreadable directory
mkdir d; touch d/a; chmod 000 d; bb ls d; echo "rc=$?"; chmod 755 d
## ls two args one unreadable
mkdir d e; touch e/a; chmod 000 d; bb ls d e; echo "rc=$?"; chmod 755 d
## ls -q
printf 'a\tb\n' > "$(printf 'x\ty')"; bb ls -q
## ls no -q prints raw
touch "$(printf 'x\ty')"; bb ls | od -c | sed 1q
## ls -Q
touch "a b" 'q"uote' 'back\slash'; bb ls -Q
## ls -Q control chars
touch "$(printf 'a\tb')" "$(printf 'n\nl')" "$(printf 'x\001y')" "$(printf 'h\377i')"; bb ls -Q
## ls -Q all escapes
touch "$(printf 'a\ab')" "$(printf 'a\bb')" "$(printf 'a\vb')" "$(printf 'a\fb')" "$(printf 'a\rb')"; bb ls -Q
## ls -qQ
touch "$(printf 'a\tb')"; bb ls -qQ
## ls -Q columns width
touch "$(printf 'a\tb')" c d e f g h i j; COLUMNS=30 bb ls -CQ
## ls -q unicode
touch "é" "日本" "$(printf 'bad\377')" "$(printf 'x\xcc\x81')"; bb ls -q
## ls -Q unicode
touch "é" "日本"; bb ls -Q
## ls -C unicode width
touch "é" "日本" "abc" "d"; COLUMNS=10 bb ls -Cq
## ls --color=always
mkdir d; touch f x; chmod +x x; ln -s f l; ln -s nope bad; mkfifo p; bb ls --color=always | od -c
## ls --color=always -l
mkdir d; touch -d '2001-02-03 04:05:06' f x; chmod +x x; ln -s f l; ln -s nope bad; TZ=UTC bb ls --color=always -l | cut -c15-
## ls --color=always -lF
mkdir d; touch f x; chmod +x x; ln -s f l; ln -s d ld; bb ls --color=always -lF | awk '{print $(NF-2), $(NF-1), $NF}' | od -c
## ls --color=never
mkdir d; touch f; bb ls --color=never
## ls --color auto not a tty
mkdir d; touch f; bb ls --color=auto
## ls --color=tty
mkdir d; touch f; bb ls --color=tty
## ls --color no argument means always
mkdir d; touch f; bb ls --color | od -c
## ls --color= empty
mkdir d; touch f; bb ls --color= | od -c
## ls --color=bogus
mkdir d; touch f; bb ls --color=bogus | od -c
## ls --color=al abbreviation
mkdir d; touch f; bb ls --color=al | od -c
## ls --color=y
mkdir d; touch f; bb ls --color=y | od -c
## ls --color=n
mkdir d; touch f; bb ls --color=n | od -c
## ls --color with TERM dumb
touch f; TERM=dumb bb ls --color=always | od -c
## ls --color with LS_COLORS none
touch f; LS_COLORS=none bb ls --color=always | od -c
## ls --col color abbreviation
touch f; bb ls --col=always | od -c
## ls --full-time -1
touch -d '2001-02-03 04:05:06' f; TZ=UTC bb ls --full-time -1
## ls -l -1 (last wins)
touch f; bb ls -l -1
## ls -1 -l (last wins)
touch f; bb ls -1 -l | awk '{print NF}'
## ls -C -l
touch f; bb ls -C -l | awk '{print NF}'
## ls -l -C
touch f g; bb ls -l -C
## ls -x -C
touch a b c; bb ls -x -C
## ls -C -1
touch a b c; bb ls -C -1
## ls -1 -C
touch a b c; COLUMNS=20 bb ls -1 -C
## ls -x -1
touch a b c; bb ls -x -1
## ls -t -S last wins
echo aaaa > a; echo a > b; touch -d 2001-01-01 b; bb ls -t -S
## ls -S -t last wins
echo aaaa > a; echo a > b; touch -d 2001-01-01 b; bb ls -S -t
## ls -L -H last wins
mkdir d; ln -s d l; bb ls -L -H -l l | cut -c1
## ls -lc -u
touch a; bb ls -lc -u | awk '{print NF}'
## ls -s -i
touch a; bb ls -si | awk '{print NF}'
## ls -i columns
touch a b c d e f g h; COLUMNS=40 bb ls -iC | awk '{print NF}'
## ls -s columns
touch a b c d e f g h; COLUMNS=40 bb ls -sC
## ls -is columns
touch a b c d e f g h; COLUMNS=40 bb ls -isC | awk '{print NF}'
## ls -k accepted
touch a; bb ls -k
## ls -T accepted
touch a; bb ls -T 4
## ls -T missing arg
touch a; bb ls -T; echo "rc=$?"
## ls bad option
bb ls -Z; echo "rc=$?"
## ls bad long option
bb ls --bogus; echo "rc=$?"
## ls -w missing arg
bb ls -w; echo "rc=$?"
## ls -- dir
mkdir d; touch d/a; bb ls -- d
## ls dash-named file
touch ./-x; bb ls -- -x
## ls -l char device [root]
bb ls -l /dev/null /dev/zero | awk '{print $1, $5, $6}'
## ls -l device columns
bb ls -l /dev/null | awk '{print $5, $6}'
## ls -l fifo
mkfifo p; bb ls -l | cut -c1
## ls -l socket
python3 -c 'import socket; s=socket.socket(socket.AF_UNIX); s.bind("sock")'; bb ls -lF | awk '{print substr($1,1,1), $NF}'
## ls -F socket
python3 -c 'import socket; s=socket.socket(socket.AF_UNIX); s.bind("sock")'; bb ls -F
## ls -l setuid sticky modes
touch a b c; chmod 4755 a; chmod 2755 b; chmod 1777 c; bb ls -l | cut -c1-10
## ls -l no permissions
touch a; chmod 000 a; bb ls -l | cut -c1-10; chmod 600 a
## ls empty directory
mkdir d; bb ls d; echo "rc=$?"
## ls -l empty directory total
mkdir d; bb ls -l d
## ls -lh empty directory total
mkdir d; bb ls -lh d
## ls -ls empty directory
mkdir d; bb ls -ls d
## ls -R empty directory
mkdir d; bb ls -R d
## ls total counts blocks
head -c 100000 /dev/zero > big; mkdir d; bb ls -l . | sed 1q | awk '{print ($2 >= 98)}'
## ls -lh total of big files
head -c 3000000 /dev/zero > big; bb ls -lh | sed 1q | awk '{print $1, ($2 ~ /^[0-9.]+M$/)}'
## ls -d with several
mkdir d e; touch f; bb ls -d d e f
## ls -ld
mkdir d; touch -d '2001-02-03 04:05:06' d; bb ls -ld d | cut -c1-10
## ls -ld link
ln -s f l; bb ls -ld l | awk '{print $1, $(NF-2), $(NF-1), $NF}'
## ls -d link follows without -l
mkdir d; ln -s d l; bb ls -d l; bb ls -dF l
## ls long filename
touch aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa; bb ls -C
## ls many files in columns
for i in $(seq 1 30); do touch f$i; done; COLUMNS=50 bb ls -C
## ls many files across
for i in $(seq 1 30); do touch f$i; done; COLUMNS=50 bb ls -x
## ls many files -F columns
mkdir d1 d2; for i in $(seq 1 10); do touch f$i; done; COLUMNS=40 bb ls -CF
## ls COLUMNS 30000
touch a b c d; COLUMNS=30000 bb ls -C
## ls COLUMNS junk
touch a b c d; COLUMNS=abc bb ls -C
## ls -w beats COLUMNS
touch a b c d; COLUMNS=100 bb ls -C -w 6
## ls -w 1
touch a b c d; bb ls -C -w 1
## ls -w negative
touch a b c d; bb ls -C -w -5; echo "rc=$?"
## ls -w huge
touch a b c d; bb ls -C -w 99999999999; echo "rc=$?"
## ls dot and dotdot with -a
mkdir d; touch d/a; bb ls -a d
## ls -la dot entries
mkdir d; bb ls -la d | awk '{print $NF}'
## ls -A -a
mkdir d; touch d/.h; bb ls -A -a d
## ls -p on dirs only
mkdir d; touch f x; chmod +x x; bb ls -p
## ls -F executable file argument
touch x; chmod +x x; bb ls -F x
## ls -F executable dir
mkdir d; bb ls -F d d
## ls same dir twice
mkdir d; touch d/a; bb ls d d
## ls same file twice
touch a; bb ls a a
## ls absolute path
mkdir d; touch d/a; bb ls "$PWD/d" | head -3
## ls trailing slash
mkdir d; touch d/a; bb ls d/
## ls double slash
mkdir d; touch d/a; bb ls -R d//
## ls -d trailing slash name
mkdir d; bb ls -d d/ ./d/
## ls dot
touch a; bb ls .
## ls dotdot
mkdir d; touch d/a; cd d; bb ls ..
## ls file with newline
touch "$(printf 'a\nb')"; bb ls
## ls -l file with newline
touch -d '2001-02-03 04:05:06' "$(printf 'a\nb')"; TZ=UTC bb ls -l | cut -c15-
## ls -lQ link target quoted
touch -d '2001-02-03 04:05:06' f; ln -s f 'l"x'; TZ=UTC bb ls -lQ | cut -c15-
## ls readlink fails
ln -s f l; bb ls -l l | awk '{print $NF}'
## ls -l stdout closed
touch a; bb ls >&-; echo "rc=$?"
## ls to full device
touch a; bb ls > /dev/full; echo "rc=$?"
## ls -l broken link target
ln -s nonexistent dang; bb ls -lF | awk '{print $(NF-2), $(NF-1), $NF}'
## ls -F broken link
ln -s nonexistent dang; bb ls -F
## ls -iR
mkdir -p d/e; touch d/a d/e/b; bb ls -iR d | awk '{print NF}'
## ls LS_COLORS set but not none
touch f; LS_COLORS='di=01;34' bb ls | od -c
## ls -l huge size
truncate -s 5000000000000 sparse; touch -d '2001-02-03 04:05:06' sparse; TZ=UTC bb ls -l | cut -c1-12,15-; bb ls -lh | awk '{print $5}'; rm sparse
## ls -s huge sparse
truncate -s 5000000000000 sparse; bb ls -sh; rm sparse
## ls -h without -l or -s
head -c 5000 /dev/zero > f; bb ls -h
## ls -lh exact values
head -c 1023 /dev/zero > a; head -c 1024 /dev/zero > b; head -c 1536 /dev/zero > c; head -c 1075 /dev/zero > d; head -c 1048575 /dev/zero > e; head -c 10240 /dev/zero > f; touch -d '2001-02-03 04:05:06' a b c d e f; TZ=UTC bb ls -lh | cut -c20-
## ls -hs values
head -c 1023 /dev/zero > a; head -c 10240 /dev/zero > f; head -c 1048575 /dev/zero > e; bb ls -hs
## ls 2 files -C with directory
mkdir d; touch d/x f; bb ls -C f d
## ls -t with ties and -r
touch -d 2001-01-01 a b c; bb ls -tr
## ls -t mix of dirs and files
mkdir d; touch -d 2001-01-01 d; touch -d 2002-01-01 f; bb ls -t
## ls -S mix of dirs and files
mkdir d; echo hello > f; bb ls -S -a
## ls -v with leading zeros
touch a01 a1 a001 a10 a2; bb ls -v
## ls -v with dots
touch 1.2 1.10 1.9 a.1; bb ls -v
## ls -X with no ext and several dots
touch a.tar.gz b.gz c.tar x; bb ls -X
## ls -X reversed
touch a.c b.a c.b; bb ls -rX
## ls -l group-directories-first
mkdir d; touch f; bb ls -l --group-directories-first | awk '{print substr($1,1,1), $NF}'
## ls -l -n -g
touch f; bb ls -lng | awk '{print NF}'
## ls -g alone is -l
touch f; bb ls -g | awk '{print NF}'
## ls -n alone is -l
touch f; bb ls -n | awk '{print NF}'
## ls --full-time alone is -l
touch f; bb ls --full-time | awk '{print NF}'
## ls -Cl last wins long
touch f; bb ls -Cl | awk '{print NF}'
## ls -lx
touch f; bb ls -lx | awk '{print NF}'
## ls dirs only with -d and -R
mkdir -p d/e; bb ls -dR d
## ls on file in a dir with spaces
mkdir "a b"; touch "a b/c d"; bb ls "a b"; bb ls -l "a b/c d" | awk '{print $NF}'
## ls no read permission on file
touch a; chmod 000 a; bb ls -l a | cut -c1-10; chmod 600 a
## ls -R with file args
mkdir d; touch d/a f; bb ls -R f d
## ls -R headers use given path
mkdir -p d/e; touch d/e/a; bb ls -R ./d
## ls -R multiple dirs
mkdir -p d/x e/y; touch d/x/1 e/y/2; bb ls -R d e
## ls -R with -d and -l
mkdir d; bb ls -Rdl d | cut -c1
## ls in a deleted directory
mkdir d; cd d; rmdir ../d; bb ls; echo "rc=$?"
## ls -l /proc entry readlink
bb ls -l /proc/self | awk '{print $1}'
## ls -l user without passwd entry [root]
touch f; chown 54321:54321 f; bb ls -l | awk '{print $3, $4}'
## ls -l numeric when uid unknown [root]
touch f; chown 54321:54321 f; bb ls -ln | awk '{print $3, $4}'
## ls -R very long names
mkdir -p aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb; touch aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/x; bb ls -R | wc -l
## ls -lt sorts by mtime and shows it
touch -d '2001-01-01 01:01:01' a; touch -d '2002-01-01 01:01:01' b; TZ=UTC bb ls -lt | cut -c15-
## ls -ltu
touch -a -d '2001-01-01 01:01:01' a; touch -a -d '2002-01-01 01:01:01' b; TZ=UTC bb ls -ltu | cut -c15-
## ls -ltc
touch a; bb ls -ltc | awk '{print NF}'
## ls TZ affects dates
touch -d '2001-02-03 04:05:06 UTC' f; TZ=Asia/Tokyo bb ls -l | cut -c15-; TZ=America/New_York bb ls -l --full-time
## ls -u -l -c (c then u)
touch a; bb ls -lcu | awk '{print NF}'
## ls -o accepted
touch a; bb ls -o; echo "rc=$?"
## ls -b rejected
touch a; bb ls -b; echo "rc=$?"
## ls -f rejected
touch a; bb ls -f; echo "rc=$?"
## ls -m rejected
touch a; bb ls -m; echo "rc=$?"
## ls -D rejected
touch a; bb ls -D; echo "rc=$?"
## ls -N rejected
touch a; bb ls -N; echo "rc=$?"
## ls --help
bb ls --help; echo "rc=$?"
## ls --all rejected
touch a; bb ls --all; echo "rc=$?"
## ls --full-time=x rejected
touch a; bb ls --full-time=x; echo "rc=$?"
## ls --group-directories-first=x rejected
touch a; bb ls --group-directories-first=x; echo "rc=$?"
## ls --color abbreviation ambiguity
touch a; bb ls --c=always | od -c; echo "rc=$?"
## ls --f abbreviation
touch -d '2001-02-03 04:05:06' a; TZ=UTC bb ls --f; echo "rc=$?"
## ls --g abbreviation
mkdir d; touch a; bb ls --g; echo "rc=$?"
