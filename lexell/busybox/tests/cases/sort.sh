## sort plain
printf 'b\na\nc\nB\nA\n10\n9\n\n' > f; bb sort f
## sort stdin
printf 'b\na\nc\n' | bb sort; printf 'b\na\nc\n' | bb sort -
## sort -r
printf 'b\na\nc\n' > f; bb sort -r f
## sort -n numeric
printf '10\n9\n100\n-5\n3.5\n3.25\nabc\n\n+7\n 8\n' > f; bb sort -n f
## sort -n reverse
printf '10\n9\n100\n-5\n' > f; bb sort -nr f
## sort -n with equal values falls back to text
printf '1\n01\n001\n1.0\n' > f; bb sort -n f; bb sort -ns f; bb sort -nr f
## sort -g general numeric
printf '1e3\n5\n-1e2\nnan\ninf\n-inf\nabc\n0x10\n.5\n\n3 apples\n' > f; bb sort -g f
## sort -g reverse
printf '1e3\n5\n-1e2\n' > f; bb sort -gr f
## sort -h human numeric
printf '1K\n1M\n1G\n500\n2k\n1.5K\n1T\n3m\n' > f; bb sort -h f; bb sort -hr f
## sort -M months
printf 'Mar\nJan\nfeb\nDEC\nxyz\n January\nMay\n\n' > f; bb sort -M f
## sort -V version
printf 'a10\na2\na1\nb1\na1.5\na1.10\n1.0.0\n1.0.10\n1.0.9\n' > f; bb sort -V f
## sort -u unique
printf 'b\na\nb\na\nc\n' > f; bb sort -u f
## sort -u with keys drops key dups
printf 'a 1\na 2\nb 1\nb 1\n' > f; bb sort -u -k1,1 f; bb sort -u -k2 f
## sort -u -n
printf '1\n01\n2\n02\n' > f; bb sort -un f
## sort -u -r
printf 'b\na\nb\nc\n' > f; bb sort -ur f
## sort -s stable
printf 'b 1\na 2\nb 0\na 1\n' > f; bb sort -s -k1,1 f; bb sort -k1,1 f
## sort -s -r
printf 'b 1\na 2\nb 0\na 1\n' > f; bb sort -s -r -k1,1 f; bb sort -sr f
## sort -s -u
printf 'b 1\na 2\nb 0\na 1\n' > f; bb sort -su -k1,1 f
## sort -f fold case
printf 'b\nA\na\nB\n' > f; bb sort -f f; bb sort -fu f
## sort -d dictionary
printf 'a-b\nab\na b\na_c\nA\n' > f; bb sort -d f
## sort -i ignore nonprinting
printf 'a\001b\nab\nac\n' > f; bb sort -i f | od -c
## sort -b ignore leading blanks
printf '  b\na\n   a\n\tc\n' > f; bb sort -b f; bb sort f
## sort -z NUL terminated
printf 'b\000a\000c\000' | bb sort -z | od -c; printf 'b\na\000a\nb\000' | bb sort -z | od -c
## sort -c check
printf 'a\nb\nc\n' > f; bb sort -c f; echo "rc=$?"; printf 'a\nc\nb\n' > f; bb sort -c f; echo "rc=$?"
## sort -c with -u
printf 'a\na\nb\n' > f; bb sort -c f; echo "rc=$?"; bb sort -cu f; echo "rc=$?"; printf 'a\nb\n' > f; bb sort -cu f; echo "rc=$?"
## sort -c with -r and -n
printf '3\n2\n1\n' > f; bb sort -cr f; echo "rc=$?"; bb sort -cn f; echo "rc=$?"
## sort -o output file
printf 'b\na\n' > f; bb sort -o out f; cat out; bb sort f -o f; cat f
## sort -o same as input
printf 'b\na\n' > f; bb sort -o f f; cat f
## sort -o twice is an error
printf 'b\na\n' > f; bb sort -o a -o b f; echo "rc=$?"
## sort -t twice is an error
printf 'b\na\n' > f; bb sort -t: -t, f; echo "rc=$?"
## sort -k field
printf 'a 3\nb 1\nc 2\n' > f; bb sort -k2 f; bb sort -k 2 f; bb sort -k2,2 f; bb sort -k2n f; bb sort -k2nr f
## sort -k start and end fields
printf 'x a 3\nx b 1\ny a 2\ny a 1\n' > f; bb sort -k1,1 -k3,3n f; bb sort -k2,3 f; bb sort -k2,2 -k3,3nr f
## sort multiple -k order matters
printf 'a 2\nb 1\na 1\nb 2\n' > f; bb sort -k1,1 -k2,2n f; bb sort -k2,2n -k1,1 f
## sort -k chars
printf 'abcdef\nxbcdee\nabcdeg\n' > f; bb sort -k1.3 f; bb sort -k1.2,1.4 f; bb sort -k1.3,1.3 f; bb sort -k 1.5,1.6 f
## sort -k with end char
printf 'ab cdef\nab cxyz\naa cdez\n' > f; bb sort -k2.2,2.3 f; bb sort -k2,2.2 f
## sort -k char offset beyond line
printf 'ab\nabc\n\n' > f; bb sort -k1.5 f | od -c; bb sort -k1.9,1.10 f | od -c
## sort -t delimiter
printf 'a:3:x\nb:1:y\nc:2:z\n' > f; bb sort -t: -k2 f; bb sort -t: -k2n f; bb sort -t: -k3,3r f; bb sort -t : -k2,2n f
## sort -t with empty fields
printf 'a::z\nb:2:y\n:1:\n' > f; bb sort -t: -k2 f; bb sort -t: -k3 f; bb sort -t: -k1,1 f
## sort -t trailing delimiter
printf 'a:b:\nc:d:\n' > f; bb sort -t: -k2 f; bb sort -t: -k3 f; bb sort -t: -k2,2 f
## sort -t bad
bb sort -t '' </dev/null; echo "rc=$?"; bb sort -t ab </dev/null; echo "rc=$?"
## sort -k flags b d f i n r M g h V
printf ' b 2\n  a 10\n c 1\n' > f; bb sort -k2b f; bb sort -k1b,1b f; bb sort -k2,2bn f
## sort -k with b after comma strips trailing
printf 'a  :1\na:2\n' > f; bb sort -t: -k1,1b f
## sort -k with reverse only on key
printf 'a 1\nb 2\nc 3\n' > f; bb sort -k2r f; bb sort -k2,2r f; bb sort -r -k2,2 f
## sort -k with n and global r
printf '1 a\n2 b\n10 c\n' > f; bb sort -k1n -r f; bb sort -k1,1n f
## sort -k bad specs
printf 'a\n' > f; bb sort -k0 f; echo "rc=$?"; bb sort -k x f; echo "rc=$?"; bb sort -k1.0 f; echo "rc=$?"; bb sort -k1,x f; echo "rc=$?"; bb sort -k '' f; echo "rc=$?"
## sort -k bad flags
printf 'a\n' > f; bb sort -k1u f; echo "rc=$?"; bb sort -k1,1q f; echo "rc=$?"; bb sort -k1s f; echo "rc=$?"; bb sort -k1: f; echo "rc=$?"
## sort -k comma twice
printf 'a\n' > f; bb sort -k1,2,3 f; echo "rc=$?"
## sort -k huge field
printf 'a\n' > f; bb sort -k2147483647 f; echo "rc=$?"; bb sort -k2147483648 f; echo "rc=$?"
## sort conflicting types
printf 'a\n' > f; bb sort -ng f; echo "rc=$?"; bb sort -nM f; echo "rc=$?"; bb sort -k1ng f; echo "rc=$?"
## sort ignored options
printf 'b\na\n' > f; bb sort -m f; bb sort -S 10 f; bb sort -T /tmp f; bb sort -S1K -T. f
## sort several files
printf 'c\na\n' > a; printf 'b\nd\n' > b; bb sort a b; bb sort b a - < a
## sort missing file stops
printf 'a\n' > a; bb sort a nofile; echo "rc=$?"; bb sort nofile; echo "rc=$?"
## sort directory
mkdir d; bb sort d; echo "rc=$?"
## sort empty input
: > f; bb sort f; echo "rc=$?"; bb sort -c f; echo "rc=$?"; bb sort -u f; echo "rc=$?"
## sort single line no newline adds one
printf 'x' | bb sort | od -c; printf 'b\na' | bb sort | od -c
## sort blank lines
printf '\n\nb\n\na\n' | bb sort | od -c
## sort CRLF
printf 'b\r\na\r\n' | bb sort | od -c
## sort NUL bytes split lines
printf 'b\000a\nc\n' | bb sort | od -c
## sort high bytes unsigned order
printf '\377\n\001\n\200\nA\n' | bb sort | od -c
## sort bad option
bb sort -x; echo "rc=$?"
## sort --help
bb sort --help; echo "rc=$?"
## sort -- operand
printf 'b\na\n' > ./-r; bb sort -- -r
## sort options after operands
printf 'b\na\n' > f; bb sort f -r
## sort long lines
printf '%0100000d\n%0100000d\n' 2 1 | bb sort | cut -c 99999-100000
## sort large random numeric
seq 1 20000 | awk 'BEGIN{srand(3)} {print int(rand()*100000)}' > f 2>/dev/null || seq 1 20000 | rev > f; bb sort -n f | md5sum; bb sort f | md5sum; bb sort -u f | md5sum; bb sort -nr f | md5sum
## sort large with keys
seq 1 20000 | rev | sed 's/\(.\)\(.*\)/\1 \2/' > f; bb sort -k1,1 -k2n f | md5sum; bb sort -s -k1,1 f | md5sum
## sort to /dev/full
printf 'b\na\n' > f; bb sort f > /dev/full; echo "rc=$?"
## sort -n handles hex and exponent text as atof
printf '0x10\n1e2\n5\n .5\n-.5\ninf\nnan\n' > f; bb sort -n f
## sort -n leading whitespace and signs
printf ' 3\n\t2\n+1\n-0\n0\n' > f; bb sort -n f
## sort -g equal values tiebreak
printf '1.0\n1\n01\n1e0\n' > f; bb sort -g f; bb sort -gs f
## sort -M tiebreak and full names
printf 'Jun x\nJune y\njun z\nJul\nJu\n' > f; bb sort -M f
## sort -V ordering vs plain
printf 'file10\nfile9\nfile1\nfile01\n' > f; bb sort -V f; bb sort -Vr f
## sort -k -h
printf 'a 1K\nb 1M\nc 900\n' > f; bb sort -k2h f; bb sort -k2,2hr f
## sort -b and -k combos
printf 'x   b\nx a\n' > f; bb sort -k2b f; bb sort -k2 f; bb sort -k1.1b,1.3 f
## sort -k newline-less fields whitespace separators
printf 'a\tb\tc\nd e f\n' > f; bb sort -k2,2 f; bb sort -k3 f
## sort -ruz mixed
printf 'b\000a\000b\000' | bb sort -ruz | od -c
## sort -c message goes to stderr without applet name
printf 'a\nc\nb\n' > f; bb sort -c f 2>&1; echo "rc=$?"
## sort -k4 beyond fields
printf 'a b\nc d\n' > f; bb sort -k4 f; bb sort -k3,4 f
## sort -k2,1 reversed range
printf 'a b\nc d\n' > f; bb sort -k2,1 f; echo "rc=$?"
## sort -k1,1.0 end char zero
printf 'a b\nc d\n' > f; bb sort -k1,1.0 f; echo "rc=$?"
