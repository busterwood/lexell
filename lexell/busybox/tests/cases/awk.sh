## print constants
bb awk 'BEGIN { print 1, 2, 3; print "a" "b"; print 1 2 }'; echo "rc=$?"
## print OFS ORS
bb awk 'BEGIN { OFS="-"; ORS="!
"; print 1,2,3; print "x","y" }'; echo "rc=$?"
## print no args prints $0
printf 'alpha beta gamma
one two three
x y z
' | bb awk '{ print }'; echo "rc=$?"
## print parenthesized list
bb awk 'BEGIN { print(1,2) }'; echo "rc=$?"
## print empty
printf '' | bb awk 'BEGIN { print; print "" }'; echo "rc=$?"
## print > redirect then cat
bb awk 'BEGIN { print "hello" > "out.txt"; close("out.txt"); while ((getline l < "out.txt") > 0) print "got", l }'; echo "rc=$?"
## print >> append
bb awk 'BEGIN { print "a" > "o"; print "b" > "o"; close("o"); print "c" >> "o"; close("o"); while ((getline l < "o") > 0) print l }'; echo "rc=$?"
## print to stderr
bb awk 'BEGIN { print "err" > "/dev/stderr"; print "out" }'; echo "rc=$?"
## print to /dev/stdout
bb awk 'BEGIN { print "x" > "/dev/stdout"; print "y" }'; echo "rc=$?"
## print piped to cat
bb awk 'BEGIN { print "b" | "cat"; print "a" | "cat"; close("cat"); print "done" }'; echo "rc=$?"
## print piped sort
printf 'x
' | bb awk 'BEGIN { print "b" | "sort"; print "a" | "sort"; print "c" | "sort" } END { print "end" }'; echo "rc=$?"
## printf to pipe
bb awk 'BEGIN { printf "%s\n", "hi" | "cat 1>&2" }'; echo "rc=$?"
## print number formats
bb awk 'BEGIN { print 1e6, 1e-5, 123456789, 1234567890123, 0.1+0.2, 100/3, -0, 1e300*1e300, -1e300*1e300 }'; echo "rc=$?"
## print large integers
bb awk 'BEGIN { print 2^53, 2^53+1, 2^63, 2^64, 2^100, -2^63 }'; echo "rc=$?"
## print string numbers
bb awk 'BEGIN { x = "3.0"; print x, x+0, x*1; y = 3.0; print y; z = "0x1A"; print z+0 }'; echo "rc=$?"
## CONVFMT
bb awk 'BEGIN { CONVFMT="%.2g"; a = 3.14159; b = a ""; print b; print a; x[a] = 1; for (k in x) print k }'; echo "rc=$?"
## OFMT
bb awk 'BEGIN { OFMT="%.2f"; print 3.14159, 2, 1e10; x = 3.14159; print x ""; print x }'; echo "rc=$?"
## OFMT integer values
bb awk 'BEGIN { OFMT="%d"; print 3.9; print 2.5 }'; echo "rc=$?"
## OFMT bad format
bb awk 'BEGIN { OFMT="%d %d"; print 3.5 }'; echo "rc=$?"
## CONVFMT with %s
bb awk 'BEGIN { CONVFMT="[%s]"; x = 1.5; print x "" }'; echo "rc=$?"
## number to string integers
bb awk 'BEGIN { x = 1e15; print x ""; x = 123456789012345678; print x; print 0.000001 "" }'; echo "rc=$?"
## fields basic
printf 'alpha beta gamma
one two three
x y z
' | bb awk '{ print $1; print $NF; print $(NF-1); print NF }'; echo "rc=$?"
## field zero and assign
printf 'a b
' | bb awk '{ $0 = "p q r s"; print NF, $3 }'; echo "rc=$?"
## modify field rebuilds record
printf 'alpha beta gamma
one two three
x y z
' | bb awk '{ $2 = "X"; print; print NF }'; echo "rc=$?"
## assign beyond NF
printf 'a b c
' | bb awk '{ $6 = "new"; print; print NF }'; echo "rc=$?"
## set NF smaller
printf 'a b c d
' | bb awk '{ NF = 2; print; print NF }'; echo "rc=$?"
## set NF larger
printf 'a b
' | bb awk '{ NF = 5; print; $1 = $1; print }'; echo "rc=$?"
## NF assign with OFS
printf 'a b
' | bb awk 'BEGIN { OFS = ":" } { NF = 4; print }'; echo "rc=$?"
## $1=$1 normalises spaces
printf '  a   b    c  
' | bb awk '{ $1 = $1; print }'; echo "rc=$?"
## negative field
printf 'a
' | bb awk '{ print $(-1) }'; echo "rc=$?"
## large field index
printf 'a b
' | bb awk '{ print $100; print NF }'; echo "rc=$?"
## field assign large index
printf 'a
' | bb awk '{ $10 = "x"; print NF; print }'; echo "rc=$?"
## field expressions
printf 'a b c d
' | bb awk '{ i = 1; print $i++; print $i; print $++i }'; echo "rc=$?"
## $NF assignment
printf 'a b c
' | bb awk '{ $NF = "Z"; print }'; echo "rc=$?"
## dollar of dollar
printf '2 b c
' | bb awk '{ print $$1 }'; echo "rc=$?"
## FS single char
printf 'a:b:c
' | bb awk -F: '{ print $2 }'; echo "rc=$?"
## FS tab
printf 'a b	c d	e
' | bb awk -F '\t' '{ print $2 }'; echo "rc=$?"
## FS regex
printf 'a1b22c333d
' | bb awk -F '[0-9]+' '{ print $2 "|" NF }'; echo "rc=$?"
## FS regex ^
printf 'xxaxxb
' | bb awk -F 'x*' '{ print NF; print $1 }'; echo "rc=$?"
## FS empty splits chars
printf 'abc
' | bb awk -F '' '{ print NF, $2 }'; echo "rc=$?"
## FS space default and tabs
printf ' 	 a 	 b 
' | bb awk '{ print NF }'; echo "rc=$?"
## FS single space explicit
printf '  a  b 
' | bb awk -F ' ' '{ print NF }'; echo "rc=$?"
## FS pipe char
printf 'a|b|c
' | bb awk -F '|' '{ print $2 }'; echo "rc=$?"
## FS dot is literal one char
printf 'a.b.c
' | bb awk -F . '{ print $2 }'; echo "rc=$?"
## FS two chars regex
printf 'a--b--c--
' | bb awk -F -- '{ print NF, $3 }'; echo "rc=$?"
## FS regex alternation
printf 'k=v;x
' | bb awk -F '=|;' '{ print $1, $2 }'; echo "rc=$?"
## FS in BEGIN
printf 'a:b
' | bb awk 'BEGIN { FS=":" } { print $1 }'; echo "rc=$?"
## FS change applies to next record
printf 'a:b c:d
e:f g:h
' | bb awk '{ FS=":"; print $1 }'; echo "rc=$?"
## FS from -v
printf 'a,b,c
' | bb awk -v FS=, '{ print $2 }'; echo "rc=$?"
## FS escape \x21
printf 'a!b
' | bb awk -F '\x21' '{print $1}'; echo "rc=$?"
## FS single char with IGNORECASE
printf 'aXbxc
' | bb awk -F x 'BEGIN { IGNORECASE=1 } { print $2 }'; echo "rc=$?"
## RS empty paragraph mode
printf 'a b
c d


e f

' | bb awk 'BEGIN { RS="" } { print NR ": " $1 "|" NF }'; echo "rc=$?"
## RS paragraph FS newline
printf 'a b
c d

e f
g
' | bb awk 'BEGIN { RS=""; FS="\n" } { print NR, NF, $2 }'; echo "rc=$?"
## RS single char
printf 'a;b;c
' | bb awk 'BEGIN { RS=";" } { print NR ": " $0 }'; echo "rc=$?"
## RS regex
printf 'a1b22c333d
' | bb awk 'BEGIN { RS="[0-9]+" } { print NR ": " $0 }'; echo "rc=$?"
## RS regex and RT
printf 'a1b22c333d
' | bb awk 'BEGIN { RS="[0-9]+" } { print $0 " RT=" RT }'; echo "rc=$?"
## RS newline default RT
printf 'a
b
' | bb awk '{ print "[" RT "]" }'; echo "rc=$?"
## RS no trailing newline
printf 'a
b' | bb awk '{ print NR ": " $0 }'; echo "rc=$?"
## RS single char last without terminator
printf a:b:c | bb awk 'BEGIN { RS=":" } { print "[" $0 "]" }'; echo "rc=$?"
## RS multiple chars string
printf '1ab2ab3
' | bb awk 'BEGIN { RS="ab" } { print "[" $0 "]" }'; echo "rc=$?"
## empty input
printf '' | bb awk 'END { print NR }'; echo "rc=$?"
## blank lines count
printf '


' | bb awk '{ n++ } END { print n+0, NR }'; echo "rc=$?"
## NR FNR FILENAME two files
printf 'a\nb\n' > f1; printf 'c\nd\ne\n' > f2; bb awk '{ print FILENAME, NR, FNR, $0 }' f1 f2
## nextfile
printf 'a\nb\n' > f1; printf 'c\nd\n' > f2; bb awk 'FNR==1 { print FILENAME; nextfile } { print "no" }' f1 f2
## missing file
bb awk '{ print }' nonexistent; echo "rc=$?"
## missing file among files
printf 'a\n' > f1; bb awk '{ print }' f1 nonexistent f1; echo "rc=$?"
## directory as input
mkdir d; bb awk '{ print }' d; echo "rc=$?"
## stdin dash
printf 'x\ny\n' | bb awk '{ print FILENAME ":" $0 }' -
## FILENAME in BEGIN and END
printf 'a\n' > f; bb awk 'BEGIN { print "[" FILENAME "]" } END { print FILENAME }' f
## var assignment between files
printf 'a\n' > f1; printf 'b\n' > f2; bb awk '{ print x, $0 }' x=1 f1 x=2 f2
## var assignment with escapes
printf 'a\n' > f1; bb awk '{ print x }' 'x=a\tb\n' f1
## var assignment no file reads stdin
printf 'a\n' | bb awk '{ print x, $0 }' x=7
## -v assignment escapes
bb awk -v 'x=a\tb' 'BEGIN { print x }'
## -v numeric string
bb awk -v x=10 'BEGIN { print (x < 9), (x == 10.0), x+1 }'
## -v bad
bb awk -v 1x=3 'BEGIN { print 1 }' 2>&1; echo "rc=$?"
## -v attached
bb awk -vx=5 'BEGIN { print x }'
## -v clustered options
bb awk -F: -vx=5 'BEGIN { print x, FS }'
## ARGV ARGC
bb awk 'BEGIN { for (i = 0; i < ARGC; i++) print i, ARGV[i] }' a b=1 -c 'd e'
## ARGV modification
printf 'x\n' > f; bb awk 'BEGIN { ARGV[1] = "f"; ARGC = 2 } { print }' nothing
## ARGV delete
printf 'x\n' > f; printf 'y\n' > g; bb awk 'BEGIN { delete ARGV[1] } { print }' f g
## ARGC reduce reads stdin
printf 'in\n' > f; printf 'stdin\n' | bb awk 'BEGIN { ARGC = 1 } { print }' f
## ENVIRON
FOO=bar bb awk 'BEGIN { print ENVIRON["FOO"] }'
## ENVIRON numeric string
N=10 bb awk 'BEGIN { print (ENVIRON["N"] > 9) }'
## -f program file
printf 'BEGIN { print "from file" }\n' > p.awk; bb awk -f p.awk
## -f multiple files
printf 'function f(x) { return x*2 }\n' > a.awk; printf 'BEGIN { print f(4) }\n' > b.awk; bb awk -f a.awk -f b.awk
## -f stdin
printf 'BEGIN { print "stdin prog" }\n' | bb awk -f -
## -f missing
bb awk -f nonexistent.awk 2>&1; echo "rc=$?"
## -f with input file
printf '{ print $2 }\n' > p.awk; printf 'a b\nc d\n' > in; bb awk -f p.awk in
## -e option
bb awk -e 'BEGIN { print "e1" }' -e 'BEGIN { print "e2" }'
## -e with -f
printf 'function g() { return 5 }\n' > lib.awk; bb awk -f lib.awk -e 'BEGIN { print g() }'
## -E option stops option parsing
printf 'BEGIN { print ARGV[1], ARGV[2] }\n' > p.awk; bb awk -E p.awk -v x
## -W ignored
bb awk -W foo 'BEGIN { print 1 }' 2>&1
## no program
bb awk 2>&1 | head -3; echo "rc=$?"
## bad option
bb awk -z 'BEGIN{}' 2>&1 | head -2; echo "rc=$?"
## option missing argument
bb awk -F 2>&1 | head -2
## -- ends options
bb awk -- 'BEGIN { print "dd" }'
## program then option-like operand
bb awk 'BEGIN { print ARGV[1] }' -x
## --help
bb awk --help 2>&1 | head -3
## syntax error line number
printf 'BEGIN {\n print 1\n print )\n}\n' > p.awk; bb awk -f p.awk 2>&1; echo "rc=$?"
## regex match pattern
printf 'abc
xyz
bca
' | bb awk '/a/ { print }'; echo "rc=$?"
## regex negated pattern
printf 'abc
xyz
bca
' | bb awk '!/a/'; echo "rc=$?"
## range pattern
printf 'a
b
c
d
e
b
f
' | bb awk /b/,/d/; echo "rc=$?"
## range same line start end
printf 'a
b
a
' | bb awk /a/,/a/; echo "rc=$?"
## range with NR
printf 'a
b
c
d
e
' | bb awk 'NR==2,NR==4 { print NR ": " $0 }'; echo "rc=$?"
## range unterminated
printf 'a
c
d
' | bb awk /c/,/zzz/; echo "rc=$?"
## multiple patterns
printf 'ab
a
b
' | bb awk '/a/ { print "A:" $0 } /b/ { print "B:" $0 }'; echo "rc=$?"
## pattern only expr
printf '1
2
3
4
5
' | bb awk 'NR % 2'; echo "rc=$?"
## pattern with regex and expr
printf '12 5
ab 9
34 1
' | bb awk '$1 ~ /^[0-9]+$/ && $2 > 3'; echo "rc=$?"
## match operator ~ with string
printf 'abbc
ac
' | bb awk '$0 ~ "b+"'; echo "rc=$?"
## match operator !~
printf 'abc
xbc
' | bb awk '$1 !~ /^a/'; echo "rc=$?"
## regex special chars
printf '12
.
z
' | bb awk '/[[:digit:]]+/ { print "d" } /\./ { print "dot" } /a|z/ { print "az" }'; echo "rc=$?"
## regex interval
printf 'a
aa
aaa
aaaa
' | bb awk '/^a{2,3}$/'; echo "rc=$?"
## regex backslash escapes
printf 'a/b
a	b
' | bb awk '/\// { print "slash" } /\t/ { print "tab" }'; echo "rc=$?"
## regex dynamic string
printf 'a abc
b abc
' | bb awk '{ re = "^" $1; if ($0 ~ re) print "yes"; else print "no" }'; echo "rc=$?"
## regex dynamic with backslash
bb awk 'BEGIN { s = "a.c"; print ("abc" ~ s), ("abc" ~ "a\\.c"), ("a.c" ~ "a\\.c") }'; echo "rc=$?"
## regex case ignorecase
printf 'abc
xyz
' | bb awk 'BEGIN { IGNORECASE = 1 } /ABC/'; echo "rc=$?"
## regex bracket with slash
printf 'a/b
ab
' | bb awk '/[/]/'; echo "rc=$?"
## regex invalid
printf 'a
' | bb awk '/a(/'; echo "rc=$?"
## regex invalid dynamic
printf 'a
' | bb awk '{ if ($0 ~ "a[") print "m" }'; echo "rc=$?"
## regex unmatched brace falls back
printf '@samp{x
' | bb awk '{ gsub("@(samp|code)\{", ""); print }'; echo "rc=$?"
## regex anchors in middle
printf 'ab
ba
' | bb awk '{ print match($0, /b$/), RSTART, RLENGTH }'; echo "rc=$?"
## regex word boundaries
printf 'a ba a
' | bb awk '{ gsub(/\<a/, "X"); print }'; echo "rc=$?"
## regex backreference-free alt group
printf 'xxfoobarfoo
' | bb awk '{ print match($0, /(foo|bar)+/), RLENGTH }'; echo "rc=$?"
## regex dot newline
printf 'a b
' | bb awk '{ print match($0, /a.b/) }'; echo "rc=$?"
## numeric comparison of fields
printf '10 9
10 10.0
abc abd
1e1 10
' | bb awk '{ print ($1 < $2), ($1 == $2), ($1 > $2) }'; echo "rc=$?"
## string comparison of constants
bb awk 'BEGIN { print ("10" < "9"), (10 < 9), ("a" < "b"), ("abc" < "abd"), ("" < "a") }'; echo "rc=$?"
## comparison mixed number string
bb awk 'BEGIN { print (1 < "a"), ("a" < 1), (2 < "10"), (2 < 10) }'; echo "rc=$?"
## uninitialized in comparisons
bb awk 'BEGIN { print (x == 0), (x == ""), (x < 1), length(x), x+0, "[" x "]" }'; echo "rc=$?"
## numeric string from input
printf '0 x
 0 1
0.0 1
 abc 1

' | bb awk '{ print ($1 == 0), ($1 == ""), ($1 < $2) }'; echo "rc=$?"
## numeric string with spaces
printf ' 5 
5x
+5
5.0
' | bb awk '{ print ($0 == 5), ($0 < 10) }'; echo "rc=$?"
## hex and octal in input not numeric
printf '0x10
010
' | bb awk '{ print $1 + 0, ($1 == 16) }'; echo "rc=$?"
## comparison with ignorecase
bb awk 'BEGIN { IGNORECASE = 1; print ("abc" == "ABC"), ("a" < "B") }'; echo "rc=$?"
## logical operators
bb awk 'BEGIN { print (1 && 0), (1 || 0), !1, !0, !"", !"a", (0 || "x"), (1 && "0") }'; echo "rc=$?"
## short circuit
bb awk 'function f() { print "called"; return 1 } BEGIN { x = 0 && f(); y = 1 || f(); print x, y }'; echo "rc=$?"
## ternary
bb awk 'BEGIN { x = 5; print x > 3 ? "big" : "small"; print (x < 3 ? "a" : x < 6 ? "b" : "c") }'; echo "rc=$?"
## ternary nested right assoc
bb awk 'BEGIN { u=0; v=1; print u ? "a" : v ? "b" : "c" }'; echo "rc=$?"
## truthiness of strings
bb awk 'BEGIN { if ("0") print "str0 true"; if (0) print "no"; if ("") print "no"; x = "0"; if (x) print "x true"; y = 0; if (!y) print "y false" }'; echo "rc=$?"
## truthiness of input fields
printf '0
1
0.0
abc

 0 
-0
' | bb awk '{ if ($1) print "T"; else print "F" }'; echo "rc=$?"
## arithmetic basics
bb awk 'BEGIN { print 7+3, 7-3, 7*3, 7/3, 7%3, -7%3, 7%-3, 2^10, 2**3, 2^-1, (-8)^(1/3) }'; echo "rc=$?"
## modulo floats
bb awk 'BEGIN { print 5.5%2, -5.5%2, 1e10%7, 0.3%0.1 }'; echo "rc=$?"
## exponent right assoc
bb awk 'BEGIN { print 2^3^2, -2^2, 2^-2 }'; echo "rc=$?"
## unary minus plus
bb awk 'BEGIN { x = "3abc"; print -x, +x, - -x, !x }'; echo "rc=$?"
## increment decrement
bb awk 'BEGIN { x = 5; print x++, x, ++x, x--, x, --x; y["a"]++; print y["a"]; print z++ + ++z }'; echo "rc=$?"
## assignment operators
bb awk 'BEGIN { x = 10; x += 5; print x; x -= 3; print x; x *= 2; print x; x /= 4; print x; x %= 4; print x; x ^= 3; print x; x **= 2; print x }'; echo "rc=$?"
## assignment chain
bb awk 'BEGIN { a = b = c = 3; print a, b, c; a += b += 2; print a, b }'; echo "rc=$?"
## assignment is expression
bb awk 'BEGIN { print (x = 5) + 1, x; if ((y = 0)) print "t"; else print "f" }'; echo "rc=$?"
## division by zero
bb awk 'BEGIN { print 1/0 }'; echo "rc=$?"
## modulo by zero
bb awk 'BEGIN { print 1%0 }'; echo "rc=$?"
## division by zero assign op
bb awk 'BEGIN { x = 1; x /= 0 }'; echo "rc=$?"
## int function
bb awk 'BEGIN { print int(3.9), int(-3.9), int("4.7abc"), int(""), int(1e18), int(-1e19), int("inf") }'; echo "rc=$?"
## math functions
bb awk 'BEGIN { print sin(0), cos(0), exp(0), log(1), sqrt(16), atan2(0, -1), exp(1), log(10), sqrt(2) }'; echo "rc=$?"
## math edge
bb awk 'BEGIN { print log(0), log(-1), sqrt(-1), exp(1000), atan2(1,1)*4 }'; echo "rc=$?"
## rand deterministic with srand
bb awk 'BEGIN { srand(1); a = rand(); srand(1); b = rand(); print (a == b), (a >= 0 && a < 1) }'; echo "rc=$?"
## srand return value
bb awk 'BEGIN { print srand(10); print srand(20); print srand() }'; echo "rc=$?"
## rand with seed values
bb awk 'BEGIN { srand(7); for (i = 0; i < 3; i++) print rand(); srand(0); print rand(); srand(-1); print rand(); srand("abc"); print rand() }'; echo "rc=$?"
## rand arguments error
bb awk 'BEGIN { print rand(1) }'; echo "rc=$?"
## bitwise ops
bb awk 'BEGIN { print and(12, 10), or(12, 10), xor(12, 10), lshift(1, 10), rshift(1024, 3), compl(0), compl(5), and(-1, 255), lshift(1, 63), rshift(-1, 60) }'; echo "rc=$?"
## bitwise big
bb awk 'BEGIN { print and(4294967295, 1), or(4294967296, 1), xor(2^53, 1), lshift(3, 62), compl(-1) }'; echo "rc=$?"
## bitwise too few args
bb awk 'BEGIN { print and(1) }'; echo "rc=$?"
## hex octal program constants
bb awk 'BEGIN { print 0x10, 010, 0xff + 1, 0x, 08, 009.5, 1e3, .5, 5. }'; echo "rc=$?"
## number lexing errors
bb awk 'BEGIN { print 1.2.3 }'; echo "rc=$?"
## number then name concatenation
bb awk 'BEGIN { x = 5; print 1 x, x 1, x " " x }'; echo "rc=$?"
## string to number conversions
bb awk 'BEGIN { print "3x"+0, " 12 "+0, "1e3"+0, ".5"+0, "+4"+0, "-4"+0, "0x1A"+0, "inf"+0, "nan"+0, "-inf"+0, "infinity"+0 }'; echo "rc=$?"
## large numbers printing
bb awk 'BEGIN { print 1e300, 1e-300, 123456789.123, 0.1234567891, 1234567.1 }'; echo "rc=$?"
## negative zero
bb awk 'BEGIN { print -0, 0 * -1, -0 "" , int(-0.5), sprintf("%d", -0.5) }'; echo "rc=$?"
## integer valued doubles
bb awk 'BEGIN { x = 3.0; print x, x "", 1e6, 1e6 "", 17/17, 2^31, 2^31 "" }'; echo "rc=$?"
## number output precision
bb awk 'BEGIN { print 3.14159265358979, 22/7, 1/3, 2/3, 1e5/3, 1e6/3, 1e7/3 }'; echo "rc=$?"
## length variants
printf 'abc def
' | bb awk '{ print length, length(), length($0), length($1), length("héllo"), length(12345), length(1/3) }'; echo "rc=$?"
## length of array
bb awk 'BEGIN { a[1]; a[2]; a["x"]; print length(a); delete a[1]; print length(a); delete a; print length(a) }'; echo "rc=$?"
## length followed by token
printf 'abc
' | bb awk '{ print length 1; print length, 2; x = length; print x }'; echo "rc=$?"
## length in condition
printf 'ab
abcd
abc
' | bb awk 'length > 3'; echo "rc=$?"
## length with parens spacing
printf 'abc d
' | bb awk '{ print length ( $1 ) }'; echo "rc=$?"
## substr
bb awk 'BEGIN { s = "hello"; print substr(s, 2), substr(s, 2, 3), substr(s, 0), substr(s, -1, 3), substr(s, 10), substr(s, 3, 100), substr(s, 2, -1), substr(s, 1.5, 2.5), substr(s, "a") }'; echo "rc=$?"
## substr beyond
bb awk 'BEGIN { print "[" substr("abc", 4) "]", "[" substr("abc", 3, 0) "]", "[" substr("", 1, 1) "]", substr("abc", 2^40, 3) "|" substr("abc", -2^40, 2^41) }'; echo "rc=$?"
## index
bb awk 'BEGIN { print index("hello", "l"), index("hello", "lo"), index("hello", "z"), index("hello", ""), index("", "a"), index("abc", "abcd") }'; echo "rc=$?"
## index ignorecase
bb awk 'BEGIN { IGNORECASE = 1; print index("HeLLo", "ll"), index("abc", "C") }'; echo "rc=$?"
## split default
bb awk 'BEGIN { n = split("a b  c", arr); print n, arr[1], arr[2], arr[3]; n = split("", arr); print n, length(arr) }'; echo "rc=$?"
## split with separator
bb awk 'BEGIN { n = split("a:b:c", arr, ":"); print n, arr[3]; n = split("a1b22c", arr, /[0-9]+/); print n, arr[3]; n = split("abc", arr, ""); print n, arr[2] }'; echo "rc=$?"
## split trailing separators
bb awk 'BEGIN { n = split("a,b,,", arr, ","); print n; for (i = 1; i <= n; i++) print i ":" arr[i] }'; echo "rc=$?"
## split single char regexish
bb awk 'BEGIN { n = split("a.b.c", arr, "."); print n, arr[2]; n = split("a|b", arr, "|"); print n }'; echo "rc=$?"
## split space string
bb awk 'BEGIN { n = split("  a  b ", arr, " "); print n, arr[1] arr[2] }'; echo "rc=$?"
## split elements are numeric strings
bb awk 'BEGIN { split("10 9", a); print (a[1] > a[2]) }'; echo "rc=$?"
## split clears array
bb awk 'BEGIN { a["old"] = 1; split("x y", a); print length(a), ("old" in a) }'; echo "rc=$?"
## split on RS paragraph
printf 'axb
c

' | bb awk 'BEGIN { RS = ""; } { n = split($0, a, "x"); print n }'; echo "rc=$?"
## split regex FS match empty
bb awk 'BEGIN { n = split("foo--bar", a, "-*"); print n, a[1], a[2] }'; echo "rc=$?"
## sub gsub basics
printf 'banana
' | bb awk '{ s = $0; n = gsub(/a/, "X", s); print n, s; t = $0; m = sub(/a/, "Y", t); print m, t; gsub(/b/, "[&]"); print }'; echo "rc=$?"
## gsub on $0 resplits
printf 'foo boo
' | bb awk '{ gsub(/o/, " "); print NF, $2 }'; echo "rc=$?"
## gsub on field
printf 'a banana a
' | bb awk '{ gsub(/a/, "A", $2); print; print NF }'; echo "rc=$?"
## gsub empty regex matches
printf 'abc
' | bb awk '{ gsub(//, "-"); print }'; echo "rc=$?"
## gsub star matches
printf 'abc
' | bb awk '{ gsub(/x*/, "-"); print }'; echo "rc=$?"
## gsub star after matches
printf 'abbc
' | bb awk '{ gsub(/b*/, "X"); print }'; echo "rc=$?"
## gsub anchors
printf 'abc
' | bb awk '{ gsub(/^/, ">"); print; gsub(/$/, "<"); print }'; echo "rc=$?"
## gsub NOTBOL
printf 'aaa
' | bb awk '{ gsub(/^a/, "X"); print }'; echo "rc=$?"
## gsub word boundary
printf 'abc bc
' | bb awk '{ gsub(/\<b*/, "X"); print }'; echo "rc=$?"
## gsub ampersand escapes
bb awk 'BEGIN { s = "abc"; gsub(/b/, "[&]", s); print s; s = "abc"; gsub(/b/, "[\\&]", s); print s; s = "abc"; gsub(/b/, "[\\\\&]", s); print s }'; echo "rc=$?"
## gsub dynamic regex string
bb awk 'BEGIN { s = "a.b.c"; gsub(".", "-", s); print s; s = "a.b.c"; gsub("\\.", "-", s); print s }'; echo "rc=$?"
## gsub return counts
bb awk 'BEGIN { s = "aaa"; print gsub(/a/, "b", s), gsub(/z/, "y", s), s }'; echo "rc=$?"
## sub only first
bb awk 'BEGIN { s = "aaa"; print sub(/a/, "b", s), s }'; echo "rc=$?"
## sub with array elem
bb awk 'BEGIN { a["k"] = "hello"; sub(/l+/, "L", a["k"]); print a["k"] }'; echo "rc=$?"
## gsub target not lvalue
bb awk 'BEGIN { print gsub(/a/, "b", "aaa") }'; echo "rc=$?"
## gsub too few args
bb awk 'BEGIN { gsub(/a/) }'; echo "rc=$?"
## gsub special replacement
bb awk 'BEGIN { s = "a b"; gsub(/ /, "\\", s); print s; s = "a b"; gsub(/ /, "\\\\", s); print s }'; echo "rc=$?"
## gsub ignorecase
bb awk 'BEGIN { IGNORECASE = 1; s = "aAbB"; gsub(/a/, "x", s); print s }'; echo "rc=$?"
## gsub newline and special
printf 'a
' | bb awk '{ gsub(/\n/, "N"); print }'; echo "rc=$?"
## gsub utf8
printf 'café
' | bb awk '{ gsub(/é/, "e"); print }'; echo "rc=$?"
## gensub
bb awk 'BEGIN { print gensub(/(a)(b)/, "\\2\\1", "g", "abab"); print gensub(/a/, "X", 2, "aaa"); print gensub(/(.)/, "<\\0>", 1, "xy"); print gensub(/z/, "q", 1, "abc") }'; echo "rc=$?"
## gensub from $0
printf 'foo boo
' | bb awk '{ print gensub(/o/, "0", 2) }'; echo "rc=$?"
## gensub more groups
bb awk 'BEGIN { print gensub(/(a)(b)(c)/, "\\3\\2\\1&", 1, "abc") }'; echo "rc=$?"
## match
bb awk 'BEGIN { print match("foobar", /o+/), RSTART, RLENGTH; print match("foobar", /z/), RSTART, RLENGTH; print match("", /x*/), RSTART, RLENGTH }'; echo "rc=$?"
## match with dynamic regex
bb awk 'BEGIN { print match("a.c", "\\."), RSTART }'; echo "rc=$?"
## match sets from usage
printf 'abc123def
xyz
' | bb awk '{ if (match($0, /[0-9]+/)) print substr($0, RSTART, RLENGTH) }'; echo "rc=$?"
## tolower toupper
bb awk 'BEGIN { print tolower("ABC def É"), toupper("abc DEF é"), toupper(123), tolower("") "|" }'; echo "rc=$?"
## sprintf
bb awk 'BEGIN { s = sprintf("%d-%s", 5, "x"); print s; print sprintf("%c%c", 72, "ello"); print sprintf("plain"); print sprintf("%5.1f|%-5d|%05d", 3.14159, 42, 42) }'; echo "rc=$?"
## sprintf no args
bb awk 'BEGIN { print sprintf() }'; echo "rc=$?"
## sprintf embedded NUL cut
bb awk 'BEGIN { s = sprintf("a%cb", 0); print length(s) }'; echo "rc=$?"
## string comparison and concat precedence
bb awk 'BEGIN { print 1 " " 2 == 1 " " 2; print (1 " " 2) == "1 2"; x = "a" "b" == "ab"; print x }'; echo "rc=$?"
## concat with unary minus
bb awk 'BEGIN { x = 3; print x -1; print x " " -1; print 1 - 1; print 2 -1 }'; echo "rc=$?"
## concat and comparison
bb awk 'BEGIN { print "a" < "b" }'; echo "rc=$?"
## string escapes
bb awk 'BEGIN { print "tab\there", "nl\\n", "q\"q", "bs\\", "\101\x42\x4a", "\/", "\e" == "\033", "\a\b\f\v" == "\007\010\014\013", "\z" }'; echo "rc=$?"
## string escape unknown
bb awk 'BEGIN { print "a\qb", "\0", "x\
y" }'; echo "rc=$?"
## string line continuation
bb awk 'BEGIN { print "abc\
def" }'; echo "rc=$?"
## unterminated string
bb awk 'BEGIN { print "abc }'; echo "rc=$?"
## newline in string
bb awk 'BEGIN { print "abc
" }'; echo "rc=$?"
## long strings
bb awk 'BEGIN { s = sprintf("%1000s", "x"); print length(s); t = s s s; print length(t) }'; echo "rc=$?"
## string repetition loop
bb awk 'BEGIN { for (i = 0; i < 10; i++) s = s "ab"; print s, length(s) }'; echo "rc=$?"
## substr utf8 is bytes
bb awk 'BEGIN { print length("é"), substr("é", 1, 1) == "\303" }'; echo "rc=$?"
## printf basic
bb awk 'BEGIN { printf "%d %i %s %c %f %e %g %x %X %o %u %%\n", 42, 43, "str", "c", 3.5, 31415.9, 0.0001, 255, 255, 8, 12 }'; echo "rc=$?"
## printf width flags
bb awk 'BEGIN { printf "[%5d][%-5d][%05d][%+d][% d][%+5d]\n", 42, 42, 42, 42, 42, 42 }'; echo "rc=$?"
## printf strings
bb awk 'BEGIN { printf "[%10s][%-10s][%.3s][%10.3s][%-10.3s]\n", "abcdef", "abcdef", "abcdef", "abcdef", "abcdef" }'; echo "rc=$?"
## printf floats
bb awk 'BEGIN { printf "[%f][%.2f][%10.3f][%-10.1f][%e][%.0e][%E][%g][%G][%.3g][%#g][%#.0f]\n", 3.14159, 3.14159, 3.14159, 3.14159, 1234.5, 1234.5, 0.00012, 100000, 1e-10, 1234567, 1, 3 }'; echo "rc=$?"
## printf g formats
bb awk 'BEGIN { printf "%g %g %g %g %g %g\n", 100000, 1000000, 0.0001, 0.00001, 123456789, 1e100 }'; echo "rc=$?"
## printf hex float
bb awk 'BEGIN { printf "%a %A\n", 1, 0.5 }'; echo "rc=$?"
## printf %c
bb awk 'BEGIN { printf "[%c][%c][%c][%c][%5c][%-5c]\n", 65, "ABC", "", 256+66, "x", "y" }'; echo "rc=$?"
## printf %c NUL
bb awk 'BEGIN { printf "[%c]\n", 0 }'; echo "rc=$?"
## printf %c with large numbers
bb awk 'BEGIN { printf "[%c][%c][%c]\n", 321, -1, 1e10 }'; echo "rc=$?"
## printf %d variants
bb awk 'BEGIN { printf "%d %d %d %d %d %d\n", 3.9, -3.9, "12abc", "abc", 1e18, 2^53 }'; echo "rc=$?"
## printf %d huge
bb awk 'BEGIN { printf "%d %d %d\n", 2^63, 2^64, -2^63; printf "%d\n", 1e30 }'; echo "rc=$?"
## printf %i width precision
bb awk 'BEGIN { printf "[%.3d][%8.3d][%-8.3d][%.0d]\n", 5, 5, 5, 0 }'; echo "rc=$?"
## printf %u %x %o negative
bb awk 'BEGIN { printf "%u %x %o %X\n", -1, -1, -1, -255; printf "%u %x\n", -1.9, -1.9; printf "%u\n", 2^63; printf "%x\n", 2^64 }'; echo "rc=$?"
## printf %x big
bb awk 'BEGIN { printf "%x %o %u\n", 2^53, 2^53, 2^53; printf "%x\n", 1e19 }'; echo "rc=$?"
## printf star width
bb awk 'BEGIN { printf "[%*d][%-*d][%*s][%.*f][%*.*f][%0*d]\n", 6, 42, 6, 42, 6, "ab", 2, 3.14159, 8, 3, 3.14159, 5, 42 }'; echo "rc=$?"
## printf star negative width
bb awk 'BEGIN { printf "[%*d][%*s]\n", -6, 42, -6, "ab" }'; echo "rc=$?"
## printf star missing args
bb awk 'BEGIN { printf "[%*d][%.*f]\n" }'; echo "rc=$?"
## printf missing args
bb awk 'BEGIN { printf "%d %s %c %f|\n" }'; echo "rc=$?"
## printf extra args
bb awk 'BEGIN { printf "%d\n", 1, 2, 3 }'; echo "rc=$?"
## printf no format args newline
bb awk 'BEGIN { printf "hello\n" }'; echo "rc=$?"
## printf no args at all
bb awk 'BEGIN { printf }'; echo "rc=$?"
## printf unknown conversion
bb awk 'BEGIN { printf "[%W%d][%y][%5z]\n", 42, 43 }'; echo "rc=$?"
## printf lone percent
bb awk 'BEGIN { printf "100%\n" }'; echo "rc=$?"
## printf percent at end
bb awk 'BEGIN { printf "abc%" }'; echo "rc=$?"
## printf percent then space
bb awk 'BEGIN { printf "50% done\n" }'; echo "rc=$?"
## printf literal prefix suffix
bb awk 'BEGIN { printf "pre %5.2f post %s end\n", 3.14159, "x" }'; echo "rc=$?"
## printf tail literal after format
bb awk 'BEGIN { printf "Number:%d\nString:'"'"'%s'"'"'\n", 5, "hi" }'; echo "rc=$?"
## printf long modifiers
bb awk 'BEGIN { printf "%ld %lld %hd\n", 1, 2, 3 }'; echo "rc=$?"
## printf flag chars
bb awk 'BEGIN { printf "[%-+5d][%+-5d][%- 5d][%#x][%#o][%0+5d][%'"'"'d]\n", 3, 3, 3, 255, 8, 3, 1234567 }'; echo "rc=$?"
## printf many flags
bb awk 'BEGIN { printf "[%-+ 0#10d]\n", 5 }'; echo "rc=$?"
## printf $ field
printf 'a b
c d
' | bb awk '{ printf "%s-%s\n", $2, $1 }'; echo "rc=$?"
## printf parenthesised
bb awk 'BEGIN { printf("%d-%d\n", 1, 2) }'; echo "rc=$?"
## printf redirection
bb awk 'BEGIN { printf "%s\n", "x" > "pf.txt"; close("pf.txt"); getline l < "pf.txt"; print l }'; echo "rc=$?"
## printf string with number arg
bb awk 'BEGIN { printf "%s %s %s\n", 1e6, 0.1, 1/3 }'; echo "rc=$?"
## printf %s with CONVFMT
bb awk 'BEGIN { CONVFMT = "%.2f"; printf "%s %s\n", 3.14159, 3 }'; echo "rc=$?"
## printf %d with strings
bb awk 'BEGIN { printf "%d %d\n", "0x1A", "1e3" }'; echo "rc=$?"
## printf long width
bb awk 'BEGIN { printf "%100d|\n", 1 }'; echo "rc=$?"
## printf precision on %s star
bb awk 'BEGIN { printf "[%.*s]\n", 2, "abcdef" }'; echo "rc=$?"
## printf %5% 
bb awk 'BEGIN { printf "[%5%]\n" }'; echo "rc=$?"
## printf negative zero
bb awk 'BEGIN { printf "%d %d %f %g\n", -0.5, -0, -0, -0.0 }'; echo "rc=$?"
## printf nan inf
bb awk 'BEGIN { printf "%f %f %d %s\n", "inf"+0, "nan"+0, "inf"+0, "inf"+0 }'; echo "rc=$?"
## printf with uninit
bb awk 'BEGIN { printf "[%d][%s][%c][%5.2f]\n", x, x, x, x }'; echo "rc=$?"
## printf %c from numeric string field
printf '65 abc
' | bb awk '{ printf "[%c][%c]\n", $1, $2 }'; echo "rc=$?"
## array basics
bb awk 'BEGIN { a[1] = "x"; a["k"] = "y"; print a[1], a["k"], (1 in a), ("z" in a), length(a); print a["zz"] "|"; print length(a); print ("zz" in a) }'; echo "rc=$?"
## array reference creates element
bb awk 'BEGIN { if (a["x"] == "") print "empty"; print length(a), ("x" in a) }'; echo "rc=$?"
## in does not create
bb awk 'BEGIN { if (!("x" in a)) print "no"; print length(a) }'; echo "rc=$?"
## delete element and whole
bb awk 'BEGIN { a[1]; a[2]; a[3]; delete a[2]; print length(a); delete a; print length(a); a[5]; print length(a) }'; echo "rc=$?"
## delete nonexistent
bb awk 'BEGIN { delete a["x"]; print length(a) }'; echo "rc=$?"
## delete in loop
bb awk 'BEGIN { for (i = 0; i < 5; i++) a[i] = i; for (k in a) delete a[k]; print length(a) }'; echo "rc=$?"
## for in order small
bb awk 'BEGIN { for (i = 1; i <= 10; i++) a[i] = i; for (k in a) printf "%s ", k; print "" }'; echo "rc=$?"
## for in order strings
bb awk 'BEGIN { a["one"]; a["two"]; a["three"]; a["four"]; a["five"]; a["six"]; for (k in a) printf "%s ", k; print "" }'; echo "rc=$?"
## for in order many
bb awk 'BEGIN { for (i = 0; i < 300; i++) a[i] = i; n = 0; for (k in a) { s = s k " "; n++ } print n; print substr(s, 1, 120) }'; echo "rc=$?"
## for in order after rehash big
bb awk 'BEGIN { for (i = 0; i < 600; i++) a["k" i] = i; for (k in a) { if (++n <= 20) printf "%s ", k }; print "" }'; echo "rc=$?"
## for in order very big
bb awk 'BEGIN { for (i = 0; i < 5000; i++) a[i] = i; for (k in a) { if (++n <= 30) printf "%s ", k }; print n }'; echo "rc=$?"
## for in order with deletes
bb awk 'BEGIN { for (i = 0; i < 20; i++) a[i]; for (i = 0; i < 20; i += 3) delete a[i]; for (k in a) printf "%s ", k; print "" }'; echo "rc=$?"
## for in with subscript key
bb awk 'BEGIN { a[1,2] = 3; for (k in a) { split(k, p, SUBSEP); print p[1], p[2] } }'; echo "rc=$?"
## SUBSEP
bb awk 'BEGIN { a["x","y"] = 1; for (k in a) { gsub(SUBSEP, ";", k); print k }; if (("x","y") in a) print "in"; SUBSEP = ":"; b["p","q"] = 1; for (k in b) print k }'; echo "rc=$?"
## multi dim in
bb awk 'BEGIN { a[1,2] = 1; print ((1,2) in a), ((2,1) in a) }'; echo "rc=$?"
## array numeric string keys
bb awk 'BEGIN { a[1] = "a"; print a["1"], a[1.0], a[01], a["01"] "|"; a[0.1+0.2] = "f"; for (k in a) print k }'; echo "rc=$?"
## array key from CONVFMT
bb awk 'BEGIN { CONVFMT = "%.3g"; a[3.14159] = 1; for (k in a) print k; x = 17; a[x] = 2; print (17 in a), ("17" in a) }'; echo "rc=$?"
## array integer keys use integer text
bb awk 'BEGIN { a[1e6] = 1; a[2^31] = 2; a[0.5] = 3; for (k in a) print k }'; echo "rc=$?"
## nested loops same var
bb awk 'BEGIN { u["a"]=1; u["b"]=1; v["d"]=1; v["e"]=1; for (l in u) { print "o", l; for (l in v) print " i", l; print "o2", l } print "end", l }'; echo "rc=$?"
## for in with function return (local loop var; the shared-variable form loops forever in both)
bb awk 'function f(  m) { for (m in v) { print " inner", m; return } } BEGIN { u["a"]; u["b"]; v["d"]; v["e"]; for (l in u) { print "o", l; f(); print "o2", l } }'; echo "rc=$?"
## for in break
bb awk 'BEGIN { for (i = 0; i < 5; i++) a[i]; for (k in a) { print k; if (k == 2) break }; for (k in a) { n++ }; print n }'; echo "rc=$?"
## delete during iteration
bb awk 'BEGIN { for (i = 0; i < 5; i++) a[i]; for (k in a) { delete a[k]; n++ }; print n, length(a) }'; echo "rc=$?"
## array as function param
bb awk 'function fill(arr, n,   i) { for (i = 1; i <= n; i++) arr[i] = i * i } BEGIN { fill(sq, 4); for (i = 1; i <= 4; i++) printf "%d ", sq[i]; print "" }'; echo "rc=$?"
## array param then length
bb awk 'function f(a) { return length(a) } BEGIN { x[1]; x[2]; print f(x) }'; echo "rc=$?"
## array uninit param becomes array
bb awk 'function init(a) { a["k"] = "v" } BEGIN { init(arr); print arr["k"], length(arr) }'; echo "rc=$?"
## array local in function
bb awk 'function f(  loc) { loc["a"] = 1; return length(loc) } BEGIN { print f(), f() }'; echo "rc=$?"
## delete param array
bb awk 'function clr(a) { delete a } BEGIN { x[1]; x[2]; clr(x); print length(x) }'; echo "rc=$?"
## array of fields
printf 'a b a c b a
' | bb awk '{ for (i = 1; i <= NF; i++) cnt[$i]++ } END { for (w in cnt) print w, cnt[w] }'; echo "rc=$?"
## word count sorted
printf 'the cat the dog the end cat
' | bb awk '{ for (i = 1; i <= NF; i++) c[$i]++ } END { for (w in c) print c[w], w | "sort -rn" }'; echo "rc=$?"
## array used as scalar
bb awk 'BEGIN { a[1] = 1; print a }'; echo "rc=$?"
## scalar used as array
bb awk 'BEGIN { x = 1; x[1] = 2; print x[1] }'; echo "rc=$?"
## delete arg missing
printf 'x
' | bb awk '{ delete }'; echo "rc=$?"
## delete scalar
bb awk 'BEGIN { x = 1; delete x }'; echo "rc=$?"
## delete evaluates subscript once
bb awk 'BEGIN { cnt = 0; a[cnt] = "z"; a[++cnt] = "f"; delete a[cnt--]; print cnt; print "[0]:" a[0]; print "[1]:" a[1] }'; echo "rc=$?"
## whitespace before subscript
bb awk 'BEGIN { arr [3] = 1; print arr [3] }'; echo "rc=$?"
## large subscripts
bb awk 'BEGIN { a[1e300] = 1; a[-5] = 2; a[""] = 3; for (k in a) print "[" k "]" }'; echo "rc=$?"
## if else chains
bb awk 'BEGIN { for (i = 0; i < 4; i++) { if (i == 0) print "zero"; else if (i == 1) print "one"; else if (i == 2) { print "two" } else print "many" } }'; echo "rc=$?"
## while do
bb awk 'BEGIN { i = 0; while (i < 3) print "w", i++; do print "d", i--; while (i > 1) }'; echo "rc=$?"
## do while once
bb awk 'BEGIN { do print "once"; while (0) }'; echo "rc=$?"
## for loops
bb awk 'BEGIN { for (i = 0; i < 3; i++) print i; for (;;) { if (++j > 2) break; print "j", j } for (k = 5; k > 3; k--) print k }'; echo "rc=$?"
## break continue
bb awk 'BEGIN { for (i = 0; i < 6; i++) { if (i % 2) continue; if (i > 4) break; print i } while (1) { if (++n > 3) break } print n }'; echo "rc=$?"
## continue in while
bb awk 'BEGIN { while (i < 5) { i++; if (i == 3) continue; print i } }'; echo "rc=$?"
## continue in do
bb awk 'BEGIN { do { i++; if (i == 2) continue; print i } while (i < 4) }'; echo "rc=$?"
## break outside loop
bb awk 'BEGIN { break }'; echo "rc=$?"
## continue outside loop
bb awk 'BEGIN { if (1) continue; else a = 1 }'; echo "rc=$?"
## next in main
printf 'a
skip
b
' | bb awk '/skip/ { next } { print }'; echo "rc=$?"
## next in function
printf 'a
x
b
' | bb awk 'function f() { next } /x/ { f() } { print }'; echo "rc=$?"
## next in BEGIN
bb awk 'BEGIN { next }'; echo "rc=$?"
## exit in BEGIN runs END
bb awk 'BEGIN { print "b"; exit 3 } END { print "e" }'; echo "rc=$?"
## exit in main
printf 'a
b
c
' | bb awk '{ print; if (NR == 2) exit 4 } END { print "end", NR }'; echo "rc=$?"
## exit in END
printf 'x
' | bb awk 'END { print "a"; exit 5; print "b" }'; echo "rc=$?"
## exit code propagates through END exit
bb awk 'BEGIN { exit 42 } END { exit }'; echo "rc=$?"
## exit no args keeps code
printf 'a
' | bb awk '{ exit 7 } END { exit }'; echo "rc=$?"
## exit expression
bb awk 'BEGIN { exit 2+3 }'; echo "rc=$?"
## exit big code
bb awk 'BEGIN { exit 300 }'; echo "rc=$?"
## exit negative
bb awk 'BEGIN { exit -1 }'; echo "rc=$?"
## exit string
bb awk 'BEGIN { exit "3x" }'; echo "rc=$?"
## statements separated
bb awk 'BEGIN { a = 1; b = 2
c = 3; print a, b, c;; print "x" }'; echo "rc=$?"
## semicolons newlines program
printf '' | bb awk 'BEGIN { print 1 };

BEGIN { print 2 }
;
END { print 3 }'; echo "rc=$?"
## multiple BEGIN END
printf 'x
' | bb awk 'BEGIN { print "b1" } BEGIN { print "b2" } END { print "e1" } END { print "e2" }'; echo "rc=$?"
## BEGIN only does not read stdin
printf 'ignored
' | bb awk 'BEGIN { print "only" }'; echo "rc=$?"
## END only reads input
printf 'a
b
last
' | bb awk 'END { print NR, $0 }'; echo "rc=$?"
## END sees last record fields
printf 'a b
c d e
' | bb awk 'END { print $1, NF }'; echo "rc=$?"
## pattern without action default print
printf 'a
b
c
' | bb awk 'NR == 2'; echo "rc=$?"
## comma newline continuation
bb awk 'BEGIN { print 1,
 2; x = 1 +
 2; print x }'; echo "rc=$?"
## backslash newline continuation
bb awk 'BEGIN { x = 1 + \
 2; print x }'; echo "rc=$?"
## comments
bb awk 'BEGIN { # comment
 print 1 # more
}
# trailing'; echo "rc=$?"
## else on next line
bb awk 'BEGIN { if (1)
 print "a"
 else
 print "b" }'; echo "rc=$?"
## else after semicolon
bb awk 'BEGIN { if (0) print "a"; else print "b" }'; echo "rc=$?"
## braces optional bodies
bb awk 'BEGIN { for (i = 0; i < 2; i++) print i; if (1) ; else print "x" }'; echo "rc=$?"
## empty statements
bb awk 'BEGIN { ; ; print 1; }'; echo "rc=$?"
## unexpected token
bb awk 'BEGIN { print 1 2 3 ) }'; echo "rc=$?"
## missing brace
bb awk 'BEGIN { print 1'; echo "rc=$?"
## foo:bar colon
bb awk foo:bar:; echo "rc=$?"
## empty parens
bb awk 'BEGIN { print() }'; echo "rc=$?"
## invalid for
bb awk '{ for() }'; echo "rc=$?"
## assign to constant
bb awk 'BEGIN { "qwe" = 1 }'; echo "rc=$?"
## assign to expr
bb awk 'BEGIN { (1+1) += 3 }'; echo "rc=$?"
## assign to length
bb awk 'BEGIN { length("qwe") = 1 }'; echo "rc=$?"
## regex as value
printf 'a
' | bb awk 'BEGIN { x = /a/; print x }'; echo "rc=$?"
## regex matches $0 as value
printf 'ab
b
c
' | bb awk '{ x = /a/ + /b/; print x }'; echo "rc=$?"
## getline after regex division ambiguity
printf '8
' | bb awk '{ print $1 / 2 / 1 }'; echo "rc=$?"
## division vs regex
bb awk 'BEGIN { a = 6; b = 3; print a / b / 2 }'; echo "rc=$?"
## function basic
bb awk 'function add(a, b) { return a + b } BEGIN { print add(2, 3) }'; echo "rc=$?"
## function recursion
bb awk 'function fact(n) { return n <= 1 ? 1 : n * fact(n - 1) } BEGIN { print fact(10), fact(20) }'; echo "rc=$?"
## function fib
bb awk 'function fib(n) { return n < 2 ? n : fib(n-1) + fib(n-2) } BEGIN { print fib(20) }'; echo "rc=$?"
## function deep recursion
bb awk 'function d(n) { return n == 0 ? 0 : 1 + d(n - 1) } BEGIN { print d(5000) }'; echo "rc=$?"
## function locals
bb awk 'function f(a,   t) { t = a * 2; return t } BEGIN { t = 5; print f(3), t }'; echo "rc=$?"
## function no return value
bb awk 'function f() { x = 1 } BEGIN { v = f(); print "[" v "]" }'; echo "rc=$?"
## function return no expr
bb awk 'function f() { return } BEGIN { v = f(); print "[" v "]" }'; echo "rc=$?"
## function extra args evaluated
bb awk 'func f(){print"F"};func g(){print"G"};BEGIN{f(g(),g())}'; echo "rc=$?"
## function too few args
bb awk 'function f(a, b) { return a "|" b "|" } BEGIN { print f(1) }'; echo "rc=$?"
## function undefined
printf 'x
' | bb awk 'END { i + trigger_error_fun() }'; echo "rc=$?"
## function duplicate
bb awk 'function f() {} function f() {} BEGIN {}'; echo "rc=$?"
## function empty body args
printf 'x
' | bb awk 'function e(c) { } END { i = 1; print "L" i; e(i + i + ++i); print "L" i }'; echo "rc=$?"
## function empty body
printf 'x
' | bb awk 'function e() {} END { e(); print "Ok" }'; echo "rc=$?"
## function defined later
bb awk 'BEGIN { print later(2) } function later(x) { return x * 10 }'; echo "rc=$?"
## function newline before brace
bb awk 'function f(x)
{ return x + 1 }
BEGIN { print f(1) }'; echo "rc=$?"
## function with space before paren in def
bb awk 'function f (x) { return x } BEGIN { print f(7) }'; echo "rc=$?"
## function call space is concat
bb awk 'BEGIN { v = 1; a = 2; print v (a) }'; echo "rc=$?"
## func keyword
bb awk 'func f(x) { return -x } BEGIN { print f(3) }'; echo "rc=$?"
## function arg parsing errors 1
bb awk 'func f(,) { }'; echo "rc=$?"
## function arg parsing errors 2
bb awk 'func f(a,,b) { }'; echo "rc=$?"
## function arg parsing errors 3
bb awk 'func f(a,) { }'; echo "rc=$?"
## function arg parsing errors 4
bb awk 'func f(a b) { }'; echo "rc=$?"
## function modifies global
bb awk 'function inc() { g++ } BEGIN { inc(); inc(); print g }'; echo "rc=$?"
## function scalar arg by value
bb awk 'function f(x) { x = 99 } BEGIN { y = 1; f(y); print y }'; echo "rc=$?"
## function string return
bb awk 'function rep(s, n,   r) { while (n-- > 0) r = r s; return r } BEGIN { print rep("ab", 3) }'; echo "rc=$?"
## function recursion with arrays
bb awk 'function fill(a, n) { if (n == 0) return; a[n] = n; fill(a, n - 1) } BEGIN { fill(x, 5); print length(x) }'; echo "rc=$?"
## function calling with fields
printf '1 2
3 4
' | bb awk 'function f(a, b) { return a + b } { print f($1, $2) }'; echo "rc=$?"
## function in pattern
printf '3
9
6
' | bb awk 'function big(x) { return x > 5 } big($1)'; echo "rc=$?"
## function parameter shadows global
bb awk 'function f(x) { return x } BEGIN { x = 5; print f(7), x }'; echo "rc=$?"
## function name used as var
bb awk 'function f() {} BEGIN { f = 1 }'; echo "rc=$?"
## function return in loop
bb awk 'function find(a, k,   i) { for (i in a) if (a[i] == k) return i; return "none" } BEGIN { a[1] = "x"; a[2] = "y"; print find(a, "y"), find(a, "q") }'; echo "rc=$?"
## function getline in function
printf 'one
two
' | bb awk 'function rd(   l) { getline l; return l } BEGIN { print rd(); print rd() }'; echo "rc=$?"
## getline plain
printf 'a
b
c
' | bb awk 'NR == 1 { getline; print "after:", $0, NR }'; echo "rc=$?"
## getline var
printf 'a
b
c
' | bb awk 'NR == 1 { getline x; print "x=" x, $0, NR }'; echo "rc=$?"
## getline at EOF
printf 'a
' | bb awk '{ r = getline; print r, $0 }'; echo "rc=$?"
## getline in BEGIN reads stdin
printf 'a
b
c
' | bb awk 'BEGIN { while ((getline line) > 0) n++; print n }'; echo "rc=$?"
## getline file
bb awk 'BEGIN { while ((getline l < "in.txt") > 0) print "got:", l; print "NR", NR }'; echo "rc=$?"
## getline < file
printf 'l1\nl2\n' > in.txt; bb awk 'BEGIN { while ((getline l < "in.txt") > 0) print "got:", l; print NR }'
## getline < file sets $0 NF
printf 'a b c\n' > in.txt; bb awk 'BEGIN { getline < "in.txt"; print $2, NF, NR }'
## getline < missing file
bb awk 'BEGIN { r = getline l < "nofile"; print r; print ERRNO }'
## getline < dir
mkdir d; bb awk 'BEGIN { r = getline l < "d"; print r }'
## getline < file twice resumes
printf '1\n2\n3\n' > f; bb awk 'BEGIN { getline a < "f"; getline b < "f"; print a, b; close("f"); getline c < "f"; print c }'
## getline from command
bb awk 'BEGIN { "echo hello" | getline; print; "echo a b" | getline x; print x; print NR }'; echo "rc=$?"
## command getline loop
bb awk 'BEGIN { while (("printf \"1\\n2\\n3\\n\"" | getline v) > 0) s += v; print s }'; echo "rc=$?"
## command getline var NR unaffected
bb awk 'BEGIN { "echo x" | getline y; print NR, y }'; echo "rc=$?"
## command getline sets NF
bb awk 'BEGIN { "echo a b c" | getline; print NF, $3 }'; echo "rc=$?"
## getline cmd close and rerun
bb awk 'BEGIN { c = "echo hi"; c | getline a; close(c); c | getline b; print a, b }'; echo "rc=$?"
## getline cmd failing
bb awk 'BEGIN { r = ("exit 3" | getline x); print r }'; echo "rc=$?"
## getline plain updates NR FNR
printf 'a
b
c
d
' | bb awk '{ getline; print NR, FNR, $0 }'; echo "rc=$?"
## getline var does not touch fields
printf 'a b
c d
' | bb awk '{ getline z; print $0, z }'; echo "rc=$?"
## getline < "-"
printf 'x
y
' | bb awk 'BEGIN { while ((getline l < "-") > 0) print "L:" l }'; echo "rc=$?"
## getline < /dev/stdin
printf 'x
y
' | bb awk 'BEGIN { while ((getline l < "/dev/stdin") > 0) print "L:" l }'; echo "rc=$?"
## getline precedence with concatenation
bb awk 'BEGIN { "echo a" | getline x; print x "b" }'; echo "rc=$?"
## getline < file concatenation precedence
bb awk 'BEGIN { f = "in.txt"; while ((getline l < f) > 0) n++; print n+0 }'; echo "rc=$?"
## getline less than comparison
bb awk 'BEGIN { if ((getline line < "nonexist") < 0) print "cannot read" }'; echo "rc=$?"
## RS applies to getline
printf 'a;b;c' | bb awk 'BEGIN { RS = ";" } { print } END { print NR }'; echo "rc=$?"
## RS regex across read boundary
awk_gen() { i=0; while [ $i -lt 3000 ]; do printf 'rec%d##' $i; i=$((i+1)); done; }; awk_gen > big; bb awk 'BEGIN { RS = "##" } END { print NR, $0 }' big
## long line over buffer
head -c 100000 /dev/zero | tr '\0' 'x' > f; printf '\nshort\n' >> f; bb awk '{ print length($0) }' f
## many records
i=0; while [ $i -lt 5000 ]; do echo "line $i"; i=$((i+1)); done > f; bb awk '{ s += NR } END { print s, NR }' f
## paragraph mode large
i=0; while [ $i -lt 400 ]; do printf 'a%d\nb%d\n\n' $i $i; i=$((i+1)); done > f; bb awk 'BEGIN { RS = "" } END { print NR, NF }' f
## input with NUL
printf 'ab\0cd\nef\n' > f; bb awk '{ print length($0), $0 }' f | od -c
## input CRLF
printf 'a b\r\nc d\r\n' > f; bb awk '{ print $2 "|" }' f | od -c
## input without trailing newline
printf 'a\nb' > f; bb awk '{ print NR ":" $0 }' f
## input only newlines
printf '\n\n' > f; bb awk '{ print NR, NF, length($0) }' f
## input high bytes
printf '\xe9\xff a\n' > f; bb awk '{ print length($1), $2 }' f | od -c
## system
bb awk 'BEGIN { r = system("echo sys; exit 3"); print r }'; echo "rc=$?"
## system flushes output order
bb awk 'BEGIN { print "before"; system("echo mid"); print "after" }'; echo "rc=$?"
## system empty command
bb awk 'BEGIN { print system("") }'; echo "rc=$?"
## system signal
bb awk 'BEGIN { print system("kill -9 $$") }'; echo "rc=$?"
## system no args
bb awk 'BEGIN { system() }'; echo "rc=$?"
## close return value
bb awk 'BEGIN { print "x" | "cat >/dev/null"; print close("cat >/dev/null"); print close("never") }'; echo "rc=$?"
## close pipe exit status
bb awk 'BEGIN { "exit 3" | getline; print close("exit 3") }'; echo "rc=$?"
## close of output pipe status
bb awk 'BEGIN { print "z" | "cat >/dev/null; exit 2"; print close("cat >/dev/null; exit 2") }'; echo "rc=$?"
## close file twice
bb awk 'BEGIN { print "a" > "ff"; print close("ff"); print close("ff") }'; echo "rc=$?"
## close nonexistent errno
bb awk 'BEGIN { print close("zz"); print ERRNO }'; echo "rc=$?"
## fflush
bb awk 'BEGIN { print "a"; fflush(); print "b"; fflush("/dev/stdout"); fflush("x") }'; echo "rc=$?"
## fflush all
bb awk 'BEGIN { printf "a"; fflush(""); print "b" }'; echo "rc=$?"
## output pipe order at exit
bb awk 'BEGIN { print "to sort 2" | "sort"; print "to sort 1" | "sort"; print "direct" }'; echo "rc=$?"
## two output pipes
bb awk 'BEGIN { print "x" | "cat"; print "y" | "cat 1>&2" }'; echo "rc=$?"
## print to many files
bb awk 'BEGIN { for (i = 0; i < 20; i++) print i > ("t" i) ; for (i = 0; i < 20; i++) close("t" i); getline a < "t7"; print a }'; echo "rc=$?"
## print > expression precedence
bb awk 'BEGIN { x = "o"; print "v" > x ".txt"; close("o.txt"); getline z < "o.txt"; print z }'; echo "rc=$?"
## print > in condition parens
bb awk 'BEGIN { print (1 > 2) ? "y" : "n" }'; echo "rc=$?"
## print with redirect and parens
bb awk 'BEGIN { print("a", "b") > "/dev/stderr" }'; echo "rc=$?"
## print > /dev/null
bb awk 'BEGIN { print "gone" > "/dev/null"; print "ok" }'; echo "rc=$?"
## print to unwritable
mkdir ro; bb awk 'BEGIN { print "x" > "ro" }' 2>&1; echo "rc=$?"
## print to missing dir
bb awk 'BEGIN { print "x" > "no/such/file" }' 2>&1; echo "rc=$?"
## print overwrites then appends
printf 'old\n' > f; bb awk 'BEGIN { print "new" > "f" }'; cat f; bb awk 'BEGIN { print "more" >> "f" }'; cat f
## stdout closed pipe
bb awk 'BEGIN { for (i = 0; i < 100000; i++) print i }' | head -2; echo "rc=${PIPESTATUS[0]}"
## systime type
bb awk 'BEGIN { t = systime(); print (t > 1.6e9), (t == int(t)) }'; echo "rc=$?"
## systime args
bb awk 'BEGIN { print systime(1) }'; echo "rc=$?"
## strftime fixed
bb awk 'BEGIN { print strftime("%Y-%m-%d %H:%M:%S", 0) }'; echo "rc=$?"
## strftime tz
TZ=UTC bb awk 'BEGIN { print strftime("%Y-%m-%d %H:%M:%S %Z", 86400*365) }'; TZ=EST5EDT bb awk 'BEGIN { print strftime("%c", 1e9) }'
## strftime default format
TZ=UTC bb awk 'BEGIN { print strftime() > "/dev/null"; print strftime("", 5) "|"; print strftime("%a %b %d", 1e9) }'
## strftime long output
TZ=UTC bb awk 'BEGIN { f = sprintf("%300s", "x"); print length(strftime(f, 0)) }'
## mktime
TZ=UTC bb awk 'BEGIN { print mktime("2001 09 09 01 46 40"), mktime("1970 01 01 00 00 00"), mktime("bad"), mktime("2001 09 09"), mktime("1899 1 1 0 0 0"), mktime("2001 0 1 0 0 0"), mktime("2001 13 1 0 0 0") }'
## mktime dst field
TZ=UTC bb awk 'BEGIN { print mktime("2001 09 09 01 46 40 0"), mktime("2001 9 9 1 46 40 -1") }'
## mktime normalises
TZ=UTC bb awk 'BEGIN { print mktime("2000 1 31 25 61 61"), mktime("2038 1 19 3 14 8") }'
## mktime then strftime
TZ=Europe/Berlin bb awk 'BEGIN { t = mktime("2020 06 15 12 00 00"); print t, strftime("%H %Z", t) }'
## uninit variable types
bb awk 'BEGIN { if (x == 0 && x == "") print "both"; print length(x), x + 1, x "" }'; echo "rc=$?"
## uninit field NF in BEGIN
bb awk 'BEGIN { print ":" NF ":" $0 ":" $1 ":" $2 ":" }'; echo "rc=$?"
## NF in BEGIN assignment
bb awk 'BEGIN { NF = 3; print; $2 = "x"; print; print NF }'; echo "rc=$?"
## $0 in END after loop
printf 'z
' | bb awk 'END { $0 = "a b c"; print NF; print $2 }'; echo "rc=$?"
## assign $0 in BEGIN
bb awk 'BEGIN { $0 = "x y z"; print NF, $2; $5 = "w"; print; print NF }'; echo "rc=$?"
## assign $3 in BEGIN no fields
bb awk 'BEGIN { $3 = "c"; print; print NF }'; echo "rc=$?"
## NR assign
printf 'a
b
' | bb awk '{ NR = 10; print NR } END { print NR }'; echo "rc=$?"
## FNR NR types
printf 'a
' | bb awk '{ print NR + 0, FNR + 0 }'; echo "rc=$?"
## NF assign negative
printf 'a
' | bb awk '{ NF = -1 }'; echo "rc=$?"
## assign while assign
printf '5 b
' | bb awk '{ $5 = $$5 = $0; print; print NF }'; echo "rc=$?"
## assign to $(NF+2)
printf 'a b
' | bb awk '{ $(NF+2) = "z"; print; print NF }'; echo "rc=$?"
## field after record change
printf 'a
' | bb awk '{ $0 = "x y"; print $1, NF; $0 = "p q r"; print $3, NF }'; echo "rc=$?"
## getline var then field
printf 'a b c
' | bb awk '{ "echo q r" | getline $2; print; print NF }'; echo "rc=$?"
## while with getline and fields
bb awk 'BEGIN { while (("echo a b; echo c d" | getline) > 0) print $2 }'; echo "rc=$?"
## IGNORECASE variable
printf 'abc
XYZ
' | bb awk 'BEGIN { IGNORECASE = 1 } $1 == "ABC" { print "eq" } /xyz/ { print "re" } END { print IGNORECASE }'; echo "rc=$?"
## IGNORECASE off
printf 'X
x
' | bb awk 'BEGIN { IGNORECASE = 1; IGNORECASE = 0 } /x/'; echo "rc=$?"
## RSTART RLENGTH uninit
bb awk 'BEGIN { print RSTART, RLENGTH, "[" ERRNO "]" }'; echo "rc=$?"
## predefined values
bb awk 'BEGIN { print "[" CONVFMT "][" OFMT "][" FS "][" OFS "][" length(ORS) "][" length(RS) "][" length(SUBSEP) "][" NR "][" NF "][" ARGC "]" }'; echo "rc=$?"
## deleting ENVIRON entry
bb awk 'BEGIN { delete ENVIRON["PATH"]; print ("PATH" in ENVIRON) }'; echo "rc=$?"
## ERRNO after open fail
bb awk 'BEGIN { getline x < "/nonexistent/f"; print ERRNO; ERRNO = 0; close("/nonexistent/f"); print ERRNO }'; echo "rc=$?"
## string with embedded comment char
printf 'x#
' | bb awk 'BEGIN { print "a # not comment"; print /#/ }'; echo "rc=$?"
## regex with embedded quote
printf 'a"b
' | bb awk '/"/ { print "q" }'; echo "rc=$?"
## semicolon after pattern block
printf 'ab
' | bb awk '/a/ { print "A" }; /b/ { print "B" }'; echo "rc=$?"
## BEGIN newline before brace
bb awk 'BEGIN
{ print 1 }'; echo "rc=$?"
## END newline before brace
printf '' | bb awk 'END
{ print 1 }'; echo "rc=$?"
## pattern newline brace
printf 'a
' | bb awk '/a/
{ print "x" }'; echo "rc=$?"
## deep expression nesting
bb awk 'BEGIN { print ((((((((((1+2)*3)-4)/5)^2)%7)+8)*9)-10)) }'; echo "rc=$?"
## long program many statements
bb awk 'BEGIN { a=1;b=2;c=3;d=4;e=5;f=6;g=7;h=8;i=9;j=10; print a+b+c+d+e+f+g+h+i+j }'; echo "rc=$?"
## operator precedence
bb awk 'BEGIN { print 1+2*3, (1+2)*3, 2*3^2, -2^2, !0+1, 1 - -1, 2 ^ 3 ^ 2, 10 % 3 * 2, 1 < 2 == 1, "a" "b" "c", 1 2 + 3 }'; echo "rc=$?"
## precedence of unary not and comparison
bb awk 'BEGIN { print !1 == 0, !(1 == 0), -1 " " -1 }'; echo "rc=$?"
## increment of field
printf '5 5
' | bb awk '{ $1++; print; $2--; print }'; echo "rc=$?"
## postfix on array elem
bb awk 'BEGIN { a[1] = 5; print a[1]++ + a[1]++, a[1] }'; echo "rc=$?"
## compound assign on field
printf '1 2
' | bb awk '{ $1 += 10; $2 *= 2; print }'; echo "rc=$?"
## compare assigned
bb awk 'BEGIN { print (x = 3) == 3 }'; echo "rc=$?"
## in operator precedence
bb awk 'BEGIN { a[1]; print 1 in a, (2 in a) + 1 }'; echo "rc=$?"
## "str"++ not allowed
bb awk -v i=1 'BEGIN { print "str" ++i }'; echo "rc=$?"
## number in front of paren concat
bb awk 'BEGIN { print 1 (2) (3) }'; echo "rc=$?"
## unary minus string
bb awk 'BEGIN { print -"3", -"abc", +"2x" }'; echo "rc=$?"
## regex dollar anchored in string
bb awk 'BEGIN { print ("a$" ~ /a\$/), ("ab" ~ /b$/) }'; echo "rc=$?"
## division assignment vs regex
bb awk 'BEGIN { x = 8; x /= 2; print x }'; echo "rc=$?"
## semicolon-less newline pattern list
printf 'a
b
c
' | bb awk '/a/
/b/'; echo "rc=$?"
## uninit var as file
bb awk 'BEGIN { while ((getline l < f) > 0) n++; print n+0 }'; echo "rc=$?"
## hash table collisions many vars
bb awk 'BEGIN { for (i = 0; i < 100; i++) v["name" i] = i; s = 0; for (k in v) s += v[k]; print s }'; echo "rc=$?"
## variables named like builtins prefix
bb awk 'BEGIN { index2 = 1; length2 = 2; printx = 3; print index2 length2 printx }'; echo "rc=$?"
## variable with underscore digits
bb awk 'BEGIN { _a1 = 5; a_1 = 6; print _a1 + a_1 }'; echo "rc=$?"
## long variable name
bb awk 'BEGIN { aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = 7; print aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa }'; echo "rc=$?"
## program uses all fields reversed
printf 'alpha beta gamma
one two three
x y z
' | bb awk '{ for (i = NF; i > 0; i--) printf "%s%s", $i, (i > 1 ? OFS : ORS) }'; echo "rc=$?"
## sum columns
printf '10 20 30
5 15 25
-3 0 7.5
' | bb awk '{ for (i = 1; i <= NF; i++) s[i] += $i } END { for (i = 1; i <= 3; i++) printf "%g ", s[i]; print "" }'; echo "rc=$?"
## max min
printf '10 20 30
5 15 25
-3 0 7.5
' | bb awk 'NR == 1 { max = min = $1 } { if ($1 > max) max = $1; if ($1 < min) min = $1 } END { print max, min }'; echo "rc=$?"
## average
printf '10 20 30
5 15 25
-3 0 7.5
' | bb awk '{ s += $2 } END { print s / NR }'; echo "rc=$?"
## uniq pattern
printf 'a
b
a
c
b
' | bb awk '!seen[$1]++'; echo "rc=$?"
## join lines
printf 'a
b
c
' | bb awk '{ s = s (NR > 1 ? "," : "") $0 } END { print s }'; echo "rc=$?"
## reverse lines
printf 'a
b
c
' | bb awk '{ l[NR] = $0 } END { for (i = NR; i > 0; i--) print l[i] }'; echo "rc=$?"
## transpose
printf '1 2 3
4 5 6
' | bb awk '{ for (i = 1; i <= NF; i++) m[NR, i] = $i; if (NF > nf) nf = NF } END { for (i = 1; i <= nf; i++) { r = ""; for (j = 1; j <= NR; j++) r = r (j > 1 ? " " : "") m[j, i]; print r } }'; echo "rc=$?"
## csv split
printf 'a,b,,d
,
' | bb awk '{ n = split($0, f, ","); for (i = 1; i <= n; i++) printf "[%s]", f[i]; print "" }'; echo "rc=$?"
## tolower compare
printf 'ABC
abd
' | bb awk 'tolower($1) == "abc"'; echo "rc=$?"
## string repeat padding
printf 'ab cd
longername x
' | bb awk '{ printf "%-10s|%5s|\n", $1, $2 }'; echo "rc=$?"
## number formatting thousands
printf '1234567
' | bb awk '{ printf "%'"'"'d\n", $1 }'; echo "rc=$?"
## line numbering
printf 'a
b
' | bb awk '{ printf "%3d %s\n", NR, $0 }'; echo "rc=$?"
## print fields with OFS change
printf 'a b c
' | bb awk '{ $1 = $1; OFS = "-"; print; $1 = $1; print }'; echo "rc=$?"
## printf reuse of arg evaluation
bb awk 'function f() { n++; return n } BEGIN { printf "%d %d %d\n", f(), f(), f() }'; echo "rc=$?"
## side effect ordering
bb awk 'BEGIN { i = 1; a[i++] = i; for (k in a) print k, a[k] }'; echo "rc=$?"
## assignment to field evaluates rhs first
printf 'a b
' | bb awk '{ $2 = $1 $2; print }'; echo "rc=$?"
## NF in loop condition
printf 'a 1 b 22
3 x
' | bb awk '{ for (i = 1; i <= NF; i++) if ($i ~ /^[0-9]+$/) n++ } END { print n }'; echo "rc=$?"
## modify NF in loop
printf 'a b c
' | bb awk '{ while (NF > 1) NF--; print }'; echo "rc=$?"
## deleting fields shift
printf 'a b c
' | bb awk '{ $2 = ""; print; print NF; $0 = $0; print NF }'; echo "rc=$?"
## printf %s of fields with spaces
printf '  x  y  
' | bb awk '{ printf "[%s][%s]\n", $0, $1 }'; echo "rc=$?"
## awk reading from file arg and stdin dash mix
printf 'f\n' > f; printf 's\n' | bb awk '{ print FILENAME, $0 }' f -
## awk exit code with error message
bb awk 'BEGIN { print 1/0 }' 2>&1; echo "rc=$?"
## awk runtime error after output
bb awk 'BEGIN { print "before"; x = 1/0 }' 2>&1; echo "rc=$?"
## awk long program from file with errors line
printf 'BEGIN {\n x = 1\n y = 2 +\n}\n' > p.awk; bb awk -f p.awk 2>&1; echo "rc=$?"
## awk two programs error names
printf 'BEGIN { print 1 }\n' > a.awk; printf 'BEGIN { print 2/0 }\n' > b.awk; bb awk -f a.awk -f b.awk 2>&1; echo "rc=$?"
## awk error in function from other file
printf 'function f() { return 1/0 }\n' > a.awk; bb awk -f a.awk -e 'BEGIN { f() }' 2>&1; echo "rc=$?"
## awk dev stdin as file
printf 'x\n' | bb awk '{ print "got", $0 }' /dev/stdin
## awk reads same file twice
printf 'a\n' > f; bb awk '{ print FILENAME, FNR, NR }' f f
## awk ARGV empty element skipped
printf 'a\n' > f; bb awk '{ print }' '' f
## awk variable assignment looks like file
printf 'a\n' > 'x=y'; bb awk '{ print v }' 'x=y' 2>&1 | head -2
## awk assignment to special var from command line
printf 'a:b\n' > f; bb awk '{ print $2 }' FS=: f
## awk OFS assign on cmdline
printf 'a b\n' > f; bb awk '{ $1 = $1; print }' OFS=- f
## awk with unreadable file
printf 'a\n' > f; chmod 000 f; bb awk '{ print }' f 2>&1; echo "rc=$?"; chmod 644 f
## printf %s of array element default
bb awk 'BEGIN { printf "[%s][%d]\n", a["x"], a["y"] }'; echo "rc=$?"
## toupper on number
bb awk 'BEGIN { x = 3.5; print toupper(x), tolower(x) "" }'; echo "rc=$?"
## substr on number
bb awk 'BEGIN { print substr(123456, 2, 3), substr(3.14159, 1, 4) }'; echo "rc=$?"
## index on numbers
bb awk 'BEGIN { print index(12345, 34) }'; echo "rc=$?"
## length of number
bb awk 'BEGIN { x = 1e6; print length(x), length(0.1) }'; echo "rc=$?"
## concat numbers uses CONVFMT
bb awk 'BEGIN { print 0.1 + 0.2 "" , 1e20 "", 123456.789 "" }'; echo "rc=$?"
## integer to string large
bb awk 'BEGIN { x = 2^53; print x "", (x + 1) "" }'; echo "rc=$?"
## comparison of two numeric strings from split
bb awk 'BEGIN { split("2 10", a); print (a[1] < a[2]), (a[1] "" < a[2] "") }'; echo "rc=$?"
## substr number args strings
bb awk 'BEGIN { print substr("hello", "2", "3") }'; echo "rc=$?"
## printf %s with width on utf8
bb awk 'BEGIN { printf "[%5s]\n", "é" }'; echo "rc=$?"
