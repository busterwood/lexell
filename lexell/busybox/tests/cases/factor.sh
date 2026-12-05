## factor small numbers
bb factor 0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20
## factor many up to 200
bb factor $(seq 21 200) | md5sum
## factor stdin one per line
printf '12\n13\n100\n' | bb factor
## factor stdin several per line
printf '12 13   100\t15\n 7 \n\n 9\n' | bb factor
## factor stdin empty
: | bb factor; echo "rc=$?"; printf '\n\n' | bb factor; echo "rc=$?"
## factor stdin no final newline
printf '10 11' | bb factor
## factor leading plus and spaces
bb factor +12 ' 12' '  +30'
## factor leading zeros
bb factor 0012 007 000
## factor powers of two and primes
bb factor 1024 4096 65536 2147483648 4294967296 9223372036854775808 18446744073709551615
## factor big composites
bb factor 18446744073709551614 18446744073709551613 18446744073709551600 9223372036854775807 9223372036854775806
## factor perfect squares
bb factor 4 9 25 49 121 169 289 361 1000000 1000000007 18446743988964486098 18446743902517389507
## factor higher powers
bb factor 16 81 625 2401 6561 4294967291 8589934583 4294836225 281474976710656
## factor many small factors
bb factor 8262075252869367027 6469693230 223092870 2305567963945518424
## factor large semiprimes
bb factor 1000000016000000063 4611686014132420609 999999999989 1000000000039
## factor largest prime below 2^32 and above
bb factor 4294967291 4294967311 4294967295 4294967296 4294967297
## factor 2^32 boundary squares
bb factor 18446743979220271189 18446744065119617025
## factor mixed stdin and big
printf '18446744073709551615 12\n 99999999977\n' | bb factor
## factor invalid
bb factor abc; echo "rc=$?"; bb factor 12x; echo "rc=$?"; bb factor -5; echo "rc=$?"; bb factor ''; echo "rc=$?"; bb factor 1.5; echo "rc=$?"; bb factor 0x10; echo "rc=$?"; bb factor + ; echo "rc=$?"; bb factor ++5; echo "rc=$?"
## factor too large
bb factor 18446744073709551616; echo "rc=$?"; bb factor 99999999999999999999999; echo "rc=$?"
## factor invalid after valid prints the valid ones
bb factor 12 abc 13; echo "rc=$?"
## factor invalid on stdin
printf '12 abc 13\n' | bb factor; echo "rc=$?"
## factor internal whitespace argument
bb factor '12 13'; echo "rc=$?"; bb factor '12 '; echo "rc=$?"
## factor option-like operands
bb factor -- 12; echo "rc=$?"; bb factor -h; echo "rc=$?"; bb factor --help; echo "rc=$?"
## factor stdin dash is not a number
printf '12\n' | bb factor -; echo "rc=$?"
## factor to /dev/full
bb factor 12 > /dev/full; echo "rc=$?"
## factor a range of products
for a in 3 5 7 11 13 17 19 23 29 31 37 41 43 47; do bb factor $((a*a*a)) $((a*1000003)) $((a*a*1000003)); done
## factor numbers around wheel boundary
bb factor $(seq 2300 2330) | md5sum; bb factor $(seq 1000000 1000040) | md5sum
