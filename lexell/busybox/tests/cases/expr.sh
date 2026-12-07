## expr number
bb expr 5; echo "rc=$?"; bb expr 0; echo "rc=$?"; bb expr abc; echo "rc=$?"; bb expr ''; echo "rc=$?"; bb expr -5; echo "rc=$?"
## expr arithmetic
bb expr 1 + 2; bb expr 10 - 3; bb expr 6 '*' 7; bb expr 17 / 5; bb expr 17 % 5; bb expr -17 / 5; bb expr -17 % 5; bb expr 17 / -5; bb expr 17 % -5
## expr precedence
bb expr 2 + 3 '*' 4; bb expr 2 '*' 3 + 4; bb expr 10 - 2 - 3; bb expr 100 / 10 / 5; bb expr 2 + 3 '*' 4 - 5 / 2 % 2
## expr parentheses
bb expr '(' 2 + 3 ')' '*' 4; bb expr '(' '(' 1 ')' ')'; bb expr '(' 1 + 2; echo "rc=$?"; bb expr 1 + 2 ')'; echo "rc=$?"; bb expr ')'; echo "rc=$?"; bb expr '('; echo "rc=$?"; bb expr '(' ')'; echo "rc=$?"
## expr comparison numbers
bb expr 1 '<' 2; bb expr 2 '<' 1; bb expr 2 '<=' 2; bb expr 3 '<=' 2; bb expr 2 = 2; bb expr 2 == 2; bb expr 2 != 2; bb expr 3 '!=' 2; bb expr 3 '>' 2; bb expr 2 '>' 3; bb expr 2 '>=' 2; bb expr 1 '>=' 2
## expr comparison strings
bb expr abc '<' abd; bb expr abc = abc; bb expr abc '!=' abc; bb expr b '>' a; bb expr a '>=' b; bb expr 10 '<' 9; bb expr 10 '<' 9a; bb expr '' = ''; bb expr a = ''
## expr comparison mixed
bb expr 5 = 05; bb expr 5 = ' 5'; bb expr 5 = 5x; bb expr -5 '<' 3; bb expr +5 = 5; bb expr 5 = +5
## expr comparison chain left assoc
bb expr 1 '<' 2 '<' 3; bb expr 3 '>' 2 '>' 1; bb expr 1 = 1 = 1
## expr and
bb expr 1 '&' 2; echo "rc=$?"; bb expr 0 '&' 2; echo "rc=$?"; bb expr 1 '&' 0; echo "rc=$?"; bb expr '' '&' 1; echo "rc=$?"; bb expr a '&' b; bb expr 0 '&' 0; echo "rc=$?"
## expr or
bb expr 0 '|' 2; bb expr 1 '|' 2; bb expr '' '|' x; echo "rc=$?"; bb expr 0 '|' 0; echo "rc=$?"; bb expr '' '|' ''; echo "rc=$?"; bb expr a '|' b
## expr and or precedence
bb expr 1 '|' 0 '&' 0; bb expr 0 '&' 0 '|' 3; bb expr 1 + 1 '&' 3 '*' 0 '|' 7
## expr null values
bb expr 0; echo "rc=$?"; bb expr 00; echo "rc=$?"; bb expr '' ; echo "rc=$?"; bb expr 0 + 0; echo "rc=$?"; bb expr 1 - 1; echo "rc=$?"; bb expr '-0'; echo "rc=$?"
## expr match operator
bb expr abcdef : abc; bb expr abcdef : bcd; echo "rc=$?"; bb expr abcdef : '.*'; bb expr abcdef : 'abc\(.*\)'; bb expr abcdef : '\(abc\)\(def\)'; bb expr abcdef : 'x*'; bb expr abcdef : 'abcdefg'; echo "rc=$?"
## expr match with groups
bb expr abcdef : '\(x\)'; echo "rc=$?"; bb expr abcdef : '\(x*\)'; echo "rc=$?"; bb expr abcdef : 'a\(b\)\?c'; bb expr abcdef : '\(q\)\?abc'; echo "rc=$?"
## expr match pattern special
bb expr 'a.b' : 'a\.b'; bb expr 'a+b' : 'a+b'; bb expr aab : 'a*b'; bb expr 'a|b' : 'a|b'; bb expr abc : '[a-c]*'; bb expr abc : '[[:alpha:]]*'; bb expr 'abab' : '\(ab\)*'; bb expr aaa : 'a\{2\}'
## expr match caret warning
bb expr abc : '^abc'; echo "rc=$?"; bb expr abc : '^x'; echo "rc=$?"; bb expr abc : '\(^a\)'; echo "rc=$?"
## expr match bad regex
bb expr abc : '\('; echo "rc=$?"; bb expr abc : '['; echo "rc=$?"; bb expr abc : 'a\{'; echo "rc=$?"; bb expr abc : '*'; echo "rc=$?"
## expr match numbers
bb expr 12345 : '[0-9]*'; bb expr 12345 : '\([0-9]\{3\}\)'; bb expr 123 : '\(1\)\(2\)\(3\)'; bb expr 007 : '0*\(.*\)'
## expr match empty subject and pattern
bb expr '' : ''; echo "rc=$?"; bb expr '' : '\(\)'; echo "rc=$?"; bb expr abc : ''; echo "rc=$?"; bb expr '' : 'a*'; echo "rc=$?"
## expr match chained and arithmetic
bb expr abc : 'abc' + 1; bb expr 1 + abc : 'abc'; bb expr abcd : '..' '*' 2; bb expr abc : 'a' : 1
## expr match keyword
bb expr match abcdef 'abc'; bb expr match abcdef '.*c\(.*\)'; bb expr match abcdef x; echo "rc=$?"; bb expr match abc; echo "rc=$?"; bb expr match; echo "rc=$?"
## expr substr
bb expr substr abcdef 2 3; bb expr substr abcdef 1 100; bb expr substr abcdef 6 1; bb expr substr abcdef 7 1; echo "rc=$?"; bb expr substr abcdef 0 3; echo "rc=$?"; bb expr substr abcdef 2 0; echo "rc=$?"; bb expr substr abcdef -1 3; echo "rc=$?"; bb expr substr abcdef x 3; echo "rc=$?"; bb expr substr abcdef 2 y; echo "rc=$?"
## expr substr large
bb expr substr abcdef 2 9223372036854775807; bb expr substr abcdef 1 9223372036854775807; bb expr substr abcdef 9223372036854775807 1; echo "rc=$?"
## expr substr missing args
bb expr substr abc; echo "rc=$?"; bb expr substr abc 1; echo "rc=$?"; bb expr substr; echo "rc=$?"
## expr index
bb expr index abcdef cd; bb expr index abcdef xyz; echo "rc=$?"; bb expr index abcdef f; bb expr index abcdef ''; echo "rc=$?"; bb expr index '' abc; echo "rc=$?"; bb expr index abcabc cb; bb expr index hello lo
## expr index missing args
bb expr index abc; echo "rc=$?"; bb expr index; echo "rc=$?"
## expr length
bb expr length abcdef; bb expr length ''; echo "rc=$?"; bb expr length 12345; bb expr length 'a b c'; bb expr length length; bb expr length; echo "rc=$?"
## expr length of expression
bb expr length '(' abc ')'; bb expr length 1 + 2
## expr length multibyte counts bytes
bb expr length 'héllo'; bb expr length '日本'
## expr quote
bb expr quote length; bb expr quote match; bb expr quote '+'; bb expr quote; echo "rc=$?"; bb expr quote ')'; bb expr quote '|'; echo "rc=$?"
## expr keywords as operands without quote
bb expr length + 1; bb expr 1 + length 5; bb expr substr; echo "rc=$?"
## expr bare operator words
bb expr '+'; echo "rc=$?"; bb expr '*'; echo "rc=$?"; bb expr 1 +; echo "rc=$?"; bb expr + 1; echo "rc=$?"; bb expr 1 2; echo "rc=$?"; bb expr 1 2 3; echo "rc=$?"
## expr non-numeric arithmetic
bb expr a + 1; echo "rc=$?"; bb expr 1 + a; echo "rc=$?"; bb expr 1 + ''; echo "rc=$?"; bb expr '' + 1; echo "rc=$?"; bb expr 1.5 + 1; echo "rc=$?"; bb expr 0x10 + 1; echo "rc=$?"; bb expr '1 ' + 1; echo "rc=$?"; bb expr ' 1' + 1; echo "rc=$?"
## expr division by zero
bb expr 1 / 0; echo "rc=$?"; bb expr 1 % 0; echo "rc=$?"; bb expr 0 / 0; echo "rc=$?"; bb expr 1 / '' ; echo "rc=$?"
## expr large numbers
bb expr 9223372036854775807 + 0; bb expr 9223372036854775807 - 1; bb expr -9223372036854775808 + 0; bb expr 9223372036854775808 + 0; bb expr 99999999999999999999 + 0; bb expr -99999999999999999999 + 0
## expr overflow wraps
bb expr 9223372036854775807 + 1; bb expr -9223372036854775808 - 1; bb expr 9223372036854775807 '*' 2; bb expr 4294967296 '*' 4294967296; bb expr 3037000500 '*' 3037000500
## expr big division
bb expr 9223372036854775807 / 3; bb expr 9223372036854775807 % 1000; bb expr -9223372036854775808 / 2; bb expr -9223372036854775808 % 7
## expr plus and whitespace numbers
bb expr +5 + 1; bb expr ' 5' + 1; bb expr '-5' + 1; bb expr '--5' + 1; echo "rc=$?"; bb expr '+-5' + 1; echo "rc=$?"; bb expr '5 5' + 1; echo "rc=$?"
## expr leading zeros and octal-looking
bb expr 010 + 1; bb expr 0010 = 10; bb expr 08 + 1
## expr result string kept
bb expr abc; bb expr 'a b'; bb expr '-n'; bb expr '--'; echo "rc=$?"; bb expr '-- 5'
## expr no arguments
bb expr; echo "rc=$?"
## expr option-like args
bb expr --help; echo "rc=$?"; bb expr -x; echo "rc=$?"; bb expr --version; echo "rc=$?"
## expr -- is an operand
bb expr -- 5; echo "rc=$?"; bb expr 5 -- ; echo "rc=$?"
## expr compare numeric strings as numbers
bb expr 10 '>' 9; bb expr 010 = 10; bb expr 1.0 = 1; bb expr 1e1 = 10; bb expr ' 10' '>' 9
## expr compare string result with number
bb expr abc : 'a\(.\)' = b; bb expr 5 '<' 10 = 1
## expr compare strings with bytes above 127
bb expr "$(printf '\377')" '>' a; bb expr "$(printf '\200')" '<' "$(printf '\201')"
## expr nested parentheses
bb expr '(' '(' 1 + 2 ')' '*' '(' 3 + 4 ')' ')' / 3; bb expr '(' 1 '|' 0 ')' '&' '(' 2 '|' 0 ')'
## expr paren as operand to colon
bb expr '(' abc ')' : 'a'; bb expr abc : '(' ; echo "rc=$?"
## expr or returns first non-null as is
bb expr 0 '|' abc; bb expr '' '|' 0; echo "rc=$?"; bb expr abc '|' 0; bb expr 5 '|' 0
## expr and returns first operand
bb expr abc '&' 5; bb expr 5 '&' abc; bb expr 3 '&' 4 '&' 5
## expr to /dev/full
bb expr 5 > /dev/full; echo "rc=$?"
## expr exit status null result
bb expr 0 '|' 0; echo "rc=$?"; bb expr 1 = 2; echo "rc=$?"; bb expr 1 = 1; echo "rc=$?"
