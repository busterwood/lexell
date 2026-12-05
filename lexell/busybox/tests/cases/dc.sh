## dc add sub
bb dc -e '1 2+p 5 3-p 0.5 0.25+p _3 _3-p'
## dc multiply
bb dc -e '3 4*p 123456789 987654321*p 0.1 0.1*p _5 5*p'
## dc divide and scale
bb dc -e '10 3/p 5k 10 3/p 10 3/p 0k _10 3/p 20k 22 7/p'
## dc modulus
bb dc -e '10 3%p _10 3%p 10 _3%p 2k 10.5 3%p'
## dc divmod
bb dc -e '17 5~f c 2k 17.5 5~f'
## dc power
bb dc -e '2 10^p 2 _2^p 3k 2 _2^p _2 3^p 2 0^p 10 30^p'
## dc modexp
bb dc -e '4 13 497|p 2 10 1000|p 3 0 7|p'
## dc modexp errors
bb dc -e '4 13 0|p'; echo "rc=$?"
## dc modexp non-integer
bb dc -e '4.5 13 7|p'; echo "rc=$?"
## dc modexp negative exponent
bb dc -e '4 _3 7|p'; echo "rc=$?"
## dc sqrt
bb dc -e '16vp 10k 2vp 0vp 0.25vp'
## dc sqrt negative
bb dc -e '_4vp'; echo "rc=$?"
## dc print forms
bb dc -e '1 2 3 p n 10P f'
## dc n prints without newline
bb dc -e '5n 6n 7p'
## dc P prints bytes
bb dc -e '65P 10P 256P 72 105 10 3 R f' | od -c | head -3
## dc P with big number
bb dc -e '4276803P' | od -c | head -3
## dc P with fraction
bb dc -e '65.5P 10P' | od -c | head -3
## dc P with negative
bb dc -e '_65P' | od -c | head -3
## dc f print stack
bb dc -e '1 2 3f'
## dc c clear
bb dc -e '1 2 3cf z p'; echo "rc=$?"
## dc d duplicate r swap
bb dc -e '1 2 d f r f'
## dc z stack depth
bb dc -e 'z p 1 2 z p'
## dc Z length
bb dc -e '12345Zp 0Zp 0.001Zp 123.456Zp [abc]Zp'
## dc X scale of number
bb dc -e '1.25Xp 100Xp 0.000Xp'
## dc k K i I o O
bb dc -e '5k Kp 16i Ip A 10 + p 10i 2o Op 100 p'
## dc i bad base
bb dc -e '1i'; echo "rc=$?"
## dc i high base
bb dc -e '37i'; echo "rc=$?"
## dc i base 36
bb dc -e '36i Z p'; echo "rc=$?"
## dc o bad base
bb dc -e '1o'; echo "rc=$?"
## dc o high
bb dc -e '1000o'; echo "rc=$?"
## dc o hex
bb dc -e '16o 255p 256p 0.5p _255p'
## dc o 100
bb dc -e '100o 12345p 99p 100p 1.5p'
## dc o binary fractions
bb dc -e '2o 5.75p 10k 1 3/p'
## dc k bad
bb dc -e '_1k'; echo "rc=$?"
## dc k huge
bb dc -e '4294967296k'; echo "rc=$?"
## dc k at max
bb dc -e '4294967295k Kp'; echo "rc=$?"
## dc ibase digits above base
bb dc -e '3i 99p 10i 16i ZZ p'
## dc negative numbers
bb dc -e '_5 p _5 _5* p _0.5 p _0 p'
## dc negative with minus sign unary
bb dc -e '5 3 - p 3 5 - p'
## dc number formats
bb dc -e '.5p 5.p 0.p 000123p 1.000p .0p'
## dc registers
bb dc -e '5sa 6sb la lb + p la p'
## dc registers stack
bb dc -e '1Sa 2Sa 3Sa La p La p La p'
## dc registers mixed
bb dc -e '1sa 2Sa La p la p'
## dc register empty
bb dc -e 'la p'
## dc register empty pop
bb dc -e 'La p'; echo "rc=$?"
## dc register push no value
bb dc -e 'Sa'; echo "rc=$?"
## dc register store no value
bb dc -e 'sa'; echo "rc=$?"
## dc arrays
bb dc -e '5 0:a 6 1:a 0;a p 1;a p 2;a p'
## dc arrays big index
bb dc -e '7 100:a 100;a p'
## dc arrays negative index
bb dc -e '7 _1:a'; echo "rc=$?"
## dc arrays huge index
bb dc -e '7 2147483648:a'; echo "rc=$?"
## dc arrays and registers separate
bb dc -e '3sa 4 0:a la p 0;a p'
## dc arrays fraction index
bb dc -e '7 1.9:a 1;a p'
## dc array load no index
bb dc -e '0;a p'
## dc array load missing arg
bb dc -e ';a'; echo "rc=$?"
## dc strings
bb dc -e '[hello]p [world]n 10P'
## dc strings with brackets
bb dc -e '[a[b]c]p'
## dc strings nested unbalanced
bb dc -e '[a[b]p'; echo "rc=$?"
## dc string escape backslash
bb dc -e '[a\]b]p'
## dc string print n
bb dc -e '[abc]n [def]n'
## dc empty string
bb dc -e '[]p' | od -c | head -3
## dc empty string n
bb dc -e '[]n' | od -c | head -3
## dc string a ascii
bb dc -e '97a p 65 a p 256 97+ a p [xyz]a p _1 a p'
## dc string a empty
bb dc -e '[]a p' | od -c | head -3
## dc string a zero
bb dc -e '0a p' | od -c | head -3
## dc string a repeated
bb dc -e '97a 97a f'
## dc string length Z
bb dc -e '[hello]Zp []Zp'
## dc string X
bb dc -e '[hello]Xp'; echo "rc=$?"
## dc string arithmetic wrong type
bb dc -e '[a] 1 +p'; echo "rc=$?"
## dc string arithmetic wrong type 2
bb dc -e '1 [a] +p'; echo "rc=$?"
## dc string into register
bb dc -e '[hello]sa la p la n 10P'
## dc string push register
bb dc -e '[one]Sa [two]Sa La p La p'
## dc string register overwritten with number
bb dc -e '[abc]sa 5sa la p'
## dc string register leaves on stack with S
bb dc -e '[abc]Sa f'
## dc x execute
bb dc -e '[40 2 +] x p'
## dc x on number
bb dc -e '5x p'
## dc x nested
bb dc -e '[[1 2+p]x 4p]x'
## dc x with register macro
bb dc -e '[2 *]sa 5 lax p'
## dc x recursion loop
bb dc -e '[d 1 - d 0 <a]sa 5 lax f'
## dc x loop with print
bb dc -e '5 [d p 1 - d 0 <a]sa lax'
## dc x factorial
bb dc -e '[d 1 =e d 1 - lf x *]sf [1 +]se 1 5 lfx p' ; echo "rc=$?"
## dc comparison greater
bb dc -e '[[yes]p]sa 5 3 >a 3 5 >a'
## dc comparison less
bb dc -e '[[yes]p]sa 5 3 <a 3 5 <a'
## dc comparison equal
bb dc -e '[[yes]p]sa 5 5 =a 5 6 =a'
## dc comparison not
bb dc -e '[[yes]p]sa 5 5 !=a 5 6 !=a 5 3 !>a 3 5 !>a 5 3 !<a 3 5 !<a'
## dc comparison with else
bb dc -e '[[yes]p]sa [[no]p]sb 5 3 >a eb 3 5 >a eb'
## dc comparison else direct
bb dc -e '[[yes]p]sa [[no]p]sb 1 2 >aeb 2 1 >aeb'
## dc comparison register empty
bb dc -e '5 3 >a'; echo "rc=$?"
## dc comparison register number
bb dc -e '5sa 5 3 >a'; echo "rc=$?"
## dc comparison too few
bb dc -e '5 >a'; echo "rc=$?"
## dc ? reads stdin
echo '6 7 * p' | bb dc -e '?'
## dc ? one line only
printf '1 p\n2 p\n3 p\n' | bb dc -e '? ?'
## dc ? with eof
bb dc -e '? 5p' < /dev/null; echo "rc=$?"
## dc ? bad input
echo '1 +' | bb dc -e '?'; echo "rc=$?"
## dc ? bad token
echo '@' | bb dc -e '?'; echo "rc=$?"
## dc q quit
bb dc -e '1p q 2p'; echo "rc=$?"
## dc q inside macro
bb dc -e '[1p q 2p]x 3p'; echo "rc=$?"
## dc q two levels
bb dc -e '[[1p q 2p]x 3p]x 4p'; echo "rc=$?"
## dc Q quit levels
bb dc -e '[1p 2Q 2p]x 3p'; echo "rc=$?"
## dc Q 1
bb dc -e '[[1p 1Q 2p]x 3p]x 4p'; echo "rc=$?"
## dc Q too many
bb dc -e '[1p 5Q]x 3p'; echo "rc=$?"
## dc Q exact quits
bb dc -e '[1p 2Q]x 3p'; echo "rc=$?"
## dc Q no arg
bb dc -e 'Q'; echo "rc=$?"
## dc Q negative
bb dc -e '_1Q'; echo "rc=$?"
## dc Q string
bb dc -e '[a]Q'; echo "rc=$?"
## dc stack empty errors
bb dc -e '+'; echo "rc=$?"
## dc stack one operand
bb dc -e '1+'; echo "rc=$?"
## dc p empty
bb dc -e 'p'; echo "rc=$?"
## dc d empty
bb dc -e 'd'; echo "rc=$?"
## dc r one
bb dc -e '1r'; echo "rc=$?"
## dc a empty
bb dc -e 'a'; echo "rc=$?"
## dc v empty
bb dc -e 'v'; echo "rc=$?"
## dc Z empty
bb dc -e 'Z'; echo "rc=$?"
## dc X empty
bb dc -e 'X'; echo "rc=$?"
## dc x empty
bb dc -e 'x'; echo "rc=$?"
## dc k empty
bb dc -e 'k'; echo "rc=$?"
## dc ! as not
bb dc -e '0 !p'; echo "rc=$?"
## dc ! numeric not
bb dc -e '5!p'; echo "rc=$?"
## dc divide by zero
bb dc -e '1 0/p'; echo "rc=$?"
## dc mod by zero
bb dc -e '1 0%p'; echo "rc=$?"
## dc divmod by zero
bb dc -e '1 0~p'; echo "rc=$?"
## dc unknown character
bb dc -e '@'; echo "rc=$?"
## dc unknown lowercase
bb dc -e 'y'; echo "rc=$?"
## dc unknown uppercase
bb dc -e 'H'; echo "rc=$?"
## dc error continues in later -e? exits
bb dc -e '+' -e '1p'; echo "rc=$?"
## dc multiple -e
bb dc -e '1' -e '2' -e '+p'
## dc -e and script file
printf '1 p\n' > s.dc
bb dc -e '5p' s.dc < /dev/null; echo "rc=$?"
## dc file then no stdin
printf '1 2 + p\n' > s.dc
bb dc s.dc < /dev/null; echo "rc=$?"
## dc file plus stdin ignored
printf '1 2 + p\n' > s.dc
echo '9p' | bb dc s.dc; echo "rc=$?"
## dc -f file
printf '3 4 * p\n' > s.dc
bb dc -f s.dc; echo "rc=$?"
## dc -f then -e
printf '3 4 * p\n' > s.dc
bb dc -f s.dc -e 'p' ; echo "rc=$?"
## dc -e then -f order
printf 'p\n' > s.dc
bb dc -e '8' -f s.dc -e 'p'; echo "rc=$?"
## dc -f missing
bb dc -f nonexistent; echo "rc=$?"
## dc file missing
bb dc nonexistent; echo "rc=$?"
## dc -f dash
printf '5p\n' | bb dc -f - ; echo "rc=$?"
## dc two files
printf '1\n' > a.dc
printf '2 + p\n' > b.dc
bb dc a.dc b.dc < /dev/null
## dc file error message has name and line
printf '1 p\n\n+\n' > e.dc
bb dc e.dc < /dev/null; echo "rc=$?"
## dc file syntax error has name and line
printf '1 p\n\n@\n' > e.dc
bb dc e.dc < /dev/null; echo "rc=$?"
## dc stdin default
echo '2 3 + p' | bb dc; echo "rc=$?"
## dc stdin multiple lines
printf '1\n2\n+\np\n' | bb dc
## dc stdin error
printf '1\n+\n' | bb dc; echo "rc=$?"
## dc stdin empty
bb dc < /dev/null; echo "rc=$?"
## dc stdin no newline
printf '5p' | bb dc
## dc stdin illegal char
printf '5p\001\n' | bb dc; echo "rc=$?"
## dc -x extended registers
bb dc -x -e '5 sfoo lfoo p'
## dc -x register with space
bb dc -x -e '5 s foo l foo p'
## dc -x array
bb dc -x -e '5 0:abc 0;abc p'
## dc no -x multi-char register
bb dc -e '5 sfoo lfoo p'; echo "rc=$?"
## dc -x register newline
printf '5 s\nfoo l foo p\n' | bb dc -x; echo "rc=$?"
## dc -x with x options
bb dc -x -e '[hi]p'
## dc invalid option
bb dc -z; echo "rc=$?"
## dc missing option arg
bb dc -e; echo "rc=$?"
## dc --help
bb dc --help; echo "rc=$?"
## dc DC_LINE_LENGTH
DC_LINE_LENGTH=20 bb dc -e '2 100^p 123456789012345678901234567890p'
## dc DC_LINE_LENGTH 1
DC_LINE_LENGTH=1 bb dc -e '2 100^p'
## dc DC_LINE_LENGTH 0
DC_LINE_LENGTH=0 bb dc -e '2 100^p'
## dc line wrap default
bb dc -e '2 300^p 10 200^p'
## dc line wrap hex
DC_LINE_LENGTH=10 bb dc -e '16o 2 100^p'
## dc line wrap o100
DC_LINE_LENGTH=12 bb dc -e '100o 2 100^p'
## dc print negative wrap
DC_LINE_LENGTH=5 bb dc -e '_123456789p'
## dc long string print n wrap
DC_LINE_LENGTH=5 bb dc -e '[hello world]n 1234567890p'
## dc string with escapes
bb dc -e '[a\nb]p [a\tb]p'
## dc string escapes as is
bb dc -e '[a\\b]p'
## dc comment
bb dc -e '1 # comment
2+p'
## dc comment in file
printf '1 # a comment p\n2 + p\n' > c.dc
bb dc c.dc < /dev/null
## dc whitespace
bb dc -e '  1	  2   +   p  '
## dc newline in -e
bb dc -e '1
2
+
p'
## dc scale effects
bb dc -e '3k 1 3/p 2 3*p 1.5 1.5*p 6k 1.5 1.5*p'
## dc scale of ops
bb dc -e '2k 1.234 1+p 1.234 1.234*p 1.234 1/p 3 2^p'
## dc big numbers
bb dc -e '99999999999999999999 99999999999999999999*p 2 200^p 10 50^1-p'
## dc big division
bb dc -e '50k 1 7/p 355 113/p'
## dc fractional division
bb dc -e '10k 0.5 0.25/p 1.5 0.3/p _1 3/p'
## dc many numbers
bb dc -e '1 2 3 4 5 + + + + p'
## dc 0 results
bb dc -e '5 5 - p 0 p 0.0 p _0.0 p'
## dc exponent errors
bb dc -e '2 99999999999^p'; echo "rc=$?"
## dc exponent fraction
bb dc -e '3k 2 2.5^p'
## dc register recursion
bb dc -e '[d 0 =z d 1 - lfx *]sf [1 +]sz 6 lfx p' ; echo "rc=$?"
## dc stack ops in macros
bb dc -e '[1 2 3]x f'
## dc macro in register containing numbers
bb dc -e '[3 4 *]sa lax p'
## dc macro modifies stack
bb dc -e '1 [2 +]x p'
## dc x of register value
bb dc -e '[2 3 *]sa la x p'
## dc string stored loaded twice
bb dc -e '[abc]sa la la f'
## dc ascii of multi-char string
bb dc -e '[hello]a p'
## dc ascii of number mod 256
bb dc -e '353 a p'
## dc ascii negative
bb dc -e '_97 a p'; echo "rc=$?"
## dc ascii of fraction
bb dc -e '97.9 a p'; echo "rc=$?"
## dc dup of string
bb dc -e '[abc] d f'
## dc swap strings
bb dc -e '[abc] 5 r f'
## dc stack len after ops
bb dc -e '1 2 3 + z p'
## dc print string number mix
bb dc -e '[a] 1 [b] 2 f'
## dc r on strings
bb dc -e '[a] [b] r p p'
## dc registers hold strings and numbers separately
bb dc -e '[str]sa 5sb la lb f'
## dc array register separate from var
bb dc -e '1sa 2 0:a la p 0;a p'
## dc array element reuse
bb dc -e '1 0:a 2 0:a 0;a p'
## dc array holds numbers only
bb dc -e '[x] 0:a'; echo "rc=$?"
## dc store to array needs index
bb dc -e '5 :a'; echo "rc=$?"
## dc ibase affects constants at read time
bb dc -e '16i FF p 10i 10 p'
## dc obase affects print only
bb dc -e '2o 5 3 + p 10o 5 3 + p'
## dc z with registers
bb dc -e '1sa 2sb z p'
## dc quit without clean exit code
bb dc -e '5 q'; echo "rc=$?"
## dc q at top with stack
bb dc -e '5p q'; echo "rc=$?"
## dc nested x with q
bb dc -e '[[q]x 7p]x 8p'; echo "rc=$?"
## dc interactive flag in script file with no args
printf '5p\n' | bb dc -x; echo "rc=$?"
## dc exec string conditional bad type
bb dc -e '5sa 1 2 >a'; echo "rc=$?"
## dc exec string with syntax error
bb dc -e '[@]x'; echo "rc=$?"
## dc exec string with stack error
bb dc -e '[+]x'; echo "rc=$?"
## dc exec string result
bb dc -e '[1 2 +]x p'
## dc stdin ? in script file
printf '? p\n' > q.dc
echo 42 | bb dc q.dc; echo "rc=$?"
## dc number with exponent letters
bb dc -e '1e3p'; echo "rc=$?"
## dc uppercase hex digits in decimal base
bb dc -e 'Ap 10i Ap'; echo "rc=$?"
## dc lowercase hex digits are commands
bb dc -e 'a p'; echo "rc=$?"
## dc pop with s and stack reuse
bb dc -e '1 2 3 sa sb sc lc lb la f'
## dc deep stack
bb dc -e '[1+d 20000 >a]sa 0 lax p'
## dc loop performance
bb dc -e '0 [1+ d 30000 >a]sa lax p'
## dc ascii a creates string function
bb dc -e '[1]sa 65 a x p'; echo "rc=$?"
## dc string with newline
bb dc -e '[a
b]p'
## dc P of string
bb dc -e '[abc]P 10P'
## dc P empty string
bb dc -e '[]P' | od -c | head -2
## dc n empty string
bb dc -e '[]n 1p' | od -c | head -2
## dc f with strings only
bb dc -e '[a][b]f'
## dc comparison of string
bb dc -e '[a] 5 >a'; echo "rc=$?"
## dc modexp stack too few
bb dc -e '1 2|'; echo "rc=$?"
## dc divmod stack too few
bb dc -e '1~'; echo "rc=$?"
## dc modexp with strings
bb dc -e '[a] 2 3|'; echo "rc=$?"
## dc ~ with scale
bb dc -e '3k 7 2~f'
## dc ~ negative
bb dc -e '_7 2~f 7 _2~f'
## dc % with scale
bb dc -e '3k 7.5 2%p _7.5 2%p'
## dc ^ negative exponent with scale 0
bb dc -e '2 _2^p'
