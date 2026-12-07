## small file
$ seq 1 5 > f
run bb less f
sleep 0.4
snap
type q
wait
## exactly screen minus one
$ seq 1 22 > f
run bb less f
sleep 0.4
snap
type q
wait
## exactly 23 lines
$ seq 1 23 > f
run bb less f
sleep 0.4
snap
type q
wait
## 24 lines
$ seq 1 24 > f
run bb less f
sleep 0.4
snap
type q
wait
## 100 lines first screen
$ seq 1 100 > f
run bb less f
sleep 0.4
snap
type q
wait
## empty file
$ : > f
run bb less f
sleep 0.4
snap
type q
wait
## single empty line
$ printf '\n' > f
run bb less f
sleep 0.4
snap
type q
wait
## no final newline
$ printf 'abc\ndef' > f
run bb less f
sleep 0.4
snap
type q
wait
## only newlines
$ printf '\n\n\n' > f
run bb less f
sleep 0.4
snap
type q
wait
## long lines wrap
$ python3 -c "print('x'*200); print('y'*80); print('z'*79); print('w'*160); print('end')" > f
run bb less f
sleep 0.4
snap
type j
snap
type j
snap
type G
snap
type q
wait
## line exactly width
$ python3 -c "print('a'*80); print('b'*80); print('c')" > f
run bb less f
sleep 0.4
snap
type q
wait
## tabs
$ printf 'a\tb\tc\n\tx\n12345678\tY\n1234567\tZ\n' > f
run bb less f
sleep 0.4
snap
type q
wait
## tabs wrap
$ python3 -c "print('a\t'*20)" > f
run bb less f
sleep 0.4
snap
type q
wait
## control chars
$ printf 'a\x01b\x02c\x1f\x7fd\x9b e\n' > f
run bb less f
sleep 0.4
snap
type q
wait
## nul bytes
$ printf 'a\x00b\x00\x00c\n' > f
run bb less f
sleep 0.4
snap
type q
wait
## high bytes
$ printf 'caf\xc3\xa9 \xff\xfe \x80\n' > f
run bb less f
sleep 0.4
snap
type q
wait
## backspace overstrike
$ printf 'a\bab\b\bc\x08x\n_\bx\n' > f
run bb less f
sleep 0.4
snap
type q
wait
## backspace after tab
$ printf 'a\t\bb\n' > f
run bb less f
sleep 0.4
snap
type q
wait
## crlf
$ printf 'a\r\nb\r\n' > f
run bb less f
sleep 0.4
snap
type q
wait
## esc sequences no -R
$ printf '\x1b[31mred\x1b[0m plain\n' > f
run bb less f
sleep 0.4
snap
type q
wait
## esc sequences -R
$ printf '\x1b[31mred\x1b[0m plain \x1b[1;32mgreen\x1b[m\n' > f
run bb less -R f
sleep 0.4
snap
type q
wait
## -R odd escapes
$ printf '\x1b[3x A \x1b[12;ab B \x1b[1;2m C\n' > f
run bb less -R f
sleep 0.4
snap
type q
wait
## LESS env R
$ printf '\x1b[31mred\x1b[0m plain\n' > f
run LESS=R bb less f
sleep 0.4
snap
type q
wait
## LESS env junk
$ seq 1 100 > f
run LESS=FRSXMK bb less f
sleep 0.4
snap
type j
snap
type q
wait
## LESS env F small
$ seq 1 5 > f
run LESS=F bb less f
sleep 0.4
snap
wait
## LESS env M
$ seq 1 100 > f
run LESS=M bb less f
sleep 0.4
snap
type q
wait
## LESS env S
$ python3 -c "print('x'*200); print('y'*80); print('z'*79); print('w'*160); print('end')" > f
run LESS=S bb less f
sleep 0.4
snap
type q
wait
## scroll j
$ seq 1 100 > f
run bb less f
sleep 0.4
type j
type j
type j
snap
type q
wait
## scroll e
$ seq 1 100 > f
run bb less f
sleep 0.4
type e
type e
snap
type q
wait
## scroll enter
$ seq 1 100 > f
run bb less f
sleep 0.4
keys Enter
keys Enter
snap
type q
wait
## scroll down arrow
$ seq 1 100 > f
run bb less f
sleep 0.4
keys Down
keys Down
snap
type q
wait
## scroll k
$ seq 1 100 > f
run bb less f
sleep 0.4
type j
type j
type k
snap
type q
wait
## scroll y
$ seq 1 100 > f
run bb less f
sleep 0.4
type j
type j
type y
snap
type q
wait
## scroll up arrow
$ seq 1 100 > f
run bb less f
sleep 0.4
type j
keys Up
snap
type q
wait
## scroll k at top
$ seq 1 100 > f
run bb less f
sleep 0.4
type k
snap
type q
wait
## scroll y at top
$ seq 1 100 > f
run bb less f
sleep 0.4
type y
snap
type q
wait
## scroll space
$ seq 1 100 > f
run bb less f
sleep 0.4
type  
type  
snap
type q
wait
## scroll f
$ seq 1 100 > f
run bb less f
sleep 0.4
type f
snap
type q
wait
## scroll z
$ seq 1 100 > f
run bb less f
sleep 0.4
type z
snap
type q
wait
## scroll page down
$ seq 1 100 > f
run bb less f
sleep 0.4
keys NPage
keys NPage
snap
type q
wait
## scroll page up
$ seq 1 100 > f
run bb less f
sleep 0.4
keys NPage
keys NPage
keys PPage
snap
type q
wait
## scroll b
$ seq 1 100 > f
run bb less f
sleep 0.4
type  
type  
type b
snap
type q
wait
## scroll w
$ seq 1 100 > f
run bb less f
sleep 0.4
type  
type w
snap
type q
wait
## scroll b at top
$ seq 1 100 > f
run bb less f
sleep 0.4
type b
snap
type q
wait
## scroll d
$ seq 1 100 > f
run bb less f
sleep 0.4
type d
type d
snap
type q
wait
## scroll u
$ seq 1 100 > f
run bb less f
sleep 0.4
type d
type d
type u
snap
type q
wait
## scroll u at top
$ seq 1 100 > f
run bb less f
sleep 0.4
type u
snap
type q
wait
## scroll g
$ seq 1 100 > f
run bb less f
sleep 0.4
type G
type g
snap
type q
wait
## scroll G
$ seq 1 100 > f
run bb less f
sleep 0.4
type G
snap
type q
wait
## scroll home end
$ seq 1 100 > f
run bb less f
sleep 0.4
keys End
keys Home
snap
type q
wait
## scroll <
$ seq 1 100 > f
run bb less f
sleep 0.4
type G
type <
snap
type q
wait
## scroll >
$ seq 1 100 > f
run bb less f
sleep 0.4
type >
snap
type q
wait
## scroll p
$ seq 1 100 > f
run bb less f
sleep 0.4
type G
type p
snap
type q
wait
## scroll percent
$ seq 1 100 > f
run bb less f
sleep 0.4
type G
type %
snap
type q
wait
## scroll past end
$ seq 1 100 > f
run bb less f
sleep 0.4
type  
type  
type  
type  
type  
type  
snap
type q
wait
## scroll j past end
$ seq 1 100 > f
run bb less f
sleep 0.4
type G
type j
type j
snap
type q
wait
## scroll space at end
$ seq 1 100 > f
run bb less f
sleep 0.4
type G
type  
snap
type q
wait
## scroll d at end
$ seq 1 100 > f
run bb less f
sleep 0.4
type G
type d
snap
type q
wait
## scroll r
$ seq 1 100 > f
run bb less f
sleep 0.4
type j
type r
snap
type q
wait
## scroll R
$ seq 1 100 > f
run bb less f
sleep 0.4
type j
type R
snap
type q
wait
## scroll unknown keys
$ seq 1 100 > f
run bb less f
sleep 0.4
type x
type X
type Z
type v
type H
type t
keys C-a
keys C-g
keys Escape
keys Tab
keys BSpace
snap
type q
wait
## scroll left right arrows
$ seq 1 100 > f
run bb less f
sleep 0.4
keys Left
keys Right
snap
type q
wait
## scroll insert delete
$ seq 1 100 > f
run bb less f
sleep 0.4
keys IC
keys DC
snap
type q
wait
## scroll backslash
$ seq 1 100 > f
run bb less f
sleep 0.4
type \
snap
type q
wait
## scroll ctrl keys ignored
$ seq 1 100 > f
run bb less f
sleep 0.4
keys C-f
keys C-b
keys C-n
keys C-p
keys C-l
keys C-d
keys C-u
keys C-e
keys C-y
keys C-v
snap
type q
wait
## scroll steps shown
$ seq 1 100 > f
run bb less f
sleep 0.4
type j
snap
type j
snap
type  
snap
type b
snap
type G
snap
type g
snap
type q
wait
## count 5j
$ seq 1 100 > f
run bb less f
sleep 0.4
type 5j
snap
type q
wait
## count 5e
$ seq 1 100 > f
run bb less f
sleep 0.4
type 5e
snap
type q
wait
## count 10k
$ seq 1 100 > f
run bb less f
sleep 0.4
type G
type 10k
snap
type q
wait
## count 3 space
$ seq 1 100 > f
run bb less f
sleep 0.4
type 3 
snap
type q
wait
## count 5z
$ seq 1 100 > f
run bb less f
sleep 0.4
type 5z
snap
type q
wait
## count 10f
$ seq 1 100 > f
run bb less f
sleep 0.4
type 10f
snap
type q
wait
## count 5b
$ seq 1 100 > f
run bb less f
sleep 0.4
type G
type 5b
snap
type q
wait
## count 5w
$ seq 1 100 > f
run bb less f
sleep 0.4
type G
type 5w
snap
type q
wait
## count 5y
$ seq 1 100 > f
run bb less f
sleep 0.4
type G
type 5y
snap
type q
wait
## count 3d
$ seq 1 100 > f
run bb less f
sleep 0.4
type 3d
snap
type q
wait
## count 3u
$ seq 1 100 > f
run bb less f
sleep 0.4
type G
type 3u
snap
type q
wait
## count 50g
$ seq 1 100 > f
run bb less f
sleep 0.4
type 50g
snap
type q
wait
## count 50G
$ seq 1 100 > f
run bb less f
sleep 0.4
type 50G
snap
type q
wait
## count 50<
$ seq 1 100 > f
run bb less f
sleep 0.4
type 50<
snap
type q
wait
## count 50>
$ seq 1 100 > f
run bb less f
sleep 0.4
type 50>
snap
type q
wait
## count 50p
$ seq 1 100 > f
run bb less f
sleep 0.4
type 50p
snap
type q
wait
## count 50%
$ seq 1 100 > f
run bb less f
sleep 0.4
type 50%
snap
type q
wait
## count 1g
$ seq 1 100 > f
run bb less f
sleep 0.4
type 1g
snap
type q
wait
## count 0g
$ seq 1 100 > f
run bb less f
sleep 0.4
type 0g
snap
type q
wait
## count count enter
$ seq 1 100 > f
run bb less f
sleep 0.4
type 5
keys Enter
snap
type q
wait
## count count down
$ seq 1 100 > f
run bb less f
sleep 0.4
type 5
keys Down
snap
type q
wait
## count count up
$ seq 1 100 > f
run bb less f
sleep 0.4
type G
type 5
keys Up
snap
type q
wait
## count count then junk
$ seq 1 100 > f
run bb less f
sleep 0.4
type 5
type x
snap
type q
wait
## count count 0
$ seq 1 100 > f
run bb less f
sleep 0.4
type 0j
snap
type q
wait
## count count big
$ seq 1 100 > f
run bb less f
sleep 0.4
type 99999999j
snap
type q
wait
## count count bigger
$ seq 1 100 > f
run bb less f
sleep 0.4
type 12345678901234567890j
snap
type q
wait
## count count 15 digits
$ seq 1 100 > f
run bb less f
sleep 0.4
type 123456789012345j
snap
type q
wait
## count count 200G
$ seq 1 100 > f
run bb less f
sleep 0.4
type 200G
snap
type q
wait
## count count 100G
$ seq 1 100 > f
run bb less f
sleep 0.4
type 100G
snap
type q
wait
## count count 101g
$ seq 1 100 > f
run bb less f
sleep 0.4
type 101g
snap
type q
wait
## count multi digit
$ seq 1 100 > f
run bb less f
sleep 0.4
type 1
type 2
type j
snap
type q
wait
## count count escape
$ seq 1 100 > f
run bb less f
sleep 0.4
type 5
keys Escape
snap
type j
snap
type q
wait
## count display
$ seq 1 100 > f
run bb less f
sleep 0.4
type 1
snap
type 2
snap
type 3
snap
keys Enter
snap
type q
wait
## count then n without search
$ seq 1 100 > f
run bb less f
sleep 0.4
type 3n
snap
type q
wait
## count p with -M
$ seq 1 100 > f
run bb less -M f
sleep 0.4
type 50p
snap
type 99p
snap
type q
wait
## count p stdin
$ seq 1 100 
run seq 1 100 | bb less
sleep 0.4
type 50p
snap
type q
wait
## -M basic
$ seq 1 100 > f
run bb less -M f
sleep 0.4
snap
type j
snap
type G
snap
keys NPage
snap
type q
wait
## -m basic
$ seq 1 100 > f
run bb less -m f
sleep 0.4
snap
type  
snap
type G
snap
type q
wait
## -M small file
$ seq 1 5 > f
run bb less -M f
sleep 0.4
snap
type q
wait
## -M empty file
$ : > f
run bb less -M f
sleep 0.4
snap
type q
wait
## -M one screen exactly
$ seq 1 23 > f
run bb less -M f
sleep 0.4
snap
type q
wait
## -M no final newline
$ printf 'abc\ndef' > f
run bb less -M f
sleep 0.4
snap
type q
wait
## -M multiple files
$ seq 1 100 > f
$ seq 1 50 > g
run bb less -M f g
sleep 0.4
snap
type :n
snap
type :p
snap
type G
snap
type q
wait
## = command
$ seq 1 100 > f
run bb less f
sleep 0.4
type =
snap
type j
type =
snap
type q
wait
## = with -M
$ seq 1 100 > f
run bb less -M f
sleep 0.4
type j
type =
snap
type q
wait
## :f command
$ seq 1 100 > f
run bb less f
sleep 0.4
type :f
snap
type q
wait
## :f with -M
$ seq 1 100 > f
run bb less -M f
sleep 0.4
type :f
snap
type q
wait
## -M stdin
run seq 1 100 | bb less -M
sleep 0.4
snap
type G
snap
type q
wait
## -M percent rounding
$ seq 1 37 > f
run bb less -M f
sleep 0.4
snap
type j
snap
type j
type j
snap
type G
snap
type q
wait
## -M long file
$ seq 1 20000 > f
run bb less -M f
sleep 0.4
snap
type G
snap
type 10000g
snap
type q
wait
## -M with S
$ python3 -c "print('x'*200); print('y'*80); print('z'*79); print('w'*160); print('end')" > f
run bb less -M -S f
sleep 0.4
snap
type j
snap
type G
snap
type q
wait
## END marker
$ seq 1 24 > f
run bb less f
sleep 0.4
type G
snap
type k
snap
type q
wait
## END multiple files
$ seq 1 24 > f
$ seq 1 30 > g
run bb less f g
sleep 0.4
type G
snap
type :n
snap
type G
snap
type q
wait
## -N
$ seq 1 100 > f
run bb less -N f
sleep 0.4
snap
type G
snap
type q
wait
## -N long lines
$ python3 -c "print('x'*200); print('y'*80); print('z'*79); print('w'*160); print('end')" > f
run bb less -N f
sleep 0.4
snap
type j
snap
type G
snap
type q
wait
## -N tabs
$ printf 'a\tb\n\tx\n' > f
run bb less -N f
sleep 0.4
snap
type q
wait
## -N 10000 lines
$ seq 1 20000 > f
run bb less -N f
sleep 0.4
type G
snap
type q
wait
## -N toggle
$ python3 -c "print('x'*200); print('y'*80); print('z'*79); print('w'*160); print('end')" > f
run bb less f
sleep 0.4
snap
type -
type N
snap
type -
type N
snap
type q
wait
## -N stdin
run seq 1 50 | bb less -N
sleep 0.4
snap
type q
wait
## -S
$ python3 -c "print('x'*200); print('y'*80); print('z'*79); print('w'*160); print('end')" > f
run bb less -S f
sleep 0.4
snap
type j
snap
type j
type j
type j
snap
type G
snap
type q
wait
## -S toggle
$ python3 -c "print('x'*200); print('y'*80); print('z'*79); print('w'*160); print('end')" > f
run bb less f
sleep 0.4
snap
type -
type S
snap
type j
snap
type -
type S
snap
type q
wait
## -S scroll back
$ python3 -c "print('x'*200); print('y'*80); print('z'*79); print('w'*160); print('end')" > f
run bb less -S f
sleep 0.4
type G
type k
type k
snap
type g
snap
type b
snap
type q
wait
## -S N
$ python3 -c "print('x'*200); print('y'*80); print('z'*79); print('w'*160); print('end')" > f
run bb less -S -N f
sleep 0.4
snap
type j
snap
type G
snap
type q
wait
## -S pagedown
$ python3 -c "print(chr(10).join('x'*(100+i) for i in range(60)))" > f
run bb less -S f
sleep 0.4
type  
snap
type  
snap
type b
snap
type 5j
snap
type G
snap
type q
wait
## -E
$ seq 1 100 > f
run bb less -E f
sleep 0.4
type  
type  
type  
type  
snap
wait
## -E small
$ seq 1 5 > f
run bb less -E f
sleep 0.4
snap
wait
## -E at end
$ seq 1 24 > f
run bb less -E f
sleep 0.4
type  
snap
wait
## -F small
$ seq 1 5 > f
run bb less -F f
sleep 0.4
snap
wait
## -F big
$ seq 1 100 > f
run bb less -F f
sleep 0.4
snap
type q
wait
## -F exact
$ seq 1 22 > f
run bb less -F f
sleep 0.4
snap
wait
## -F 23
$ seq 1 23 > f
run bb less -F f
sleep 0.4
snap
wait
## -F stdin
run seq 1 5 | bb less -F
sleep 0.4
snap
wait
## -~
$ seq 1 5 > f
run bb less -~ f
sleep 0.4
snap
type q
wait
## -~ then toggle
$ seq 1 5 > f
run bb less f
sleep 0.4
type -
type ~
snap
type j
snap
type q
wait
## -I search
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less -I f
sleep 0.4
type /ALPHA
keys Enter
snap
type q
wait
## -M -m both
$ seq 1 100 > f
run bb less -M -m f
sleep 0.4
snap
type q
wait
## -m -M toggles
$ seq 1 100 > f
run bb less f
sleep 0.4
type -
type M
snap
type -
type M
snap
type -
type m
snap
type -
type m
snap
type q
wait
## toggle E
$ seq 1 24 > f
run bb less f
sleep 0.4
type -
type E
snap
type G
snap
wait
## toggle unknown
$ seq 1 100 > f
run bb less f
sleep 0.4
type -
type z
snap
type -
keys Escape
snap
type q
wait
## dash then q
$ seq 1 100 > f
run bb less f
sleep 0.4
type -
type q
wait
## -T ignored
$ seq 1 5 > f
run bb less -T tags f
sleep 0.4
snap
type q
wait
## -s -X ignored
$ seq 1 5 > f
run bb less -s -X f
sleep 0.4
snap
type q
wait
## combined opts
$ seq 1 100 > f
run bb less -MN f
sleep 0.4
snap
type q
wait
## combined opts 2
$ seq 1 100 > f
run bb less -NSM f
sleep 0.4
snap
type q
wait
## -h bad option
$ seq 1 5 > f
run bb less -h f 2>&1 | head -30; echo rc=$?
sleep 0.4
wait
## -z bad option
$ seq 1 5 > f
run bb less -z f 2>&1 | head -30; echo rc=$?
sleep 0.4
wait
## --help
$ seq 1 5 > f
run bb less --help 2>&1 | head -30; echo rc=$?
sleep 0.4
wait
## / forward
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /gamma
keys Enter
snap
type n
snap
type n
snap
type N
snap
type q
wait
## ? backward
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type G
type ?kappa
keys Enter
snap
type n
snap
type N
snap
type q
wait
## / highlight
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /eta
keys Enter
snap
type q
wait
## / no match
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /zzzz
keys Enter
snap
type n
snap
type q
wait
## / empty
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /
keys Enter
snap
type q
wait
## / empty after search
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /gamma
keys Enter
type /
keys Enter
snap
type n
snap
type q
wait
## / escape
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /gam
keys Escape
snap
type j
snap
type q
wait
## / backspace
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /gamx
keys BSpace
type ma
keys Enter
snap
type q
wait
## / backspace all
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /ab
keys BSpace
keys BSpace
keys BSpace
snap
keys Enter
snap
type q
wait
## / del key
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /ab
keys C-h
snap
type q
wait
## / bad regex
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /[
keys Enter
snap
type /\(
keys Enter
snap
type /a**
keys Enter
snap
type q
wait
## / regex basic
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /^alpha
keys Enter
snap
type /a.*a$
keys Enter
snap
type q
wait
## / regex classes
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /[ei]ta
keys Enter
snap
type q
wait
## / regex star empty match
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /x*
keys Enter
snap
type q
wait
## / regex alternation basic
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /alpha\|beta
keys Enter
snap
type q
wait
## / regex escaped
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /a\{2\}
keys Enter
snap
type q
wait
## / regex icase flag
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /ALPHA
keys Enter
snap
type q
wait
## / then ? direction
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /gamma
keys Enter
type ?beta
keys Enter
snap
type n
snap
type N
snap
type q
wait
## n at last match
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /zeta
keys Enter
type G
type n
snap
type n
snap
type q
wait
## N at first
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /zeta
keys Enter
type N
snap
type N
snap
type q
wait
## 3n
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /mu
keys Enter
type 3n
snap
type q
wait
## 5N
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type G
type ?mu
keys Enter
type 5N
snap
type q
wait
## count search
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type 3/mu
keys Enter
snap
type q
wait
## count search backward
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type G
type 3?mu
keys Enter
snap
type q
wait
## search from middle
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type 50g
type /mu
keys Enter
snap
type n
snap
type q
wait
## search backward from middle
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type 100g
type ?mu
keys Enter
snap
type n
snap
type q
wait
## search in long lines
$ python3 -c "print('x'*200); print('y'*80); print('z'*79); print('w'*160); print('end')" > f
run bb less f
sleep 0.4
type /w
keys Enter
snap
type /xx
keys Enter
snap
type q
wait
## search control chars
$ printf 'a\x01b\nplain\n' > f
run bb less f
sleep 0.4
type /a
keys Enter
snap
type q
wait
## search stdin
run seq 1 100 | bb less
sleep 0.4
type /9
keys Enter
snap
type n
snap
type q
wait
## search slow stdin
run (seq 1 50; sleep 1; seq 51 100) | bb less
sleep 0.4
type /7
keys Enter
snap
type q
wait
## search long file
$ seq 1 5000 > f
run bb less f
sleep 0.4
type /4999
keys Enter
snap
type ?1234
keys Enter
snap
type q
wait
## search highlight tabs
$ printf 'a\tfoo\tb\nfoo foo foo\n' > f
run bb less f
sleep 0.4
type /foo
keys Enter
snap
type q
wait
## search then toggle N
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /gamma
keys Enter
type -
type N
snap
type n
snap
type q
wait
## search then resize wrap -S
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /gamma
keys Enter
type -
type S
snap
type n
snap
type q
wait
## search then examine
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
$ seq 1 5 > g
run bb less f g
sleep 0.4
type /gamma
keys Enter
type :n
snap
type n
snap
type q
wait
## search not found in -S
$ python3 -c "print('x'*200); print('y'*80); print('z'*79); print('w'*160); print('end')" > f
run bb less -S f
sleep 0.4
type /zzz
keys Enter
snap
type /end
keys Enter
snap
type q
wait
## search wide pattern
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
keys Enter
snap
type q
wait
## search prompt long
$ python3 -c "import random; random.seed(3); w='alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu'.split(); print('\n'.join(' '.join(random.choice(w) for _ in range(random.randint(0,14))) for _ in range(200)))" > f
run bb less f
sleep 0.4
type /aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
snap
type q
wait
## marks
$ seq 1 100 > f
run bb less f
sleep 0.4
type 5j
type ma
type G
type 'a
snap
type G
type mb
type g
type 'b
snap
type q
wait
## mark not set
$ seq 1 100 > f
run bb less f
sleep 0.4
type 'a
snap
type 'z
snap
type q
wait
## mark invalid
$ seq 1 100 > f
run bb less f
sleep 0.4
type m1
snap
type '1
snap
type m
keys Escape
snap
type q
wait
## marks overwrite
$ seq 1 100 > f
run bb less f
sleep 0.4
type j
type ma
type j
type mb
type j
type mc
type j
type md
type j
type me
type j
type mf
type j
type mg
type j
type mh
type j
type mi
type j
type mj
type j
type mk
type j
type ml
type j
type mm
type j
type mn
type j
type mo
type j
type mp
type 'a
snap
type 'p
snap
type 'o
snap
type q
wait
## marks 14
$ seq 1 100 > f
run bb less f
sleep 0.4
type j
type ma
type j
type mb
type j
type mc
type j
type md
type j
type me
type j
type mf
type j
type mg
type j
type mh
type j
type mi
type j
type mj
type j
type mk
type j
type ml
type j
type mm
type j
type mn
type 'z
snap
type 'a
snap
type q
wait
## marks prompt
$ seq 1 100 > f
run bb less f
sleep 0.4
type m
snap
type '
snap
type q
wait
## mark upper
$ seq 1 100 > f
run bb less f
sleep 0.4
type 5j
type mA
type G
type 'A
snap
type q
wait
## bracket {
$ printf 'int main() {\n  if (x) {\n    foo(a[1], (b));\n  }\n  return 0;\n}\n' > f; for i in $(seq 1 30); do echo "line $i" >> f; done
run bb less f
sleep 0.4
type {
snap
type }
snap
type q
wait
## bracket (
$ printf 'int main() {\n  if (x) {\n    foo(a[1], (b));\n  }\n  return 0;\n}\n' > f; for i in $(seq 1 30); do echo "line $i" >> f; done
run bb less f
sleep 0.4
type 2j
type (
snap
type q
wait
## bracket [
$ printf 'int main() {\n  if (x) {\n    foo(a[1], (b));\n  }\n  return 0;\n}\n' > f; for i in $(seq 1 30); do echo "line $i" >> f; done
run bb less f
sleep 0.4
type [
snap
type q
wait
## bracket } bottom
$ printf 'int main() {\n  if (x) {\n    foo(a[1], (b));\n  }\n  return 0;\n}\n' > f; for i in $(seq 1 30); do echo "line $i" >> f; done
run bb less f
sleep 0.4
type 7j
type }
snap
type G
type }
snap
type q
wait
## bracket ) ]
$ printf 'int main() {\n  if (x) {\n    foo(a[1], (b));\n  }\n  return 0;\n}\n' > f; for i in $(seq 1 30); do echo "line $i" >> f; done
run bb less f
sleep 0.4
type )
snap
type ]
snap
type q
wait
## bracket no match
$ printf 'int main() {\n  if (x) {\n    foo(a[1], (b));\n  }\n  return 0;\n}\n' > f; for i in $(seq 1 30); do echo "line $i" >> f; done
run bb less f
sleep 0.4
type 5j
type {
snap
type q
wait
## bracket in top line
$ printf 'int main() {\n  if (x) {\n    foo(a[1], (b));\n  }\n  return 0;\n}\n' > f; for i in $(seq 1 30); do echo "line $i" >> f; done
run bb less f
sleep 0.4
type {
snap
type q
wait
## bracket small file
$ printf 'one two three\nfour five six\n\nseven eight nine\nten eleven twelve\n  indented line\nlast one\nfoo(bar) {baz} [qux]\n' > f
run bb less f
sleep 0.4
type {
snap
type (
snap
type [
snap
type }
snap
type q
wait
## bracket match right
$ printf '{\n\n\n}\nx\n' > f; seq 1 40 >> f
run bb less f
sleep 0.4
type {
snap
type q
wait
## bracket match left
$ seq 1 40 > f; printf '{\n\n\n}\n' >> f
run bb less f
sleep 0.4
type G
type }
snap
type q
wait
## :n :p
$ seq 1 100 > f
$ seq 1 50 > g
$ seq 1 30 > h
run bb less f g h
sleep 0.4
type :n
snap
type :n
snap
type :n
snap
type :p
snap
type :p
snap
type :p
snap
type q
wait
## :x
$ seq 1 100 > f
$ seq 1 50 > g
$ seq 1 30 > h
run bb less f g h
sleep 0.4
type :x
snap
type :n
type :n
type :x
snap
type q
wait
## :d
$ seq 1 100 > f
$ seq 1 50 > g
$ seq 1 30 > h
run bb less f g h
sleep 0.4
type :d
snap
type :d
snap
type :d
snap
type :d
snap
type q
wait
## :d middle
$ seq 1 100 > f
$ seq 1 50 > g
$ seq 1 30 > h
run bb less f g h
sleep 0.4
type :n
type :d
snap
type :p
snap
type q
wait
## :d last
$ seq 1 100 > f
$ seq 1 50 > g
$ seq 1 30 > h
run bb less f g h
sleep 0.4
type :n
type :n
type :d
snap
type q
wait
## :q
$ seq 1 100 > f
run bb less f
sleep 0.4
type :q
wait
## :q prompt
$ seq 1 100 > f
run bb less f
sleep 0.4
type :
snap
keys Escape
snap
type q
wait
## :e
$ seq 1 100 > f
$ seq 200 300 > g
run bb less f
sleep 0.4
type :e
snap
type :e g
keys Enter
snap
type q
wait
## E examine
$ seq 1 100 > f
$ seq 200 300 > g
run bb less f
sleep 0.4
type E
type g
keys Enter
snap
type E
snap
type q
wait
## E not readable
$ seq 1 100 > f
run bb less f
sleep 0.4
type E
type nofile
keys Enter
snap
type q
wait
## E empty
$ seq 1 100 > f
run bb less f
sleep 0.4
type E
keys Enter
snap
type q
wait
## E escape
$ seq 1 100 > f
run bb less f
sleep 0.4
type E
type ab
keys Escape
snap
keys Enter
snap
type q
wait
## E backspace
$ seq 1 100 > f
$ seq 200 300 > g
run bb less f
sleep 0.4
type E
type gx
keys BSpace
keys Enter
snap
type q
wait
## E then n
$ seq 1 100 > f
$ seq 200 300 > g
run bb less f
sleep 0.4
type E
type g
keys Enter
type :n
snap
type :p
snap
type q
wait
## E then multiple
$ seq 1 100 > f
$ seq 200 300 > g
$ seq 1 9 > h
run bb less f h
sleep 0.4
type E
type g
keys Enter
snap
type :n
snap
type q
wait
## E from stdin
$ seq 200 300 > g
run seq 1 50 | bb less
sleep 0.4
type E
type g
keys Enter
snap
type :f
snap
type q
wait
## : invalid
$ seq 1 100 > f
run bb less f
sleep 0.4
type :
type z
snap
type q
wait
## : prompt escape key
$ seq 1 100 > f
run bb less f
sleep 0.4
type :
keys Escape
snap
type q
wait
## s save
$ seq 1 100 > f
run bb less f
sleep 0.4
type s
type out.log
keys Enter
snap
type q
wait
## s save empty name
$ seq 1 100 > f
run bb less f
sleep 0.4
type s
keys Enter
snap
type q
wait
## s save bad
$ seq 1 100 > f
run bb less f
sleep 0.4
type s
type nodir/x
keys Enter
snap
type q
wait
## s save stdin
run seq 1 50 | bb less
sleep 0.4
type s
type out.log
keys Enter
snap
type q
wait
## s save no final newline
$ printf 'a\nb' > f
run bb less f
sleep 0.4
type s
type o
keys Enter
snap
type q
wait
## stdin pipe
run seq 1 100 | bb less
sleep 0.4
snap
type  
snap
type G
snap
type q
wait
## stdin pipe short
run seq 1 5 | bb less
sleep 0.4
snap
type q
wait
## stdin redirect
$ seq 1 100 > f
run bb less < f
sleep 0.4
snap
type G
snap
type q
wait
## stdin dash
run seq 1 50 | bb less -
sleep 0.4
snap
type q
wait
## stdin empty
run true | bb less
sleep 0.4
snap
type q
wait
## stdin slow
run (seq 1 10; sleep 1; seq 11 40) | bb less
sleep 0.4
snap
sleep 1.5
snap
type q
wait
## stdin slow end
run (seq 1 30; sleep 1; seq 31 60) | bb less
sleep 0.4
type G
snap
sleep 1.5
snap
type G
snap
type q
wait
## stdin slow partial line
run (printf "abc"; sleep 1; printf "def\nxyz\n") | bb less
sleep 0.4
snap
sleep 1.5
snap
type q
wait
## stdin big
run seq 1 50000 | bb less
sleep 0.4
snap
type G
snap
type g
snap
type q
wait
## stdin growing file
$ seq 1 30 > f
run bb less f
sleep 0.4
type G
snap
sleep 0.2
snap
type q
wait
## file growing
$ seq 1 30 > f
run bb less f
sleep 0.4
type G
snap
sleep 0.2
type  
snap
type q
wait
## file with 20000 lines G
$ seq 1 20000 > f
run bb less f
sleep 0.4
type G
snap
type g
snap
type q
wait
## multiple files
$ seq 1 100 > f
$ seq 1 5 > g
run bb less f g
sleep 0.4
snap
type :n
snap
type :n
snap
type q
wait
## multiple files one missing
$ seq 1 100 > f
run bb less f nofile
sleep 0.4
snap
type :n
snap
type q
wait
## first file missing
$ seq 1 100 > f
run bb less nofile f; echo rc=$?
sleep 0.4
wait
## directory
$ mkdir d
run bb less d
sleep 0.4
snap
type q
wait
## directory as second
$ seq 1 100 > f
$ mkdir d
run bb less f d
sleep 0.4
type :n
snap
type :p
snap
type q
wait
## unreadable
$ seq 1 100 > f; chmod 000 f
run bb less f; echo rc=$?; chmod 644 f
sleep 0.4
wait
## no args tty stdin
run bb less; echo rc=$?
sleep 0.4
wait
## stdout not tty
$ seq 1 5 > f
run bb less f | cat; echo rc=$?
sleep 0.4
wait
## stdout not tty stdin
run seq 1 5 | bb less | cat; echo rc=$?
sleep 0.4
wait
## stdout not tty missing
run bb less nofile | cat; echo rc=$?
sleep 0.4
wait
## stdout redirect
$ seq 1 5 > f
run bb less f > o; echo rc=$?; cat o
sleep 0.4
wait
## size 30x8 [size=30x8]
$ seq 1 100 > f
run bb less f
sleep 0.4
snap
type  
snap
type G
snap
type q
wait
## size 20x24 [size=20x24]
$ seq 1 100 > f
run bb less f
sleep 0.4
snap
type  
snap
type q
wait
## size 19x24 cat [size=19x24]
$ seq 1 100 > f
run bb less f
sleep 0.4
snap
wait
## size 80x3 [size=80x3]
$ seq 1 100 > f
run bb less f
sleep 0.4
snap
type j
snap
type q
wait
## size 80x2 cat [size=80x2]
$ seq 1 100 > f
run bb less f
sleep 0.4
snap
wait
## size 120x40 [size=120x40]
$ seq 1 100 > f
run bb less f
sleep 0.4
snap
type  
snap
type q
wait
## size narrow wrap [size=20x10]
$ python3 -c "print('x'*200); print('y'*80); print('z'*79); print('w'*160); print('end')" > f
run bb less f
sleep 0.4
snap
type G
snap
type q
wait
## size narrow -N [size=20x10]
$ python3 -c "print('x'*200); print('y'*80); print('z'*79); print('w'*160); print('end')" > f
run bb less -N f
sleep 0.4
snap
type q
wait
## size 200x50 [size=200x50]
$ seq 1 100 > f
run bb less f
sleep 0.4
snap
type q
wait
## less dies of TERM while waiting for a key and restores the terminal
$ seq 1 100 > f
run { bb less f; } 2>/dev/null; r=$?; stty -a | grep -ow -e icanon -e -icanon -e echo -e -echo -e isig -e -isig -e icrnl -e -icrnl -e ixon -e -ixon | tr '\n' ' '; echo "rc=$r"
sleep 0.4
snap
signal TERM less
wait
snap
## less dies of HUP after a search and restores the terminal
$ seq 1 100 > f
run { bb less f; } 2>/dev/null; r=$?; stty -a | grep -ow -e icanon -e -icanon -e echo -e -echo -e isig -e -isig -e icrnl -e -icrnl -e ixon -e -ixon | tr '\n' ' '; echo "rc=$r"
sleep 0.4
type /50
keys Enter
snap
signal HUP less
wait
snap
## less ctrl-c is SIGINT: the terminal is restored
$ seq 1 100 > f
run bb less f; r=$?; stty -a | grep -ow -e icanon -e -icanon -e echo -e -echo -e isig -e -isig | tr '\n' ' '; echo "rc=$r"
sleep 0.4
keys C-c
wait
snap
## less ctrl-backslash is SIGQUIT
$ seq 1 100 > f
run { bb less f; } 2>/dev/null; r=$?; stty -a | grep -ow -e icanon -e -icanon -e echo -e -echo -e isig -e -isig | tr '\n' ' '; echo "rc=$r"
sleep 0.4
keys 'C-\'
wait
snap
## less PROF is not caught: it dies and leaves the terminal raw
$ seq 1 100 > f
run { bb less f; } 2>/dev/null; r=$?; stty -a | grep -ow -e icanon -e -icanon -e echo -e -echo | tr '\n' ' '; echo "rc=$r"; stty sane
sleep 0.4
signal PROF less
wait
snap
## less redraws when the window is resized
$ seq 1 100 | sed 's/$/ abcdefghijklmnopqrstuvwxyz abcdefghijklmnopqrstuvwxyz abcdefghij/' > f
run bb less f
sleep 0.4
snap
resize 50x15
sleep 0.4
snap
resize 80x24
sleep 0.4
snap
type q
wait
## less resized while reading a pipe
run seq 1 30 | bb less
sleep 0.4
resize 60x10
sleep 0.4
snap
type G
snap
type q
wait
