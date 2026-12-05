## tr translate letters
printf 'hello world\n' | bb tr a-z A-Z
## tr translate lists
printf 'hello world\n' | bb tr 'lo' '01'
## tr string2 shorter repeats last
printf 'abcdef\n' | bb tr 'abcdef' 'xy'
## tr string2 longer ignored
printf 'abc\n' | bb tr 'abc' 'xyz123'
## tr -d delete
printf 'hello world\n' | bb tr -d 'lo'; printf 'a1b2c3\n' | bb tr -d '0-9'
## tr -d with string2 ignored for deletion but maps
printf 'abc\n' | bb tr -d a x
## tr -s squeeze
printf 'aabbccdd  ee\n' | bb tr -s 'a-c'; printf 'aaa   bbb\n' | bb tr -s ' '
## tr -s with translation
printf 'aabbcc\n' | bb tr -s 'a-c' 'x'; printf 'aabbcc\n' | bb tr -s 'ab' 'xy'
## tr -s with translation squeezes output set
printf 'aaxxbb\n' | bb tr -s 'a' 'x'
## tr -ds
printf 'aabbcc  dd\n' | bb tr -ds 'a' ' '; printf 'hello  world\n' | bb tr -sd 'l' 'o'
## tr -c complement
printf 'hello, world 123\n' | bb tr -c 'a-z\n' '_'
## tr -cd
printf 'hello, world 123\n' | bb tr -cd '0-9'; printf 'a b\n' | bb tr -cd 'a-z'
## tr -cs
printf 'hello,   world!!\n' | bb tr -cs 'a-z' '\n'
## tr -C same as -c
printf 'abc 123\n' | bb tr -C 'a-z' '#'; printf 'abc 123\n' | bb tr -Cd 'a-z'
## tr -c without string2
printf 'abc\n' | bb tr -c 'a'; echo "rc=$?"
## tr ranges
printf 'abcxyz\n' | bb tr 'a-c' 'A-C'; printf '0123456789\n' | bb tr '0-4' 'a-e'
## tr range edge cases
printf 'a-z\n' | bb tr 'a-' 'x'; printf 'a-z\n' | bb tr '-z' 'x'; printf 'a-z\n' | bb tr 'a-a' 'x'; printf 'b\n' | bb tr 'c-a' 'x'; echo "rc=$?"
## tr literal dash
printf 'a-b\n' | bb tr '\-' '+'; printf 'a-b\n' | bb tr -d '\-'
## tr escape dash then x
printf 'a-b-x\n' | bb tr '\-x' 'XYZ'
## tr escapes
printf 'a\tb\nc\n' | bb tr '\t\n' '_|'; printf 'a b\n' | bb tr ' ' '\n'; printf 'a\\b\n' | bb tr '\\' '/'
## tr octal and hex escapes
printf 'ABC\n' | bb tr '\101\102' '\141\142'; printf 'AB\n' | bb tr '\x41' 'z'; printf 'ABC\n' | bb tr 'A-\103' 'x'
## tr range with escapes
printf 'a\nb\tc\n' | bb tr '\n-\t' '??' | od -c; printf '\001\002\003 a\n' | bb tr '\001-\003' 'xyz'
## tr escape range \n-@
printf 'ab\n:;<=>?@\n' | bb tr '\n-@' 'x'
## tr unknown escape
printf 'k\\\n' | bb tr '\k' 'x' | od -c
## tr trailing backslash
printf 'a\\b\n' | bb tr 'a\' 'xy' | od -c
## tr character classes
printf 'Hello World 123 !?\n' | bb tr '[:upper:]' '[:lower:]'; printf 'Hello World\n' | bb tr '[:lower:]' '[:upper:]'
## tr class alpha digit alnum
printf 'ab 12 c3!\n' | bb tr -d '[:alpha:]'; printf 'ab 12 c3!\n' | bb tr -d '[:digit:]'; printf 'ab 12 c3!\n' | bb tr -cd '[:alnum:]'
## tr class space blank
printf 'a b\tc\nd\v\fe\r\n' | bb tr -d '[:space:]'; printf 'a b\tc\n' | bb tr -d '[:blank:]'
## tr class punct cntrl xdigit
printf 'a,b.c!d?e\n' | bb tr -d '[:punct:]'; printf 'a\001b\177c\n' | bb tr -d '[:cntrl:]'; printf 'xyz0189abcdefABCDEFg\n' | bb tr -cd '[:xdigit:]'
## tr class in both strings
printf 'Hello\n' | bb tr '[:upper:][:lower:]' '[:lower:][:upper:]'
## tr class as complement
printf 'abc123\n' | bb tr -c '[:alpha:]' '_'
## tr invalid class is literal
printf '[:foo:]x\n' | bb tr '[:foo:]' 'ABC'; printf '[:upper\n' | bb tr '[:upper' 'x'
## tr class names not available
printf 'ab\n' | bb tr '[:graph:]' 'x'; printf 'ab\n' | bb tr '[:print:]' 'x'
## tr equivalence class
printf 'abc\n' | bb tr '[=a=]' 'x'; printf 'abc\n' | bb tr -d '[=b=]'
## tr bad equivalence class
printf 'abc\n' | bb tr '[=ab=]' 'x'; echo "rc=$?"; printf 'abc\n' | bb tr '[=a' 'x'; echo "rc=$?"
## tr brackets are literal
printf '[a-z]\n' | bb tr '[a-z]' '[A-Z]'; printf 'a[b]c\n' | bb tr '[]' '()'
## tr repeat syntax is not supported
printf 'a*b\n' | bb tr 'a[x*3]' 'z'
## tr binary data
printf '\000\001\377a\n' | bb tr '\000\377' 'AB' | od -c; printf '\000\001\002' | bb tr -d '\000' | od -c
## tr full byte range
bb seq 1 100 | bb tr '0-9' 'a-j' | md5sum
## tr no newline at end
printf 'abc' | bb tr a-c A-C | od -c
## tr empty input
bb tr a b < /dev/null; echo "rc=$?"
## tr no arguments
bb tr; echo "rc=$?"
## tr too many arguments
bb tr a b c; echo "rc=$?"
## tr empty string2
bb tr a ''; echo "rc=$?"
## tr empty string1
printf 'abc\n' | bb tr '' 'x'; echo "rc=$?"; printf 'abc\n' | bb tr -d ''; echo "rc=$?"
## tr bad option
bb tr -x a b; echo "rc=$?"
## tr --help
bb tr --help; echo "rc=$?"
## tr option after operand is an operand
printf 'a-d\n' | bb tr a -d; echo "rc=$?"
## tr -- operands
printf 'a-b\n' | bb tr -- '-' '+'; printf 'a-b\n' | bb tr -d -- '-'
## tr clustered options
printf 'aabb  cc\n' | bb tr -cs 'a-b' '_'; printf 'aabb\n' | bb tr -sd a
## tr large input
seq 1 200000 | bb tr '0-9' 'A-J' | md5sum; seq 1 200000 | bb tr -d '5' | md5sum; seq 1 200000 | bb tr -s '1' | md5sum
## tr squeeze across read boundaries
(printf 'aaaa'; sleep 0.2; printf 'aaaabbbb\n') | bb tr -s 'ab'
## tr to /dev/full
printf 'abc\n' | bb tr a b > /dev/full; echo "rc=$?"
## tr reads error on directory stdin
bb tr a b < .; echo "rc=$?"
## tr map duplicates in string1 last wins
printf 'aaa\n' | bb tr 'aa' 'xy'
## tr squeeze with duplicates and classes
printf 'aAbB  \n' | bb tr -s '[:upper:]' '[:lower:]'
## tr delete complement of newline keeps lines
printf 'a1\nb2\n' | bb tr -cd '\n'
## tr high bytes
printf '\303\251\n' | bb tr '\303' 'X' | od -c; printf '\200\377\n' | bb tr '\200-\377' 'x'
## tr numeric ranges descending is error
printf 'a\n' | bb tr 'z-a' 'x'; echo "rc=$?"
## tr range ending with escape
printf 'a-\\\n' | bb tr 'a-\\' 'x' | od -c
