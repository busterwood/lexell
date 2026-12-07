## printf plain text
bb printf 'hello\n'
## printf no args shows usage
bb printf; echo "rc=$?"
## printf -- then format
bb printf -- '%s\n' x; bb printf -- -x; echo
## printf --help
bb printf --help; echo "rc=$?"
## printf -x as format
bb printf -x; echo "rc=$?"
## printf %s and %d
bb printf '%s=%d\n' a 1 b 2 c 3
## printf format reused until args consumed
bb printf '%s-%s\n' 1 2 3 4 5
## printf missing args are empty or zero
bb printf '[%s][%d][%c][%f][%x]\n'
## printf extra args reuse the format
bb printf 'x\n' a b c
## printf %% and trailing %
bb printf '100%%\n'; bb printf '%'; echo "rc=$?"
## printf invalid directive
bb printf '%q\n' a; echo "rc=$?"; bb printf 'ab%5q'; echo "rc=$?"
## printf invalid directive keeps modifiers stripped in message
bb printf '%lllq rest\n' a; echo "rc=$?"
## printf flags width precision
bb printf '[%5d][%-5d][%05d][%+d][% d][%.3d][%8.3d]\n' 42 42 42 42 42 7 7
## printf # flag
bb printf '[%#x][%#o][%#X][%#.3x]\n' 255 8 255 1
## printf strings width precision
bb printf '[%10s][%-10s][%.3s][%10.3s][%-10.3s]\n' abcdef abcdef abcdef abcdef abcdef
## printf star width and precision
bb printf '[%*d][%-*d][%.*f][%*.*f]\n' 6 1 6 2 3 3.14159 10 2 2.71828
## printf star with negative values
bb printf '[%*d][%.*f][%*.*f]\n' -6 1 -1 3.14159 -8 -1 2.5
## printf star with bad number
bb printf '[%*d]\n' x 1; echo "rc=$?"
## printf star missing argument
bb printf '[%*d]\n'; bb printf '[%.*f]\n'
## printf %c
bb printf '%c%c%c\n' abc 'x y' ''; bb printf '[%3c][%-3c]\n' a b
## printf %c of empty prints NUL
bb printf '%c' '' | od -An -c
## printf %i %o %u %x %X
bb printf '%i %o %u %x %X\n' 10 10 10 255 255
## printf negative numbers unsigned
bb printf '%x %u %o\n' -1 -1 -1
## printf big numbers
bb printf '%d %d %u\n' 9223372036854775807 -9223372036854775808 18446744073709551615
## printf number overflow
bb printf '%d\n' 9223372036854775808; echo "rc=$?"; bb printf '%u\n' 18446744073709551616; echo "rc=$?"
## printf hex and octal arguments
bb printf '%d %d %d %d\n' 0x1f 010 -0x10 +7
## printf leading whitespace in numbers
bb printf '%d|%d\n' ' 5' '	6'
## printf invalid numbers
bb printf '%d\n' abc; echo "rc=$?"; bb printf '%d\n' 12abc; echo "rc=$?"; bb printf '%d\n' 12 ; echo "rc=$?"
## printf trailing garbage with space
bb printf '%d\n' '12 '; echo "rc=$?"
## printf empty number argument
bb printf '%d|%x|%f\n' '' '' ''; echo "rc=$?"
## printf quoted char values
bb printf '%d %d %d %x\n' "'a" '"b' "'" '"é'
## printf quoted char with float
bb printf '%f %s\n' "'a" "'a"
## printf %f family
bb printf '%f %e %E %g %G\n' 3.14159 31415.9 0.000314 100000 1e-10
## printf %f precision and width
bb printf '[%8.3f][%-8.1f][%+.0f][%08.2f]\n' 3.14159 2.55 2.5 -1.5
## printf %f special values
bb printf '%f %f %f %f\n' inf -inf nan -nan
## printf %f hex and exponents
bb printf '%f %f %f\n' 1e3 .5 0x10
## printf %f invalid
bb printf '%f\n' abc; echo "rc=$?"; bb printf '%f\n' 1.5x; echo "rc=$?"
## printf %f range errors
bb printf '%f\n' 1e999; echo "rc=$?"
## printf %f large precision
bb printf '%.20f\n' 0.1; bb printf '%.0f %.0f %.0f\n' 0.5 1.5 2.5
## printf %g forms
bb printf '%g %g %g %g %g\n' 0 1 123456789 0.00001234 1e100
## printf size modifiers are accepted
bb printf '%ld %lld %hd %zd %Ld %lu %lx %hhd\n' 1 2 3 4 5 6 255 7
## printf size modifiers on strings
bb printf '%ls %hs|\n' abc def
## printf backslash escapes in format
bb printf 'a\tb\\c\x41\101\0101\e[0m\a\b\f\r\v\n' | od -c
## printf bad escapes pass through
bb printf '\q \x \xzz \8 \'; echo
## printf \c stops everything
bb printf 'abc\cdef\n'; echo "|"
## printf \c stops reuse
bb printf '%s\c|' a b c; echo "|"
## printf escapes in args are not processed by %s
bb printf '%s\n' 'a\tb'
## printf %b escapes
bb printf '%b\n' 'a\tb\\c\x41\101\0101\e[0m\n' | od -c
## printf %b with \c
bb printf '%b|%b|\n' 'one\ctwo' three; echo "|"
## printf %b missing arg
bb printf '[%b]\n'
## printf %b with 4-digit octal
bb printf '%b\n' '\0101\0377\012' | od -c
## printf %b with bad escapes
bb printf '%b\n' 'a\qb\' | od -c
## printf %s with percent in arg
bb printf '%s\n' '%d %s'
## printf output of binary through %s
bb printf '%s' "$(printf 'a\001b')" | od -c
## printf many args
bb printf '%d\n' $(seq 1 1000) | md5sum
## printf long string
bb printf '%s\n' "$(seq 1 5000)" | md5sum
## printf huge width
bb printf '[%100s]\n' x; bb printf '%2147483648d\n' 1 | wc -c
## printf huge precision
bb printf '%.500d\n' 5 | wc -c
## printf stdout closed
bb printf 'x\n' >&-; echo "rc=$?"
## printf to /dev/full
bb printf 'x\n' > /dev/full; echo "rc=$?"
## printf format is not reread after error
bb printf '%d %q' 1 2; echo "rc=$?"
## printf exit status after conversion errors continues output
bb printf '%d %d\n' 1 x 3 4; echo "rc=$?"
## printf %.f and %5%
bb printf '%.f|%.d\n' 2.6 7; bb printf '%5%'; echo "rc=$?"
## printf plus sign arguments
bb printf '%d %u %x %f\n' +5 +5 +255 +1.5
## printf minus sign only
bb printf '%d\n' -; echo "rc=$?"
## printf -n is a format not an option
bb printf -n; echo "rc=$?"
## printf %10b is invalid? (b only directly after %)
bb printf '%5b\n' x; echo "rc=$?"
## printf backslash at end of format
bb printf 'abc\'; echo "|"
## printf digits and flags
bb printf '%-+5d|%+-5d|% 05d|%+05d\n' 1 2 3 4
## printf a number with embedded NUL not possible; octal args
bb printf '%d %d\n' 0777 08; echo "rc=$?"
