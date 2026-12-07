## cmp identical files
printf 'abc\ndef\n' > a; printf 'abc\ndef\n' > b; bb cmp a b; echo "rc=$?"
## cmp differ on the first line
printf 'abc\ndef\n' > a; printf 'abX\ndef\n' > b; bb cmp a b; echo "rc=$?"
## cmp differ on the third line
printf 'a\nb\nc\n' > a; printf 'a\nb\nd\n' > b; bb cmp a b; echo "rc=$?"
## cmp first file shorter
printf 'abc' > a; printf 'abcd' > b; bb cmp a b; echo "rc=$?"
## cmp second file shorter
printf 'abcd' > a; printf 'abc' > b; bb cmp a b; echo "rc=$?"
## cmp empty files
: > a; : > b; bb cmp a b; echo "rc=$?"
## cmp empty against non-empty
: > a; printf 'x' > b; bb cmp a b; echo "rc=$?"; bb cmp b a; echo "rc=$?"
## cmp -s quiet differ
printf 'a' > a; printf 'b' > b; bb cmp -s a b; echo "rc=$?"
## cmp -s quiet eof
printf 'a' > a; printf 'ab' > b; bb cmp -s a b; echo "rc=$?"
## cmp -s missing file is silent but exits 2
printf 'a' > a; bb cmp -s a nofile; echo "rc=$?"
## cmp missing first file
printf 'a' > a; bb cmp nofile a; echo "rc=$?"
## cmp missing second file
printf 'a' > a; bb cmp a nofile; echo "rc=$?"
## cmp -l lists every difference
printf 'abcdef' > a; printf 'aXcYeZ' > b; bb cmp -l a b; echo "rc=$?"
## cmp -l with eof in the first file
printf 'abc' > a; printf 'aXcde' > b; bb cmp -l a b; echo "rc=$?"
## cmp -l with eof in the second file
printf 'aXcde' > a; printf 'abc' > b; bb cmp -l a b; echo "rc=$?"
## cmp -l high bytes
printf '\x00\xff\x80' > a; printf '\xff\x00\x7f' > b; bb cmp -l a b; echo "rc=$?"
## cmp -l identical
printf 'same' > a; printf 'same' > b; bb cmp -l a b; echo "rc=$?"
## cmp -l and -s conflict
printf 'a' > a; bb cmp -l -s a a; echo "rc=$?"
## cmp -s and -l conflict
printf 'a' > a; bb cmp -s -l a a; echo "rc=$?"
## cmp -n limits the comparison
printf 'abcdef' > a; printf 'abcXef' > b; bb cmp -n3 a b; echo "rc=$?"; bb cmp -n4 a b; echo "rc=$?"
## cmp -n 0 compares nothing
printf 'a' > a; printf 'b' > b; bb cmp -n0 a b; echo "rc=$?"
## cmp -n with suffix
head -c 3000 /dev/zero > a; (head -c 2048 /dev/zero; printf 'x'; head -c 951 /dev/zero) > b; bb cmp -n2k a b; echo "rc=$?"; bb cmp -n 3k a b; echo "rc=$?"
## cmp -n bad number
printf 'a' > a; bb cmp -n x a a; echo "rc=$?"
## cmp -n suffix variants
printf 'a' > a; printf 'b' > b; bb cmp -n 1kB a b; echo "rc=$?"; bb cmp -n 1m a b; echo "rc=$?"
## cmp --bytes long option
printf 'abcdef' > a; printf 'abcXef' > b; bb cmp --bytes=3 a b; echo "rc=$?"; bb cmp --bytes 4 a b; echo "rc=$?"
## cmp --quiet and --silent
printf 'a' > a; printf 'b' > b; bb cmp --quiet a b; echo "rc=$?"; bb cmp --silent a b; echo "rc=$?"
## cmp --verbose
printf 'abc' > a; printf 'aXc' > b; bb cmp --verbose a b; echo "rc=$?"
## cmp stdin as the second file
printf 'abc\n' > a; printf 'abc\n' | bb cmp a; echo "rc=$?"
## cmp stdin differs
printf 'abc\n' > a; printf 'abd\n' | bb cmp a -; echo "rc=$?"
## cmp stdin as the first file
printf 'abc\n' > a; printf 'abd\n' | bb cmp - a; echo "rc=$?"
## cmp stdin against stdin
printf 'abc\n' | bb cmp - -; echo "rc=$?"
## cmp with skips
printf 'xxabc' > a; printf 'yabc' > b; bb cmp a b 2 1; echo "rc=$?"
## cmp skip only for the first file
printf 'xxabc' > a; printf 'abc' > b; bb cmp a b 2; echo "rc=$?"
## cmp skip with suffix
head -c 1024 /dev/zero > a; printf 'Q' >> a; (printf 'Q') > b; bb cmp a b 1k; echo "rc=$?"
## cmp skip past the end
printf 'abc' > a; printf 'abc' > b; bb cmp a b 10 10; echo "rc=$?"
## cmp skip is not a number
printf 'abc' > a; bb cmp a a zz; echo "rc=$?"
## cmp no operands is usage
bb cmp; echo "rc=$?"
## cmp too many operands
printf 'a' > a; bb cmp a a 1 1 1; echo "rc=$?"
## cmp unknown option
bb cmp -x a b; echo "rc=$?"
## cmp --help
bb cmp --help; echo "rc=$?"
## cmp directories
mkdir d; printf 'a' > a; bb cmp d a; echo "rc=$?"
## cmp binary files with NULs
printf 'a\0b\0c' > a; printf 'a\0b\0d' > b; bb cmp a b; echo "rc=$?"; bb cmp -l a b; echo "rc=$?"
## cmp newline counting
printf '\n\n\nx' > a; printf '\n\n\ny' > b; bb cmp a b; echo "rc=$?"
## cmp large equal files
seq 1 200000 > a; seq 1 200000 > b; bb cmp a b; echo "rc=$?"
## cmp large files differing late
seq 1 200000 > a; (seq 1 199999; echo 7) > b; bb cmp a b; echo "rc=$?"; bb cmp -l a b; echo "rc=$?"
## cmp -l large offset in octal
head -c 100000 /dev/zero > a; (head -c 99999 /dev/zero; printf '\377') > b; bb cmp -l a b; echo "rc=$?"
## cmp -ls combos
printf 'a' > a; printf 'b' > b; bb cmp -sn1 a b; echo "rc=$?"
