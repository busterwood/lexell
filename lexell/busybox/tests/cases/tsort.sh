## tsort stdin
printf 'a b\nb c\n' | bb tsort
## tsort file
printf 'a b\nb c\n' > f; bb tsort f; bb tsort - < f
## tsort -- no
printf 'a b\n' > f; bb tsort f f; echo "rc=$?"
## tsort chain on one line
printf 'a b b c c d\n' | bb tsort
## tsort words spread over lines
printf 'a\nb\nb\nc\n' | bb tsort
## tsort diamond
printf 'a b\na c\nb d\nc d\n' | bb tsort
## tsort order of independent nodes
printf 'z a\nm b\nx y\n' | bb tsort
## tsort self loop ignored
printf 'a a\na b\n' | bb tsort
## tsort cycle
printf 'a b\nb a\n'  | bb tsort; echo "rc=$?"
## tsort cycle plus others
printf 'a b\nb c\nc a\nd a\n' | bb tsort; echo "rc=$?"
## tsort two cycles
printf 'a b\nb a\nc d\nd c\n' | bb tsort; echo "rc=$?"
## tsort odd input
printf 'a b c\n' | bb tsort; echo "rc=$?"
## tsort empty input
: > f; bb tsort f; echo "rc=$?"
## tsort blank input
printf '\n  \n\t\n' | bb tsort; echo "rc=$?"
## tsort tabs and spaces
printf 'a\tb   c\t\td\n' | bb tsort
## tsort duplicate edges
printf 'a b\na b\nb c\nb c\n' | bb tsort
## tsort no final newline
printf 'a b\nb c' | bb tsort
## tsort long names
n=$(printf '%0300d' 1); printf '%s b\nb %sx\n' $n $n | bb tsort | cut -c1-5
## tsort byte order of names
printf 'b a\nB A\n' | bb tsort
## tsort missing file
bb tsort nofile; echo "rc=$?"
## tsort directory
mkdir d; bb tsort d; echo "rc=$?"
## tsort bad option
bb tsort -x; echo "rc=$?"
## tsort --help
bb tsort --help; echo "rc=$?"
## tsort NUL in line ends processing of that line
printf 'a b\000 c d\ne f\n' | bb tsort
## tsort large chain
seq 1 3000 | awk 'NR>1{print p, $1} {p=$1}' | bb tsort | md5sum
## tsort large with cycle
seq 1 2000 | awk 'NR>1{print p, $1} {p=$1} END{print $1, 1}' | bb tsort 2>&1 | tail -2
## tsort to /dev/full
printf 'a b\n' | bb tsort > /dev/full; echo "rc=$?"
## tsort HP-UX style comment text is just words
printf 'x y\n' | bb tsort
