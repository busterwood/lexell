## sed s basic
echo hello world | bb sed 's/world/there/'
## sed s global
echo aaa bbb aaa | bb sed 's/a/X/g'
## sed s nth
echo aaa | bb sed 's/a/X/2'
## sed s nth and g
echo aaaa | bb sed 's/a/X/2g'
## sed s ampersand
echo hello | bb sed 's/l*/[&]/g'
## sed s escaped ampersand
echo hello | bb sed 's/hello/a\&b/'
## sed s backrefs
echo 'abc def' | bb sed 's/\(abc\) \(def\)/\2 \1/'
## sed s ERE
echo 'abc def' | bb sed -r 's/(abc) (def)/\2 \1/'
## sed s -E
echo 'abc def' | bb sed -E 's/(abc) (def)/\2 \1/'
## sed s --regexp-extended
echo 'aab' | bb sed --regexp-extended 's/a+/X/'
## sed s other delimiter
echo /usr/bin | bb sed 's|/usr|/opt|'
## sed s escaped delimiter
echo a+b | bb sed 's+a\+b+X+'
## sed s I flag
echo HeLLo | bb sed 's/hello/X/I'
## sed s i flag
echo HeLLo | bb sed 's/hello/X/i'
## sed s p flag
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n 's/o/0/p'
## sed s w flag
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n 's/o/0/w out.txt'; cat out.txt
## sed s w /dev/stdout
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n 's/o/0/w /dev/stdout'
## sed s newline in replacement
echo 'a b' | bb sed 's/ /\n/'
## sed s newline escaped real
echo 'a b' | bb sed 's/ /\
/'
## sed s tab in replacement
echo 'a b' | bb sed 's/ /\t/' | od -c | head -2
## sed s empty regex reuses last
echo foo bar | bb sed '/foo/s//X/'
## sed s empty regex nothing before
echo foo | bb sed 's//X/'; echo rc=$?
## sed s empty match cccd
echo cccd | bb sed 's/c*/R/g'
## sed s empty match abc
echo abc | bb sed 's/x*/-/g'
## sed s anchors ^
echo aaa | bb sed 's/^a/X/g'
## sed s anchor $
echo aaa | bb sed 's/a$/X/g'
## sed s bad option
echo a | bb sed 's/a/b/z'; echo rc=$?
## sed s unterminated
echo a | bb sed 's/a/b'; echo rc=$?
## sed s unmatched paren
echo a | bb sed 's/\(a/b/'; echo rc=$?
## sed s bracket delimiter
echo 'a/b' | bb sed 's/[/]/X/'
## sed s multiple flags
echo aAa | bb sed -n 's/a/X/gip'
## sed s ; after
echo abc | bb sed 's/a/1/;s/b/2/'
## sed s } after
echo abc | bb sed -n '/a/{s/a/1/p}'
## sed s # comment
echo abc | bb sed 's/a/1/ # comment'
## sed s special repl chars
echo abc | bb sed 's/b/\//'
## sed s dot star
echo abcabc | bb sed 's/.*c/X/'
## sed s bracket class
echo 'a1b2' | bb sed 's/[[:digit:]]/#/g'
## sed s backref 0
echo abc | bb sed 's/b/[\0]/'
## sed s unused group
echo ab | bb sed -r 's/(x)?b/[\1]/'
## sed print
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed p
## sed -n print
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n p
## sed -n line number print
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '3p'
## sed line range
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '2,4p'
## sed last line
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '$p'
## sed range to last
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '3,$p'
## sed regex addr
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '/t/p'
## sed regex range
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '/two/,/four/p'
## sed regex to line
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '/two/,4p'
## sed line to regex
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '2,/f/p'
## sed range end before begin
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '4,2p'
## sed +N range
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '2,+1p'
## sed regex +N
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '/two/,+2p'
## sed +N without digits
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '2,+p'; echo rc=$?
## sed custom regex delimiter
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '\,t,p'
## sed invert
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '2!p'
## sed invert range
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '2,4!p'
## sed invert space
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '2 ! p'
## sed missing command
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '2'; echo rc=$?
## sed no address after comma
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '2,p'; echo rc=$?
## sed unknown command
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed 'k'; echo rc=$?
## sed delete
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed 2d
## sed delete range
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed '2,3d'
## sed delete regex
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed '/o/d'
## sed D no newline acts like d
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed '2D'
## sed N D
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed '$!N;P;D'
## sed N join
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed 'N;s/\n/+/'
## sed N on last line prints
printf 'a\nb\nc\n' | bb sed 'N;s/\n/+/'
## sed N with -n last
printf 'a\nb\nc\n' | bb sed -n 'N;p'
## sed P
printf 'a\nb\n' | bb sed 'N;P;d'
## sed P without newline
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n 'P'
## sed = line numbers
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '$='
## sed = all
printf 'a\nb\n' | bb sed =
## sed n
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n 'n;p'
## sed n autoprint
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed 'n;d'
## sed n last line
printf 'a\nb\nc\n' | bb sed 'n;n;s/./X/'
## sed q
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed 3q
## sed q exit code arg ignored
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed 2q; echo rc=$?
## sed q with append
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -e '2a added' -e 2q
## sed a text
printf 'a\nb\n' | bb sed '1a hello'
## sed a one-liner leading ws
printf 'a\nb\n' | bb sed '1a    hello'
## sed a backslash newline
printf 'a\nb\n' | bb sed '1a\
hello'
## sed a backslash text
printf 'a\nb\n' | bb sed '1a\  hello'
## sed a multi-line
printf 'a\nb\n' | bb sed '1a\
line1\
line2'
## sed a with -e pieces
printf 'a\nb\n' | bb sed -e '1a\' -e 'hello'
## sed a escapes
printf 'a\n' | bb sed 'a x\ty'
## sed a with range is an error
printf 'a\nb\n' | bb sed '1,2a x'; echo rc=$?
## sed i text
printf 'a\nb\n' | bb sed '2i hello'
## sed i with range is an error
printf 'a\nb\n' | bb sed '1,2i x'; echo rc=$?
## sed i multiple
printf 'a\nb\n' | bb sed 'i X'
## sed c text
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed '2c changed'
## sed c range
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed '2,4c changed'
## sed c regex range
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed '/two/,/four/c changed'
## sed c invert
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed '2!c X'
## sed c last line
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed '$c END'
## sed r file
printf 'X\nY\n' > rf; printf 'a\nb\n' | bb sed '1r rf'
## sed r missing file
printf 'a\nb\n' | bb sed '1r /nonexistent/file'; echo rc=$?
## sed r then a order
echo R > rf; printf 'a\nb\n' | bb sed -e '1r rf' -e '1a A'
## sed r empty name
printf 'a\n' | bb sed 'r'; echo rc=$?
## sed r with range is an error
printf 'a\n' | bb sed '1,2r x'; echo rc=$?
## sed w file
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '2,3w wf'; cat wf
## sed w same file twice
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n -e '1w wf' -e '3w wf'; cat wf
## sed w /dev/stdout
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed 'w /dev/stdout'
## sed w /dev/stderr
printf 'a\n' | bb sed -n 'w /dev/stderr' 2>&1
## sed w no newline at EOF
printf 'a\nb' | bb sed -n 'w wf'; od -c wf | head -2
## sed w unwritable
printf 'a\n' | bb sed 'w /nonexistent/x'; echo rc=$?
## sed y
echo hello | bb sed 'y/el/ip/'
## sed y delimiter
echo a/b | bb sed 'y,/,|,'
## sed y newline
printf 'a\nb\n' | bb sed 'N;y/\n/ /'
## sed y unequal
echo hello | bb sed 'y/abc/de/'; echo rc=$?
## sed y escaped delimiter
echo 'a/b' | bb sed 'y/\//X/'
## sed y escaped backslash
echo 'a\b' | bb sed 'y/\\/X/'
## sed y repeated source
echo aaa | bb sed 'y/aa/bc/'
## sed g h G H x
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n 'H;${x;s/\n/,/g;p}'
## sed tac
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '1!G;h;$p'
## sed g
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed '1h;2g'
## sed G double space
printf 'a\nb\n' | bb sed G
## sed x
printf 'a\nb\n' | bb sed x
## sed x empty hold at end
printf 'a\nb' | bb sed x | od -c | head -3
## sed b label
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '/t/b skip;p;:skip'
## sed b end
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed '/t/b;s/$/!/'
## sed t loop
echo aaaa | bb sed ':a;s/a/b/;ta'
## sed t reset
printf 'aa\nbb\n' | bb sed 's/a/x/;t;s/$/ no/'
## sed T
printf 'aa\nbb\n' | bb sed 's/a/x/;T;s/$/ yes/'
## sed label with spaces
echo aaa | bb sed ': a ;s/a/b/;t a'
## sed label missing
echo a | bb sed 'b nolabel'; echo rc=$?
## sed label in separate -e
echo aaa | bb sed -e ':a' -e 's/a/b/;ta'
## sed block
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '2,3{p;p}'
## sed nested blocks
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '2,4{/t/{p}}'
## sed block invert
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '2,3!{p}'
## sed unterminated block
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '2{p'; echo rc=$?
## sed block with semicolons
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '/o/{s/o/0/;p}'
## sed -e multiple
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -e 's/o/0/' -e 's/e/3/'
## sed -e newline-separated
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -e 's/o/0/
s/e/3/'
## sed --expression
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed --expression='s/o/0/'
## sed -f file
printf 's/o/0/\n/e/p\n' > sc; printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n -f sc
## sed --file
printf 's/o/0/\n' > sc; printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed --file sc
## sed -f with comments
printf '# comment\n  s/o/0/ \n\n#another\n' > sc; printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -f sc
## sed -f missing
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -f /nonexistent/f; echo rc=$?
## sed #n first line
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed '#n
2p'
## sed #n -e
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -e '#n' -e '2p'
## sed #nx not quiet
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed '#nx
2p'
## sed -n -n
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n -n 2p
## sed --quiet
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed --quiet 2p
## sed --silent
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed --silent 2p
## sed -ne
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -ne 2p
## sed --version
bb sed --version
## sed no args
bb sed 2>&1 | head -3; echo rc=$?
## sed missing input file
bb sed p /nonexistent/file; echo rc=$?
## sed mixed files
echo a > f1; bb sed p f1 /nonexistent f1; echo rc=$?
## sed two files
echo a > f1; echo b > f2; bb sed 's/$/!/' f1 f2
## sed two files line numbers
printf 'a\nb\n' > f1; printf 'c\nd\n' > f2; bb sed -n '$=' f1 f2
## sed dash is stdin
echo a | bb sed 's/a/b/' -
## sed file then stdin
echo f > f1; echo s | bb sed p f1 -
## sed no trailing newline
printf 'a\nb' | bb sed 's/b/c/' | od -c | head -3
## sed no trailing newline p
printf 'a\nb' | bb sed p | od -c | head -3
## sed no trailing newline a
printf 'a' | bb sed 'a X' | od -c | head -3
## sed no trailing newline i
printf 'a' | bb sed 'i X' | od -c | head -3
## sed no trailing newline two files
printf 'a' > f1; printf 'b\n' > f2; bb sed p f1 f2 | od -c | head -3
## sed no trailing newline G
printf 'a' | bb sed G | od -c | head -3
## sed no trailing newline N
printf 'a\nb' | bb sed N | od -c | head -3
## sed no trailing newline n
printf 'a\nb' | bb sed n | od -c | head -3
## sed no trailing newline $!d
printf 'a\nb' | bb sed '$!d' | od -c | head -3
## sed no trailing newline =
printf 'a\nb' | bb sed = | od -c | head -3
## sed no trailing newline x
printf 'a\nb' | bb sed x | od -c | head -3
## sed no trailing newline r
echo R > rf; printf 'a' | bb sed 'r rf' | od -c | head -3
## sed NUL line
printf 'a\0b\n' | bb sed 's/a/X/' | od -c | head -3
## sed NUL separated
printf 'a\0b\0' | bb sed 's/./X/' | od -c | head -3
## sed NUL terminated last
printf 'ab\0' | bb sed 's/b/X/' | od -c | head -3
## sed empty input
printf '' | bb sed p; echo rc=$?
## sed empty input a
printf '' | bb sed 'a x'; echo rc=$?
## sed empty lines
printf '\n\n' | bb sed 's/^$/E/'
## sed blank regex line
printf 'a\n\nb\n' | bb sed '/^$/d'
## sed -i basic
printf 'a\nb\n' > f; bb sed -i 's/a/X/' f; cat f
## sed -i backup
printf 'a\nb\n' > f; bb sed -i.bak 's/a/X/' f; cat f f.bak
## sed -i backup long opt
printf 'a\n' > f; bb sed --in-place=.orig 's/a/X/' f; cat f f.orig
## sed -i multiple files
printf 'a\n' > f1; printf 'a\n' > f2; bb sed -i 's/a/X/' f1 f2; cat f1 f2
## sed -i line numbers restart
printf 'a\nb\n' > f1; printf 'c\nd\n' > f2; bb sed -i '1s/^/>/' f1 f2; cat f1 f2
## sed -i last line per file
printf 'a\nb\n' > f1; printf 'c\nd\n' > f2; bb sed -i '$s/$/!/' f1 f2; cat f1 f2
## sed -i range per file
printf 'a\nb\nc\n' > f1; printf 'a\nb\nc\n' > f2; bb sed -i '2,3d' f1 f2; cat f1 f2
## sed -i +N per file
printf 'a\nb\nc\n' > f1; printf 'a\nb\nc\n' > f2; bb sed -i '1,+1d' f1 f2; cat f1 f2
## sed -i missing file
printf 'a\n' > f; bb sed -i 's/a/X/' nonexist f; echo rc=$?; cat f
## sed -i no files
bb sed -i p; echo rc=$?
## sed -i keeps mode
printf 'a\n' > f; chmod 751 f; bb sed -i 's/a/X/' f; stat -c %a f
## sed -i -n with p
printf 'a\nb\n' > f; bb sed -n -i 2p f; cat f
## sed -i w stdout
printf 'a\nb\n' > f; bb sed -i 'w /dev/stdout' f; echo ---; cat f
## sed -i = goes into file
printf 'a\n' > f; bb sed -i = f; cat f
## sed -i no trailing newline
printf 'a\nb' > f; bb sed -i 's/b/c/' f; od -c f | head -2
## sed -i no trailing newline two files
printf 'a' > f1; printf 'b' > f2; bb sed -i 's/$/!/' f1 f2; od -c f1 f2 | head -4
## sed -ri
printf 'ab\n' > f; bb sed -ri 's/(a)(b)/\2\1/' f; cat f
## sed -i -e
printf 'ab\n' > f; bb sed -i -e 's/a/X/' -e 's/b/Y/' f; cat f
## sed -i then stdout untouched
printf 'ab\n' > f; bb sed -i 's/a/X/' f | od -c | head -2
## sed -i i insert
printf 'a\n' > f; bb sed -i '1i top' f; cat f
## sed -i directory
mkdir d; bb sed -i p d 2>/dev/null; echo rc=$?; ls
## sed -i then q
printf 'a\nb\nc\n' > f; bb sed -i 2q f; cat f
## sed multiline hold
printf 'a\nb\nc\n' | bb sed -n 'H;${x;s/\n/ /g;s/^ //;p}'
## sed join lines backslash
printf 'a\\\nb\n' | bb sed -e ':a' -e '/\\$/N; s/\\\n//; ta'
## sed regex special [
echo 'a[b' | bb sed 's/\[/X/'
## sed bracket ]
echo 'a]b' | bb sed 's/[]]/X/'
## sed bracket ^]
echo 'a]b' | bb sed 's/[^]]/X/g'
## sed regex plus ERE
echo aaa | bb sed -r 's/a+/X/'
## sed regex alternation
echo 'cat dog' | bb sed -r 's/cat|dog/pet/g'
## sed regex interval
echo aaaa | bb sed -r 's/a{2}/X/'
## sed regex interval BRE
echo aaaa | bb sed 's/a\{2\}/X/'
## sed word boundary
echo 'foo bar' | bb sed 's/\bbar/X/'
## sed backref in regex
echo abab | bb sed -r 's/(ab)\1/X/'
## sed \n in regex
printf 'a\nb\n' | bb sed 'N;s/a\nb/X/'
## sed \t in regex
printf 'a\tb\n' | bb sed 's/\t/T/'
## sed char class in addr
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '/^[tf]/p'
## sed addr whitespace
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n ' 2 , 3 p'
## sed ; separated
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '1p;3p'
## sed command spaces
printf 'one\ntwo\nthree\nfour\nfive\n' | bb sed -n '1p ; 3p'
## sed first matching range restarts
printf 'a\nb\na\nb\n' | bb sed -n '/a/,/b/p'
## sed range end same line
printf 'a\nb\nc\n' | bb sed -n '/a/,/a/p'
## sed range numeric end smaller
printf 'a\nb\nc\nd\n' | bb sed -n '/b/,1p'
## sed range with $
printf 'a\nb\nc\n' | bb sed -n '/b/,$p'
## sed $ in middle regex
printf 'a\nb\nc\n' | bb sed -n '$!p'
## sed 0~step unsupported
printf 'a\nb\n' | bb sed -n '0~2p'; echo rc=$?
## sed unknown option
echo a | bb sed --bogus p; echo rc=$?
## sed -s unsupported
echo a | bb sed -s p; echo rc=$?
## sed l unsupported
echo a | bb sed -n l; echo rc=$?
## sed prev regex via address
printf 'foo\nbar\n' | bb sed -n '/foo/{s//X/p}'
## sed prev regex after s
printf 'foo bar\n' | bb sed -e 's/o/0/' -e 's//1/'
## sed subst with newline N
printf 'a\nb\n' | bb sed 'N;s/^/>/mg'; echo rc=$?
## sed long line
head -c 200000 /dev/zero | tr '\0' a | bb sed 's/a/b/g' | md5sum
## sed many lines
seq 1 20000 | bb sed -n '/9999/p;$p'
## sed s on every of many lines
seq 1 5000 | bb sed 's/1/one/g' | md5sum
## sed stdout closed pipe
seq 1 100000 | bb sed p | head -2
## sed a text then i
printf 'a\n' | bb sed -e 'a A' -e 'i I'
## sed multiple a
printf 'a\n' | bb sed -e 'a A1' -e 'a A2'
## sed a and n
printf 'a\nb\n' | bb sed -e '1a A' -e '1n'
## sed a and N
printf 'a\nb\n' | bb sed -e '1a A' -e '1N'
## sed a and d
printf 'a\nb\n' | bb sed -e '1a A' -e '1d'
## sed a then c
printf 'a\nb\n' | bb sed -e '1a A' -e '1c C'
## sed D restarts
printf 'a\nb\nc\n' | bb sed -n 'N;N;D;p'; echo rc=$?
## sed D with N loop
printf '1\n2\n3\n4\n' | bb sed '$!N;$!D'
## sed y with s
echo Hello | bb sed 'y/Hh/hH/;s/ello/ELLO/'
## sed closing brace alone
printf 'a\n' | bb sed '}'; echo rc=$?
## sed empty script
printf 'a\n' | bb sed ''; echo rc=$?
## sed only comment script
printf 'a\n' | bb sed '# nothing'; echo rc=$?
## sed script ends with backslash
printf 'a\n' | bb sed 's/a/b/\'; echo rc=$?
## sed {} empty block
printf 'a\n' | bb sed '{}'; echo rc=$?
## sed s with & and backslash n
echo ab | bb sed 's/a/&\n&/'
## sed s replacement uses delimiter &
echo 789 | bb sed 's&8&\&&'
## sed s digit delimiter
echo 789 | bb sed 's1\(8\)1\1\11'
## sed regex addr special delim
printf 'a/b\nc\n' | bb sed -n '\|a/b|p'
## sed regex addr unterminated
printf 'a\n' | bb sed -n '/a'; echo rc=$?
## sed s unterminated repl
printf 'a\n' | bb sed 's/a/b\/'; echo rc=$?
## sed s with w and p
printf 'a\nb\n' > f; bb sed -n 's/a/X/pw o.txt' f; cat o.txt
## sed s w without name
echo a | bb sed 's/a/b/w'; echo rc=$?
## sed output error
echo a | bb sed p > /dev/full; echo rc=$?
