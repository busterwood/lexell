## expand default tab stops
printf 'a\tb\tc\n\tx\n12345678\ty\n' > f; bb expand f | od -c
## expand -t N
printf 'a\tb\tc\n' > f; bb expand -t 4 f | od -c; bb expand -t4 f | od -c; bb expand -t 1 f | od -c; bb expand --tabs=3 f | od -c; bb expand --tabs 5 f | od -c
## expand -i initial only
printf '\t\ta\tb\n  \tx\ty\n' > f; bb expand -i f | od -c; bb expand --initial f | od -c; bb expand -i -t 2 f | od -c
## expand stdin
printf 'a\tb\n' | bb expand | od -c; printf 'a\tb\n' | bb expand - | od -c
## expand utf8 width
printf '\303\251\tx\n\342\202\254\342\202\254\ty\n' > f; bb expand f | od -c
## expand invalid utf8 width
printf '\200\200\t|\n\303\t|\n' > f; bb expand f | od -c
## expand no final newline
printf 'a\tb' | bb expand | od -c
## expand empty and blank
: > f; bb expand f; printf '\n\n' | bb expand | od -c
## expand multiple files
printf 'a\tb\n' > a; printf 'c\td\n' > b; bb expand a b | od -c
## expand missing file
printf 'a\tb\n' > a; bb expand nofile a | od -c; echo "rc=$?"
## expand directory
mkdir d; bb expand d; echo "rc=$?"
## expand bad tab size
bb expand -t 0 </dev/null; echo "rc=$?"; bb expand -t x </dev/null; echo "rc=$?"; bb expand -t -3 </dev/null; echo "rc=$?"; bb expand -t 4294967296 </dev/null; echo "rc=$?"
## expand huge tab size
printf 'a\tb\n' | bb expand -t 4294967295 | wc -c
## expand bad option
bb expand -x; echo "rc=$?"
## expand --help
bb expand --help; echo "rc=$?"
## expand mixed tabs spaces
printf '  \t  \tx\n' | bb expand | od -c
## expand control chars count as one column
printf '\001\tx\n\r\ty\n\b\tz\n' | bb expand | od -c
## expand NUL splits chunk
printf 'a\tb\000c\td\n' | bb expand | od -c
## expand long line
printf 'x\t%0100000d\n' 1 | bb expand | wc -c
## expand to /dev/full
printf 'a\tb\n' | bb expand > /dev/full; echo "rc=$?"
## expand -- operand
printf 'a\tb\n' > ./-i; bb expand -- -i | od -c
## expand tab size 3 widths
printf '\t\t|\na\tb\n' | bb expand -t 3 | od -c
## unexpand default only leading
printf '        a        b\n' > f; bb unexpand f | od -c
## unexpand -a all
printf '        a        b        c\n' > f; bb unexpand -a f | od -c; bb unexpand --all f | od -c
## unexpand -t implies -a
printf '    a    b    c\n' > f; bb unexpand -t 4 f | od -c; bb unexpand -t4 f | od -c; bb unexpand --tabs=4 f | od -c
## unexpand -f first only
printf '    a    b\n' > f; bb unexpand -f -t 4 f | od -c; bb unexpand --first-only -t 4 f | od -c; bb unexpand -a -f f | od -c
## unexpand partial tab
printf '   a\n  b  c   d\n' > f; bb unexpand f | od -c; bb unexpand -a f | od -c
## unexpand existing tabs and spaces
printf ' \t  \tx\n  \t        y\n' > f; bb unexpand f | od -c; bb unexpand -a f | od -c
## unexpand single spaces not converted
printf 'a b c d e f g h i\n' > f; bb unexpand -a f | od -c
## unexpand spaces before tab stop boundary
printf 'ab      c\nabcdefg h\nabcdefgh        i\n' > f; bb unexpand -a f | od -c
## unexpand stdin
printf '        x\n' | bb unexpand | od -c; printf '        x\n' | bb unexpand - | od -c
## unexpand utf8
printf '\303\251       x\n\303\251\303\251      y\n' > f; bb unexpand -a f | od -c
## unexpand no final newline
printf '        x' | bb unexpand | od -c; printf 'x        ' | bb unexpand -a | od -c
## unexpand trailing spaces
printf 'a       \nb         \n' > f; bb unexpand -a f | od -c
## unexpand blank lines
printf '\n        \n\n' | bb unexpand | od -c
## unexpand bad tab size
bb unexpand -t 0 </dev/null; echo "rc=$?"; bb unexpand -t x </dev/null; echo "rc=$?"
## unexpand missing file
printf '        x\n' > a; bb unexpand nofile a | od -c; echo "rc=$?"
## unexpand --help
bb unexpand --help; echo "rc=$?"
## unexpand tab size 3
printf '         x   y\n' | bb unexpand -a -t 3 | od -c
## unexpand tab size 1
printf '   x  y\n' | bb unexpand -a -t 1 | od -c
## unexpand long line
printf '%0100000d        x\n' 1 | bb unexpand -a | wc -c
