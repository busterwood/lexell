## ed session: print, append, write, quit
$ printf 'one\ntwo\nthree\n' > f
run bb ed f
sleep 0.3
snap
type ,p
keys Enter
snap
type 2a
keys Enter
type inserted line
keys Enter
type .
keys Enter
type ,p
keys Enter
snap
type w
keys Enter
type q
keys Enter
wait
## ed -p prompt is shown on the terminal
$ printf 'one\ntwo\n' > f
run bb ed -p '*' f
sleep 0.3
snap
type 1p
keys Enter
snap
type q
keys Enter
wait
## ed quit with unsaved changes asks
$ printf 'one\ntwo\n' > f
run bb ed -p '> ' f
type 1d
keys Enter
type q
keys Enter
snap
type n
keys Enter
snap
type q
keys Enter
type y
keys Enter
wait
## ed line editing: left, Home, End, Delete, backspace
$ printf 'one\ntwo\n' > f
run bb ed -p '> ' f
type 1s/one/abcdef/
keys Left Left Left Left BSpace
snap
keys Home
type 1
snap
keys End
snap
keys Enter
type 1p
keys Enter
snap
keys C-d
wait
## ed line editing: Ctrl-A Ctrl-E Ctrl-K Ctrl-U Ctrl-W
run bb ed -p '> '
type hello world
keys C-w
snap
keys C-a
snap
keys C-e
type xyz
keys C-b C-b C-k
snap
keys C-u
snap
keys C-d
wait
## ed Ctrl-C in append mode returns to the prompt
run bb ed -p '> '
type a
keys Enter
type first
keys Enter
type unfinished
keys C-c
snap
type ,p
keys Enter
snap
keys C-d
wait
## ed Ctrl-D at an empty prompt exits
run bb ed -p '> '
snap
keys C-d
wait
## ed Ctrl-D deletes a character in a line
run bb ed -p '> '
type abc
keys Left Left C-d
snap
keys C-c
keys C-d
wait
## ed long line wraps over the terminal width
run bb ed -p '> '
type a
keys Enter
type 0123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789
snap
keys Left Left Left
type XX
snap
keys Enter
type .
keys Enter
type ,p
keys Enter
snap
keys C-d
wait
## ed UTF-8 text typed and edited
run bb ed -p '> '
type a
keys Enter
type h
type é
type ü
snap
keys Left BSpace
snap
keys Enter
type .
keys Enter
type ,p
keys Enter
snap
keys C-d
wait
## ed arrow keys: history keys beep, right moves
run bb ed -p '> '
type abc
keys Left Left Right Up Down
snap
keys C-c
keys C-d
wait
## ed Alt-d and Alt-Backspace word deletion
run bb ed -p '> '
type one two three
keys M-b
snap
keys M-d
snap
keys M-BSpace
snap
keys C-c
keys C-d
wait
## ed clear screen with Ctrl-L redraws the line
run bb ed -p '> '
type 1p
keys C-l
snap
keys C-c
keys C-d
wait
## ed Ctrl-R reverse search prompt (no history)
run bb ed -p '> '
type abc
keys C-r
type x
snap
keys Enter
snap
keys C-c
keys C-d
wait
## ed control and high characters are shown with l
$ printf 'a\tb\n' > f
run bb ed f
type l
keys Enter
snap
type q
keys Enter
wait
## ed errors go to the terminal
$ printf 'one\n' > f
run bb ed f
type 9p
keys Enter
type x
keys Enter
type /zzz/
keys Enter
snap
type q
keys Enter
wait
## ed insert with i on an empty buffer
run bb ed
type i
keys Enter
type top
keys Enter
type .
keys Enter
type ,p
keys Enter
snap
type q
keys Enter
type y
keys Enter
wait
## ed text longer than the maximum is cut
run bb ed
type a
keys Enter
type aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
keys Enter
type .
keys Enter
type =
keys Enter
snap
keys C-d
wait
## ed wrapped line: Home, End and kill across screen lines
run bb ed -p '> '
type 0123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789
keys C-a
snap
keys C-e
snap
keys C-a Right Right Right
type ##
snap
keys C-k
snap
keys C-c
keys C-d
wait
## ed Ctrl-U on a wrapped line
run bb ed -p '> '
type 0123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789
keys Left Left Left Left Left
keys C-u
snap
keys C-c
keys C-d
wait
## ed Delete key and Home/End escape sequences
run bb ed -p '> '
type abcdef
keys Home Delete Delete
snap
keys End BSpace
snap
keys C-c
keys C-d
wait
## ed Ctrl-Left and Ctrl-Right word jumps
run bb ed -p '> '
type one two three
keys C-Left
snap
keys C-Left
snap
keys C-Right
snap
keys C-c
keys C-d
wait
## ed prompt escapes: user and cwd are not tested but newline and bracket are
run bb ed -p 'a\n[\e[1m]b> '
type x
snap
keys C-c
keys C-d
wait
## ed a line of exactly the terminal width
run bb ed
type 012345678901234567890123456789012345678901234567890123456789012345678901234567
snap
type 9
snap
keys C-c
keys C-d
wait
## ed prompt then width-wrapping text
run bb ed -p '> '
type 01234567890123456789012345678901234567890123456789012345678901234567890123456
snap
type 8
snap
keys BSpace BSpace
snap
keys C-c
keys C-d
wait
## ed control characters in the line are ignored
run bb ed -p '> '
type ab
keys C-t C-x
type cd
snap
keys C-c
keys C-d
wait
