## small file
$ seq 1 5 > f
run bb more f
sleep 0.4
snap
wait
## exactly screen
$ seq 1 22 > f
run bb more f
sleep 0.4
snap
wait
## screen plus one
$ seq 1 24 > f
run bb more f
sleep 0.4
snap
type  
snap
wait
## screen 23
$ seq 1 23 > f
run bb more f
sleep 0.4
snap
wait
## 100 lines page
$ seq 1 100 > f
run bb more f
sleep 0.4
snap
type  
snap
type  
snap
type  
snap
type  
snap
type q
wait
## 100 lines enter
$ seq 1 100 > f
run bb more f
sleep 0.4
snap
keys Enter
snap
keys Enter
snap
keys Enter
snap
type q
wait
## enter sticks
$ seq 1 100 > f
run bb more f
sleep 0.4
keys Enter
snap
type  
snap
keys Enter
snap
keys Enter
snap
type q
wait
## r show the rest
$ seq 1 100 > f
run bb more f
sleep 0.4
type r
snap
wait
## R upper
$ seq 1 100 > f
run bb more f
sleep 0.4
type R
snap
wait
## r after enter
$ seq 1 100 > f
run bb more f
sleep 0.4
keys Enter
type r
snap
wait
## q
$ seq 1 100 > f
run bb more f
sleep 0.4
type q
snap
wait
## Q upper
$ seq 1 100 > f
run bb more f
sleep 0.4
type Q
snap
wait
## unknown key help
$ seq 1 100 > f
run bb more f
sleep 0.4
type x
snap
type y
snap
type  
snap
type q
wait
## unknown key escape
$ seq 1 100 > f
run bb more f
sleep 0.4
keys Up
snap
type  
snap
type q
wait
## unknown keys many
$ seq 1 100 > f
run bb more f
sleep 0.4
type abc
snap
type q
snap
wait
## space upper unknown
$ seq 1 100 > f
run bb more f
sleep 0.4
keys Tab
snap
keys BSpace
snap
type j
snap
type  
snap
type q
wait
## percent display
$ seq 1 100 > f
run bb more f
sleep 0.4
snap
type  
snap
type q
wait
## percent big file
$ seq 1 20000 > f
run bb more f
sleep 0.4
snap
type  
snap
type  
snap
type q
wait
## percent exact
$ python3 -c "print(chr(10)*99)" > f
run bb more f
sleep 0.4
snap
type  
snap
type q
wait
## percent tiny file
$ python3 -c "print(chr(10)*30)" > f
run bb more f
sleep 0.4
snap
type  
snap
type q
wait
## file size under 100
$ python3 -c "print(chr(10)*60)" > f; truncate -s 60 f
run bb more f
sleep 0.4
snap
type  
snap
type q
wait
## stdin pipe
run seq 1 100 | bb more
sleep 0.4
snap
type  
snap
type q
wait
## stdin redirect
$ seq 1 100 > f
run bb more < f
sleep 0.4
snap
type  
snap
type q
wait
## stdin short
run seq 1 5 | bb more
sleep 0.4
snap
wait
## stdin slow
run (seq 1 30; sleep 1; seq 31 100) | bb more
sleep 0.4
snap
sleep 1.5
snap
type  
snap
type q
wait
## stdin empty
run true | bb more
sleep 0.4
snap
wait
## empty file
$ : > f
run bb more f
sleep 0.4
snap
wait
## no final newline
$ printf 'abc\ndef' > f
run bb more f
sleep 0.4
snap
wait
## long lines wrap
$ python3 -c "print('x'*200); print('y'*80); print('z'*79); print('w'*160); print('end')" > f
run bb more f
sleep 0.4
snap
wait
## line exactly width
$ python3 -c "print('a'*80); print('b'*80); print('c')" > f
run bb more f
sleep 0.4
snap
wait
## line width 79
$ python3 -c "print('a'*79); print('b'*79); print('c')" > f
run bb more f
sleep 0.4
snap
wait
## wrap at prompt
$ python3 -c "print('\n'.join(['x'] * 22 + ['a'*85, 'tail']))" > f
run bb more f
sleep 0.4
snap
type  
snap
type q
wait
## wrap at prompt 2
$ python3 -c "print('\n'.join(['x'] * 21 + ['a'*170, 'tail']))" > f
run bb more f
sleep 0.4
snap
type  
snap
type  
snap
type q
wait
## tabs
$ printf 'a\tb\tc\n\tx\n12345678\tY\n1234567\tZ\n' > f
run bb more f
sleep 0.4
snap
wait
## tabs wrap
$ python3 -c "print('a\t'*20)" > f
run bb more f
sleep 0.4
snap
wait
## tabs at prompt
$ python3 -c "print('\n'.join(['x'] * 22 + ['\t\t\tfoo', 'tail']))" > f
run bb more f
sleep 0.4
snap
type  
snap
type q
wait
## tab at end of line
$ python3 -c "print('a'*77+'\tb'); print('c')" > f
run bb more f
sleep 0.4
snap
wait
## control chars
$ printf 'a\x01b\x02c\x1f\x7fd\n' > f
run bb more f
sleep 0.4
snap
wait
## nul bytes
$ printf 'a\x00b\n' > f
run bb more f
sleep 0.4
snap
wait
## high bytes
$ printf 'caf\xc3\xa9 \xff\n' > f
run bb more f
sleep 0.4
snap
wait
## crlf
$ printf 'a\r\nb\r\n' > f
run bb more f
sleep 0.4
snap
wait
## backspace
$ printf 'a\bb\n' > f
run bb more f
sleep 0.4
snap
wait
## two files
$ seq 1 30 > f
$ seq 100 130 > g
run bb more f g
sleep 0.4
snap
type  
snap
type  
snap
type  
snap
wait
## two files short
$ seq 1 5 > f
$ seq 6 10 > g
run bb more f g
sleep 0.4
snap
wait
## missing file
$ seq 1 5 > f
run bb more nofile f
sleep 0.4
snap
wait
## missing file last
$ seq 1 5 > f
run bb more f nofile
sleep 0.4
snap
wait
## directory
$ mkdir d
$ seq 1 5 > f
run bb more d f
sleep 0.4
snap
wait
## unreadable
$ seq 1 5 > f; chmod 000 f; seq 1 3 > g
run bb more f g; echo rc=$?; chmod 644 f
sleep 0.4
snap
wait
## quit in first of two
$ seq 1 100 > f
$ seq 1 5 > g
run bb more f g
sleep 0.4
type q
snap
wait
## r then second file
$ seq 1 100 > f
$ seq 1 50 > g
run bb more f g
sleep 0.4
type r
snap
wait
## options ignored
$ seq 1 5 > f
run bb more -d -e -f -l -s -u f
sleep 0.4
snap
wait
## options combined
$ seq 1 5 > f
run bb more -dfs f
sleep 0.4
snap
wait
## bad option
$ seq 1 5 > f
run bb more -z f 2>&1 | head -20; echo rc=$?
sleep 0.4
wait
## --help
run bb more --help 2>&1 | head -20; echo rc=$?
sleep 0.4
wait
## stdout not tty
$ seq 1 5 > f
run bb more f | cat; echo rc=$?
sleep 0.4
wait
## stdout not tty stdin
run seq 1 5 | bb more | cat; echo rc=$?
sleep 0.4
wait
## stdout not tty missing
run bb more nofile | cat; echo rc=$?
sleep 0.4
wait
## stdout redirect
$ seq 1 5 > f
run bb more f > o; echo rc=$?; cat o
sleep 0.4
wait
## no args
run bb more; echo rc=$?
sleep 0.4
wait
## size 30x8 [size=30x8]
$ seq 1 100 > f
run bb more f
sleep 0.4
snap
type  
snap
keys Enter
snap
type q
wait
## size 20x5 [size=20x5]
$ seq 1 100 > f
run bb more f
sleep 0.4
snap
type  
snap
type q
wait
## size 120x40 [size=120x40]
$ seq 1 100 > f
run bb more f
sleep 0.4
snap
type  
snap
type q
wait
## size 80x2 [size=80x2]
$ seq 1 100 > f
run bb more f
sleep 0.4
snap
type  
snap
keys Enter
snap
type q
wait
## narrow wrap [size=30x10]
$ python3 -c "print('x'*200); print('y'*80); print('z'*79); print('w'*160); print('end')" > f
run bb more f
sleep 0.4
snap
type  
snap
type q
wait
## typed ahead
$ seq 1 100 > f
run bb more f
sleep 0.4
snap
type   qq
snap
wait
## ctrl-c at prompt
$ seq 1 100 > f
run bb more f
sleep 0.4
keys C-c
snap
wait
## ctrl-backslash
$ seq 1 100 > f
run bb more f
sleep 0.4
keys 'C-\'
snap
wait
## big file
$ seq 1 100000 > f
run bb more f
sleep 0.4
snap
type  
snap
type q
snap
wait
## long line big
$ python3 -c "print('x'*5000)" > f
run bb more f
sleep 0.4
snap
type  
snap
type  
snap
type q
wait
## more dies of TERM at the prompt: newline, terminal restored, status 1
$ seq 1 100 > f
run { bb more f; } 2>/dev/null; r=$?; stty -a | grep -ow -e icanon -e -icanon -e echo -e -echo -e isig -e -isig | tr '\n' ' '; echo "rc=$r"
sleep 0.4
snap
signal TERM more
wait
snap
## more dies of HUP while reading a pipe
run { (seq 1 5; sleep 30) | bb more; } 2>/dev/null; r=$?; stty -a | grep -ow -e icanon -e -icanon -e echo -e -echo | tr '\n' ' '; echo "rc=$r"
sleep 0.4
signal HUP more
wait
snap
## more ctrl-c while reading a pipe
run (seq 1 5; sleep 30) | bb more; r=$?; stty -a | grep -ow -e icanon -e -icanon -e echo -e -echo | tr '\n' ' '; echo "rc=$r"
sleep 0.4
keys C-c
wait
snap
