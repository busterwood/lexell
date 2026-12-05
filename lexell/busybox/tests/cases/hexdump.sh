## hexdump default format
printf 'hello world, this is a test\n' > f; bb hexdump f
## hexdump -C canonical
printf 'hello world, this is a test\nsecond line here\n' > f; bb hexdump -C f
## hd is hexdump -C
printf 'hello world, this is a test\nsecond line here\n' > f; bb hd f
## hexdump -C stdin
printf 'abc' | bb hexdump -C
## hexdump -C binary bytes
printf '\000\001\002\377\376\200\177\n\t' > f; bb hexdump -C f
## hexdump -C empty file
: > f; bb hexdump -C f; echo "rc=$?"
## hexdump empty file default
: > f; bb hexdump f; echo "rc=$?"
## hexdump -C exact multiple of 16
head -c 32 /dev/zero | tr '\0' 'a' > f; bb hexdump -C f
## hexdump -C repeated lines collapse
head -c 160 /dev/zero > f; bb hexdump -C f
## hexdump -v shows all
head -c 160 /dev/zero > f; bb hexdump -v -C f
## hexdump repeated then different
{ head -c 64 /dev/zero; printf 'tail data here!'; } > f; bb hexdump -C f
## hexdump repeated ends at eof partial
{ head -c 48 /dev/zero; printf 'xy'; } > f; bb hexdump -C f
## hexdump default repeated
head -c 100 /dev/zero > f; bb hexdump f
## hexdump -b octal bytes
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb hexdump -b f
## hexdump -c characters
printf 'a\tb\nc\000d\033e\200' > f; bb hexdump -c f
## hexdump -d decimal words
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb hexdump -d f
## hexdump -o octal words
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb hexdump -o f
## hexdump -x hex words
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb hexdump -x f
## hexdump -bcx combined
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb hexdump -b -c -x f
## hexdump -C -C twice
printf 'ABCDEFGHIJKLMNOPQ' > f; bb hexdump -C -C f
## hexdump -n length
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb hexdump -n 10 -C f
## hexdump -n zero
printf 'ABCDEF' > f; bb hexdump -n 0 -C f; echo "rc=$?"
## hexdump -n hex
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb hexdump -n 0x10 -C f
## hexdump -n suffix
head -c 3000 /dev/zero > f; bb hexdump -n 1k -C f
## hexdump -s skip
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb hexdump -s 4 -C f
## hexdump -s skip beyond
printf 'ABCDEF' > f; bb hexdump -s 100 -C f; echo "rc=$?"
## hexdump -s and -n
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb hexdump -s 3 -n 5 -C f
## hexdump -s hex
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb hexdump -s 0x10 -C f
## hexdump -s from stdin file
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' | bb hexdump -s 4 -C; echo "rc=$?"
## hexdump -s from redirected stdin
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb hexdump -s 4 -C < f; echo "rc=$?"
## hexdump -s over two files
printf 'ABCDEFGH' > a; printf 'IJKLMNOP' > b; bb hexdump -s 10 -C a b
## hexdump two files concatenated
printf 'ABCDEFGH' > a; printf 'IJKLMNOP' > b; bb hexdump -C a b
## hexdump dash is stdin
printf 'ABC' | bb hexdump -C -
## hexdump missing file
bb hexdump -C /nonexistent; echo "rc=$?"
## hexdump missing then existing
printf 'ABC' > a; bb hexdump -C /nonexistent a; echo "rc=$?"
## hexdump directory
mkdir d; bb hexdump -C d; echo "rc=$?"
## hexdump directory as stdin
mkdir d; bb hexdump -C < d; echo "rc=$?"
## hexdump -e simple format
printf 'ABCDEFGH' > f; bb hexdump -e '1/1 "%02x " "\n"' f
## hexdump -e rep count
printf 'ABCDEFGH' > f; bb hexdump -e '4/1 "%02x " "\n"' f
## hexdump -e address
printf 'ABCDEFGHIJKLMNOPQR' > f; bb hexdump -e '"%08_ax: " 8/1 "%02x " "\n"' f
## hexdump -e %_A final address
printf 'ABCDEFGHIJKLMNOPQR' > f; bb hexdump -e '"%_Ad\n"' -e '"%_ad: " 8/1 "%02x " "\n"' f
## hexdump -e %_p
printf 'AB\001\002CD' > f; bb hexdump -e '6/1 "%_p" "\n"' f
## hexdump -e %_c
printf 'AB\001\n\t\\\000\377' > f; bb hexdump -e '8/1 "%_c|" "\n"' f
## hexdump -e %_u
printf 'AB\001\n\t \177\377' > f; bb hexdump -e '8/1 "%_u|" "\n"' f
## hexdump -e ints
printf '\001\002\003\004\005\006\007\010\377\377\377\377\376\377\377\377' > f; bb hexdump -e '4/4 "%d " "\n"' f
## hexdump -e signed shorts
printf '\001\002\377\377\000\200\000\000' > f; bb hexdump -e '4/2 "%d " "\n"' f
## hexdump -e signed bytes
printf '\001\200\377\000' > f; bb hexdump -e '4/1 "%d " "\n"' f
## hexdump -e unsigned bytes
printf '\001\200\377\000' > f; bb hexdump -e '4/1 "%u " "\n"' f
## hexdump -e 8 byte ints
printf '\001\002\003\004\005\006\007\010\377\377\377\377\377\377\377\377' > f; bb hexdump -e '2/8 "%lld " "\n"' f
## hexdump -e 8 byte hex
printf '\001\002\003\004\005\006\007\010\377\377\377\377\377\377\377\377' > f; bb hexdump -e '2/8 "%llx " "\n"' f
## hexdump -e float
printf '\000\000\200\077\000\000\000\100' > f; bb hexdump -e '2/4 "%f " "\n"' f
## hexdump -e double
printf '\000\000\000\000\000\000\360\077' > f; bb hexdump -e '1/8 "%g " "\n"' f
## hexdump -e string with precision
printf 'abcdefgh' > f; bb hexdump -e '2/4 "%.3s|" "\n"' f
## hexdump -e string with byte count
printf 'abc\000defg' > f; bb hexdump -e '2/4 "%s|" "\n"' f
## hexdump -e string needs precision
printf 'abcdefgh' > f; bb hexdump -e '"%s"' f; echo "rc=$?"
## hexdump -e width and flags
printf 'ABC' > f; bb hexdump -e '3/1 "[%5d|%-5d|%05d]" "\n"' f
## hexdump -e %c
printf 'ABC' > f; bb hexdump -e '3/1 "%c-" "\n"' f
## hexdump -e text only
printf 'ABC' > f; bb hexdump -e '"hello\n"' f
## hexdump -e only first conversion per unit is used
printf 'ABCD' > f; bb hexdump -e '"%02x %02x\n"' f
## hexdump -e unit without byte count
printf 'ABCDEFGH' > f; bb hexdump -e '"%02x\n"' f
## hexdump -e multiple -e
printf 'ABCD' > f; bb hexdump -e '2/1 "%02x" "\n"' -e '2/1 "%c" "\n"' f
## hexdump -e escape sequences
printf 'AB' > f; bb hexdump -e '2/1 "%02x\t" "\\\n"' f
## hexdump -e NUL escape
printf 'AB' > f; bb hexdump -e '2/1 "%02x\0z" "\n"' f
## hexdump -e bad format no quote
printf 'AB' > f; bb hexdump -e '2/1 %02x' f; echo "rc=$?"
## hexdump -e unterminated quote
printf 'AB' > f; bb hexdump -e '2/1 "%02x' f; echo "rc=$?"
## hexdump -e bad count
printf 'AB' > f; bb hexdump -e '2x/1 "%02x"' f; echo "rc=$?"
## hexdump -e bad conversion
printf 'AB' > f; bb hexdump -e '2/1 "%z"' f; echo "rc=$?"
## hexdump -e bad byte count for conversion
printf 'AB' > f; bb hexdump -e '3/3 "%02x"' f; echo "rc=$?"
## hexdump -e byte count multiple conversions
printf 'ABCD' > f; bb hexdump -e '4/2 "%02x%02x"' f; echo "rc=$?"
## hexdump -e bad %_
printf 'AB' > f; bb hexdump -e '2/1 "%_z"' f; echo "rc=$?"
## hexdump -e bad %_a
printf 'AB' > f; bb hexdump -e '"%_az"' f; echo "rc=$?"
## hexdump -e empty format
printf 'AB' > f; bb hexdump -e '' f; echo "rc=$?"
## hexdump -e with spaces only
printf 'AB' > f; bb hexdump -e '   ' f; echo "rc=$?"
## hexdump -f format file
printf 'ABCDEFGH' > f; printf '# comment\n4/1 "%%02x " "\\n"\n\n  # c2\n' > fmt; bb hexdump -f fmt f
## hexdump -f missing file
bb hexdump -f /nonexistent; echo "rc=$?"
## hexdump -f stdin file
printf 'ABCD' > f; printf '4/1 "%%02x" "\\n"\n' > fmt; bb hexdump -f fmt < f
## hexdump bad option
bb hexdump -z; echo "rc=$?"
## hexdump missing option argument
bb hexdump -n; echo "rc=$?"
## hexdump bad -n
bb hexdump -n x; echo "rc=$?"
## hexdump bad -s
bb hexdump -s -1; echo "rc=$?"
## hexdump -n too big
bb hexdump -n 4294967296; echo "rc=$?"
## hexdump --help
bb hexdump --help; echo "rc=$?"
## hd --help
bb hd --help; echo "rc=$?"
## hd options
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb hd -n 5 f
## hd -v
head -c 100 /dev/zero > f; bb hd -v f | head -3
## hd bad option
bb hd -z; echo "rc=$?"
## hd with -x adds formats
printf 'ABCD' > f; bb hd -x f
## hexdump -C long lines and offsets
seq 1 120 | tr -d '\n' | head -c 300 > f; bb hexdump -C f
## hexdump -C 1 byte
printf 'x' > f; bb hexdump -C f
## hexdump -C 15 bytes
printf '123456789012345' > f; bb hexdump -C f
## hexdump -C 17 bytes
printf '12345678901234567' > f; bb hexdump -C f
## hexdump -n and repeats
head -c 200 /dev/zero > f; bb hexdump -n 100 f
## hexdump -s into repeated
head -c 200 /dev/zero > f; bb hexdump -s 20 -C f
## hexdump default two files partial
printf 'ABC' > a; printf 'DEF' > b; bb hexdump a b
## hexdump option cluster
printf 'ABCDEFGH' > f; bb hexdump -vC f
## hexdump options after operands (permuted)
printf 'ABCDEFGH' > f; bb hexdump f -C
## hexdump -- ends options
printf 'ABCDEFGH' > f; bb hexdump -C -- f
## hexdump -e with 2/1 and trailing space
printf 'ABCD' > f; bb hexdump -e '2/1 "%02x "' f; echo
## hexdump -e 1/1 no trailing
printf 'ABCD' > f; bb hexdump -e '1/1 "%02x\n"' f
## hexdump -e reps rounding to block
printf 'ABCDEFGHIJ' > f; bb hexdump -e '4/1 "%02x " "\n"' -e '2/1 "%c" "\n"' f
## hexdump -e slash only count
printf 'ABCDEFGH' > f; bb hexdump -e '/1 "%02x " "\n"' f
## hexdump -e %o and %X
printf 'ABCD' > f; bb hexdump -e '4/1 "%o,%X;" "\n"' f
## hexdump -e hex 2 bytes width
printf 'ABCDEFGH' > f; bb hexdump -e '4/2 "%#06x " "\n"' f
## hexdump -e %e
printf '\000\000\200\077' > f; bb hexdump -e '1/4 "%e\n"' f
## hexdump -e %G
printf '\000\000\000\000\000\000\000\100' > f; bb hexdump -e '1/8 "%G\n"' f
## hexdump -e nan float
printf '\000\000\300\177' > f; bb hexdump -e '1/4 "%f\n"' f
## hexdump read error from write-only fd
printf 'x' > f; bb hexdump -C <&- 2>&1; echo "rc=$?"
