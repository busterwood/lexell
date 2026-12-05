## bc addition and subtraction
bb bc <<< '1+2; 100-250; 0.5+0.25; -3-(-3); 99999999999999999999+1'
## bc multiplication
bb bc <<< '3*4; 123456789*987654321; 0.1*0.1; -5*5; 0*5; 1.5*-2'
## bc division and scale
printf 'scale=0\n10/3\nscale=5\n10/3\n-10/3\n1/7\nscale=20\n22/7\n' | bb bc
## bc modulus
printf '10%%3\n-10%%3\n10%%-3\nscale=2\n10.5%%3\n7%%0.3\n' | bb bc
## bc power
printf '2^10\n2^-2\nscale=4\n2^-2\n(-2)^3\n2^0\n0^0\n2^0.5\n10^30\n' | bb bc
## bc sqrt
printf 'sqrt(16)\nscale=10\nsqrt(2)\nsqrt(0)\nsqrt(0.25)\nsqrt(1000000)\n' | bb bc
## bc sqrt negative
printf 'sqrt(-4)\n' | bb bc; echo "rc=$?"
## bc length and scale builtins
printf 'length(12345)\nlength(0)\nlength(0.001)\nlength(123.456)\nscale(1.25)\nscale(100)\nscale(0.000)\n' | bb bc
## bc unary minus and precedence
bb bc <<< '-2^2; 2^3^2; -(1+2)*3; 2*-3; 1-2-3; 8/2/2; 2+3*4; (2+3)*4'
## bc comparisons
bb bc <<< '1<2; 2<1; 1<=1; 2>=3; 3==3; 3!=3; 1.0==1; -1<1'
## bc boolean operators
bb bc <<< '1&&1; 1&&0; 0||0; 0||5; !0; !5; !!3; (1<2)&&(2<3)'
## bc assignment operators
printf 'a=5\na\na+=3\na\na-=1\na\na*=2\na\na/=7\na\na%%=2\na\na^=10\na\n' | bb bc
## bc assignment as expression
bb bc <<< 'a=b=3; a+b; (a=4)+1; a'
## bc increment decrement
bb bc <<< 'a=1; a++; a; ++a; a--; a; --a; a; a++ + 1; b=a++; b; a'
## bc scale assignment effects
bb bc <<< 'scale=3; 1/3; scale; scale=0; 1/3; scale=1; scale'
## bc obase hex
printf 'obase=16\n255\n256\n0.5\n-255\n3735928559\n' | bb bc
## bc obase binary and fractions
printf 'obase=2\n10\n0.5\n5.75\nscale=10\n1/3\n' | bb bc
## bc obase above 16
printf 'obase=100\n12345\n99\n100\n1.5\nobase=1000\n999\n' | bb bc
## bc ibase
printf 'ibase=16\nFF\nA\n10\nibase=A\n10\nibase=2\n101\n' | bb bc
## bc ibase digits above base
printf 'ibase=3\n99\nibase=A\nibase=16\nZZ\n' | bb bc
## bc ibase and obase values
printf 'ibase\nobase\nibase=8\nibase\nobase=7\nobase\n' | bb bc
## bc bad ibase
printf 'ibase=1\n' | bb bc; echo "rc=$?"
## bc bad ibase high
printf 'ibase=37\n' | bb bc; echo "rc=$?"
## bc ibase 36 ok
printf 'ibase=36\n1\n' | bb bc; echo "rc=$?"
## bc bad obase
printf 'obase=1\n' | bb bc; echo "rc=$?"
## bc bad obase high
printf 'obase=1000\n' | bb bc; echo "rc=$?"
## bc bad scale negative
printf 'scale=-1\n' | bb bc; echo "rc=$?"
## bc bad scale huge
printf 'scale=4294967296\n' | bb bc; echo "rc=$?"
## bc big scale ok
printf 'scale=4294967295\nscale\n' | bb bc; echo "rc=$?"
## bc divide by zero
printf '1/0\n' | bb bc; echo "rc=$?"
## bc modulus by zero
printf '1%%0\n' | bb bc; echo "rc=$?"
## bc divide by zero in tty-less continues? no: stops
printf '1\n1/0\n2\n' | bb bc; echo "rc=$?"
## bc last
printf '5\n.\n. + 1\nlast\nlast*2\n' | bb bc
## bc variables and arrays
bb bc <<< 'x=3; y=4; x*y; a[0]=1; a[1]=2; a[2]=a[0]+a[1]; a[2]; a[5]; a[1]++; a[1]'
## bc array element expressions
bb bc <<< 'i=2; a[i]=7; a[i*2]=9; a[2]+a[4]; a[i+1]'
## bc array index negative
printf 'a[-1]=3\n' | bb bc; echo "rc=$?"
## bc array index fraction
printf 'a[1.7]=3\na[1]\n' | bb bc; echo "rc=$?"
## bc array too long
printf 'a[2147483648]=1\n' | bb bc; echo "rc=$?"
## bc variable and array same name
bb bc <<< 'a=1; a[0]=2; a; a[0]'
## bc functions
bb bc <<'EOF'
define f(x) { return x*2 }
f(4)
f(f(3))
define g(a,b) { return a+b }
g(1,2)
define one() { return 1 }
one()
EOF
## bc recursion
bb bc <<'EOF'
define fact(n) {
  if (n <= 1) return 1
  return n * fact(n-1)
}
fact(1)
fact(10)
fact(30)
define fib(n) { if (n<2) return n; return fib(n-1)+fib(n-2) }
fib(15)
EOF
## bc auto variables
bb bc <<'EOF'
x = 100
define f(n) {
  auto x, i
  x = n
  for (i = 0; i < 3; i++) x += i
  return x
}
f(10)
x
EOF
## bc auto arrays
bb bc <<'EOF'
define f(n) {
  auto a[], i
  for (i = 0; i < n; i++) a[i] = i * i
  return a[n-1]
}
f(5)
EOF
## bc array parameters
bb bc <<'EOF'
define s(a[], n) {
  auto i, t
  for (i = 0; i < n; i++) t += a[i]
  return t
}
a[0]=1; a[1]=2; a[2]=3
s(a[], 3)
EOF
## bc array parameter by value
bb bc <<'EOF'
define m(a[]) { a[0] = 99; return a[0] }
a[0] = 1
m(a[])
a[0]
EOF
## bc array reference parameter
bb bc <<'EOF'
define m(*a[]) { a[0] = 99; return a[0] }
a[0] = 1
m(a[])
a[0]
EOF
## bc reference passed on
bb bc <<'EOF'
define inner(*a[]) { a[1] = 5 }
define outer(*b[]) { inner(b[]); return b[1] }
c[1] = 2
outer(c[])
c[1]
EOF
## bc void functions
bb bc <<'EOF'
define void p(x) { print x, "\n" }
p(5)
p(6)
EOF
## bc void function result in expression
bb bc <<'EOF'
define void p(x) { x }
1 + p(5)
EOF
## bc void as name still variable
bb bc <<< 'void=3; void+1'
## bc function with no return
bb bc <<'EOF'
define f(x) { x }
f(5)
f(6) + 1
EOF
## bc return with parens only warning
bb bc -w <<'EOF'
define f(x) { return x }
f(3)
EOF
## bc return no value
bb bc <<'EOF'
define f(x) { if (x) return; return 7 }
f(1)
f(0)
EOF
## bc undefined function
printf 'f(1)\n' | bb bc; echo "rc=$?"
## bc wrong number of args
printf 'define f(x){return x}\nf(1,2)\n' | bb bc; echo "rc=$?"
## bc too few args
printf 'define f(x,y){return x}\nf(1)\n' | bb bc; echo "rc=$?"
## bc redefine function
bb bc <<'EOF'
define f(x) { return 1 }
f(0)
define f(x) { return 2 }
f(0)
EOF
## bc function name same as variable
bb bc <<'EOF'
f = 5
define f(x) { return x + f }
f(1)
f
EOF
## bc function call result with array arg mismatch
printf 'define f(a[]){return 1}\nx=1\nf(x)\n' | bb bc; echo "rc=$?"
## bc scalar given for array param mismatch 2
printf 'define f(x){return 1}\na[0]=1\nf(a[])\n' | bb bc; echo "rc=$?"
## bc duplicate param
printf 'define f(x,x){return 1}\n' | bb bc; echo "rc=$?"
## bc if else
bb bc <<'EOF'
if (1) 10
if (0) 10 else 20
if (0) 10 else if (0) 20 else 30
if (1) { 1; 2 } else { 3 }
if (1 > 2) 5
EOF
## bc if else with newline
bb bc <<'EOF'
if (0)
  1
else
  2
EOF
## bc while
bb bc <<'EOF'
i = 0
while (i < 5) { i; i++ }
while (i > 0) i--
i
EOF
## bc for
bb bc <<'EOF'
for (i = 0; i < 5; i++) i
for (i = 10; i > 7; i -= 1) { i }
EOF
## bc for empty parts
bb bc <<'EOF'
i = 0
for (;;) { i++; if (i > 3) break }
i
for (i = 0; i < 3;) i++
i
EOF
## bc for empty parts with -w
bb bc -w <<'EOF'
for (;;) break
for (i=0;;i++) break
for (;i<2;) i++
EOF
## bc break and continue
bb bc <<'EOF'
for (i = 0; i < 10; i++) { if (i % 2) continue; if (i > 6) break; i }
i = 0
while (1) { i++; if (i == 3) continue; if (i > 5) break; i }
EOF
## bc break outside loop
printf 'break\n' | bb bc; echo "rc=$?"
## bc nested loops
bb bc <<'EOF'
for (i = 0; i < 3; i++) for (j = 0; j < 3; j++) if (j == 2) break else i*10+j
EOF
## bc print
bb bc <<'EOF'
print "hello\n"
print 1, 2, "\n"
print "a", "b", 3+4, "\n"
x = 5
print x
print "\n"
EOF
## bc print escapes
bb bc <<'EOF'
print "a\tb\n"
print "q\\q\n"
print "bell\a|\n"
print "\e|\n"
print "x\qy\n"
print "a\
b\n"
EOF
## bc string statement
bb bc <<'EOF'
"hello"
"multi
line"
"x"; "y"
EOF
## bc string with quote chars
bb bc <<'EOF'
"it's # not a comment /* nor this */"
EOF
## bc comments
bb bc <<'EOF'
1 /* a comment */ + 2
# line comment
3 # trailing
/* multi
line */
4
EOF
## bc unterminated comment
printf '1\n/* never closed\n' | bb bc; echo "rc=$?"
## bc unterminated string
printf '"never closed\n' | bb bc; echo "rc=$?"
## bc line continuation
bb bc <<'EOF'
1 + \
2
123\
456
EOF
## bc number formats
bb bc <<< '.5; 5.; 0.; 000123; 1.000; 00.100; .0; 1e3'
## bc long numbers wrap
bb bc <<< '2^300; 1/3; scale=100; 1/3; 10^200'
## bc BC_LINE_LENGTH
BC_LINE_LENGTH=20 bb bc <<< '2^100; 123456789012345678901234567890'
## bc BC_LINE_LENGTH zero
BC_LINE_LENGTH=0 bb bc <<< '2^100'
## bc BC_LINE_LENGTH one
BC_LINE_LENGTH=1 bb bc <<< '2^100'
## bc BC_LINE_LENGTH garbage
BC_LINE_LENGTH=abc bb bc <<< '2^300'
## bc obase 16 wrap
BC_LINE_LENGTH=10 bb bc <<< 'obase=16; 2^100'
## bc obase 100 wrap
BC_LINE_LENGTH=12 bb bc <<< 'obase=100; 2^100'
## bc quit
printf '1\nquit\n2\n' | bb bc; echo "rc=$?"
## bc halt
printf '1\nhalt\n2\n' | bb bc; echo "rc=$?"
## bc halt in function
printf 'define f(){ halt }\n1\nf()\n2\n' | bb bc; echo "rc=$?"
## bc quit in if
printf 'if (1) quit\n2\n' | bb bc; echo "rc=$?"
## bc limits
bb bc <<< 'limits'
## bc limits in standard mode
bb bc -s <<< 'limits'; echo "rc=$?"
## bc read
printf '1+read()\n41\n7\n' | bb bc
## bc read twice
printf 'read()+read()\n3\n4\n' | bb bc
## bc read bad expression
printf 'read()\n1 2\n' | bb bc; echo "rc=$?"
## bc read syntax error
printf 'read()\n1 +\n' | bb bc; echo "rc=$?"
## bc read at eof
printf 'read()\n' | bb bc; echo "rc=$?"
## bc -l library functions
bb bc -l <<< 's(1); c(1); a(1); l(2); e(1); j(1, 2)'
## bc -l with scale
bb bc -l <<< 'scale=30; 4*a(1); e(2); l(10); s(3.14159)'
## bc -l negative args
bb bc -l <<< 's(-1); c(-1); a(-1); e(-1); l(0)'
## bc --mathlib long option
bb bc --mathlib <<< 'e(1)'
## bc -q
bb bc -q <<< '1+1'
## bc --quiet
bb bc --quiet <<< '1+1'
## bc -v
bb bc -v; echo "rc=$?"
## bc --version
bb bc --version; echo "rc=$?"
## bc invalid option
bb bc -z; echo "rc=$?"
## bc invalid long option
bb bc --nosuch; echo "rc=$?"
## bc --help
bb bc --help; echo "rc=$?"
## bc combined short options
bb bc -lq <<< 'e(1)'
## bc -s standard mode accepts posix
bb bc -s <<< '1+2; define f(x){return(x)}; f(2)'
## bc -s rejects non-posix keywords
printf 'halt\n' | bb bc -s; echo "rc=$?"
## bc -s rejects boolean operators
printf '1&&1\n' | bb bc -s; echo "rc=$?"
## bc -s rejects print
printf 'print 1\n' | bb bc -s; echo "rc=$?"
## bc -s rejects else
printf 'if (1) 1 else 2\n' | bb bc -s; echo "rc=$?"
## bc -s rejects empty for
printf 'for(;;) break\n' | bb bc -s; echo "rc=$?"
## bc -s rejects multichar names
printf 'abc=1\n' | bb bc -s; echo "rc=$?"
## bc -s rejects void
printf 'define void f(){}\n' | bb bc -s; echo "rc=$?"
## bc -s rejects return without parens
printf 'define f(){return 1}\n' | bb bc -s; echo "rc=$?"
## bc -s rejects comment hash
printf '1 # c\n' | bb bc -s; echo "rc=$?"
## bc -s rejects strings in expressions
printf '"x"\n' | bb bc -s; echo "rc=$?"
## bc -s rejects references
printf 'define f(*a[]){}\n' | bb bc -s; echo "rc=$?"
## bc -s rejects brace on next line
printf 'define f()\n{return(1)}\n' | bb bc -s; echo "rc=$?"
## bc -s comparison outside if
printf '1<2\n' | bb bc -s; echo "rc=$?"
## bc -s two comparisons in condition
printf 'if (1<2<3) 1\n' | bb bc -s; echo "rc=$?"
## bc -w warns but continues
bb bc -w <<'EOF'
halt
1
EOF
echo "rc=$?"
## bc -w warnings list
bb bc -w <<'EOF'
print "x\n"
a = 1 && 2
if (1) 1 else 2
abc = 3
b[0] = abc
define void f() { }
define g(*a[]) { return 1 }
1 < 2
last
EOF
echo "rc=$?"
## bc -w comment hash
bb bc -w <<'EOF'
1 # comment
EOF
## bc POSIXLY_CORRECT
POSIXLY_CORRECT=1 bb bc <<< 'abc=1'; echo "rc=$?"
## bc BC_ENV_ARGS
BC_ENV_ARGS='-l -q' bb bc <<< 'e(1)'
## bc BC_ENV_ARGS with spaces and quiet
BC_ENV_ARGS='  -q   -s ' bb bc <<< 'halt'; echo "rc=$?"
## bc BC_ENV_ARGS files
printf '1+1\n' > envf.bc
BC_ENV_ARGS='envf.bc' bb bc <<< '5'; echo "rc=$?"
## bc file argument
printf '1+2\nx=5\nx*x\n' > a.bc
bb bc a.bc < /dev/null
## bc file then stdin
printf 'x=5\n' > a.bc
bb bc a.bc <<< 'x+1'
## bc two files
printf 'define f(x){return x*2}\n' > a.bc
printf 'f(21)\n' > b.bc
bb bc a.bc b.bc < /dev/null
## bc missing file
bb bc nonexistent.bc < /dev/null; echo "rc=$?"
## bc directory as file
mkdir d
bb bc d < /dev/null; echo "rc=$?"
## bc error in file shows name and line
printf '1\n2\n1 +* 2\n' > e.bc
bb bc e.bc < /dev/null; echo "rc=$?"
## bc error in second line of file bad token
printf 'x=1\n\n\n)\n' > e.bc
bb bc e.bc < /dev/null; echo "rc=$?"
## bc error at runtime in file
printf '1\n2/0\n3\n' > e.bc
bb bc e.bc < /dev/null; echo "rc=$?"
## bc error stdin no file prefix
printf '1\n)\n' | bb bc; echo "rc=$?"
## bc syntax error bad expression
printf '1 +\n' | bb bc; echo "rc=$?"
## bc syntax error missing paren
printf '(1+2\n' | bb bc; echo "rc=$?"
## bc syntax error extra paren
printf '1+2)\n' | bb bc; echo "rc=$?"
## bc syntax error two numbers
printf '1 2\n' | bb bc; echo "rc=$?"
## bc syntax error bad assignment
printf '1=2\n' | bb bc; echo "rc=$?"
## bc syntax error bad assignment expr
printf '(a+1)=2\n' | bb bc; echo "rc=$?"
## bc syntax error bad increment
printf '1++\n' | bb bc; echo "rc=$?"
## bc syntax error double incdec
printf 'a=1\na++++\n' | bb bc; echo "rc=$?"
## bc syntax error unknown character
printf '1 @ 2\n' | bb bc; echo "rc=$?"
## bc syntax error dollar
printf '$\n' | bb bc; echo "rc=$?"
## bc syntax error lone ampersand
printf '1 & 2\n' | bb bc; echo "rc=$?"
## bc syntax error lone pipe
printf '1 | 2\n' | bb bc; echo "rc=$?"
## bc syntax error bad function def
printf 'define f(x\n' | bb bc; echo "rc=$?"
## bc syntax error define without name
printf 'define (x){}\n' | bb bc; echo "rc=$?"
## bc syntax error define no brace
printf 'define f(x) return 1\n' | bb bc; echo "rc=$?"
## bc syntax error return outside function
printf 'return 1\n' | bb bc; echo "rc=$?"
## bc syntax error auto outside function
printf 'auto x\n' | bb bc; echo "rc=$?"
## bc syntax error auto not first
printf 'define f(){ 1; auto x; }\n' | bb bc; echo "rc=$?"
## bc syntax error bad auto
printf 'define f(){ auto 1 }\n' | bb bc; echo "rc=$?"
## bc syntax error if without paren
printf 'if 1 1\n' | bb bc; echo "rc=$?"
## bc syntax error while without paren
printf 'while 1 break\n' | bb bc; echo "rc=$?"
## bc syntax error if without statement
printf 'if (1)\n\n' | bb bc; echo "rc=$?"
## bc syntax error else without statement
printf 'if (0) 1 else\n\n' | bb bc; echo "rc=$?"
## bc syntax error for missing semicolon
printf 'for (i=0; i<3) i\n' | bb bc; echo "rc=$?"
## bc syntax error bad statement terminator
printf 'if (1) 1 2\n' | bb bc; echo "rc=$?"
## bc syntax error unclosed brace
printf '{ 1\n' | bb bc; echo "rc=$?"
## bc syntax error stray brace
printf '}\n' | bb bc; echo "rc=$?"
## bc syntax error length without paren
printf 'length 5\n' | bb bc; echo "rc=$?"
## bc syntax error sqrt empty
printf 'sqrt()\n' | bb bc; echo "rc=$?"
## bc syntax error scale paren
printf 'scale(\n' | bb bc; echo "rc=$?"
## bc syntax error read args
printf 'read(1)\n' | bb bc; echo "rc=$?"
## bc syntax error array without index
printf 'a[]\n' | bb bc; echo "rc=$?"
## bc syntax error array bracket
printf 'a[1\n' | bb bc; echo "rc=$?"
## bc syntax error call bad args
printf 'define f(x){return x}\nf(1,)\n' | bb bc; echo "rc=$?"
## bc syntax error nested define
printf 'define f(){ define g(){} }\n' | bb bc; echo "rc=$?"
## bc syntax error reference to scalar
printf 'define f(*a){return 1}\n' | bb bc; echo "rc=$?"
## bc syntax error comma
printf '1,2\n' | bb bc; echo "rc=$?"
## bc syntax error bad bool not
printf '1 ! 2\n' | bb bc; echo "rc=$?"
## bc syntax error double not wrong
printf '!\n' | bb bc; echo "rc=$?"
## bc syntax error keyword as variable
printf 'if=1\n' | bb bc; echo "rc=$?"
## bc illegal character in input
printf '1\001\n' | bb bc; echo "rc=$?"
## bc illegal high character
printf '1\200\n' | bb bc; echo "rc=$?"
## bc nul in input is skipped
printf '1\0+2\n' | bb bc; echo "rc=$?"
## bc illegal character in file
printf '1\n\001\n' > bin.bc
bb bc bin.bc < /dev/null; echo "rc=$?"
## bc no trailing newline
printf '1+2' | bb bc; echo "rc=$?"
## bc empty input
bb bc < /dev/null; echo "rc=$?"
## bc only newlines and spaces
printf '\n\n  \n' | bb bc; echo "rc=$?"
## bc semicolons
bb bc <<< '1;2;;3;'
## bc crlf input
printf '1+2\r\n3\r\n' | bb bc; echo "rc=$?"
## bc tab and spaces
printf '\t1 \t+\t 2\n' | bb bc
## bc negative zero
bb bc <<< '-0; 0*-1; -0.0; 0 - 0'
## bc large exponent
bb bc <<< '2^1000' | head -c 200; echo
## bc exponent too big
printf '2^99999999999\n' | bb bc; echo "rc=$?"
## bc exponent fraction
printf 'scale=3\n2^2.5\n' | bb bc; echo "rc=$?"
## bc exponent negative and fraction
printf 'scale=3\n(-8)^(1/3)\n' | bb bc; echo "rc=$?"
## bc big multiply
bb bc <<< '(10^50+1)*(10^50-1); 99999999999999999999*99999999999999999999'
## bc big divide precision
bb bc <<< 'scale=50; 1/7; 355/113; 10^40/3'
## bc division of fractions
bb bc <<< 'scale=10; 0.5/0.25; 1.5/0.3; 0.001/0.003; -1/3'
## bc modulus with scale
bb bc <<< 'scale=3; 10.123%3; -7%3; 7%-3; 5.5%2.5; 0%5; 3%5'
## bc scale of results
bb bc <<< 'scale=2; 1.234+1; 1.234*1; 1.234*1.234; 1.234/1; 3^2; 1.5^3; scale(1.5^3)'
## bc scale of multiplication
bb bc <<< 'scale=2; x=1.5*1.5; scale(x); scale=10; y=1.5*1.5; scale(y); scale=0; 1.5*1.5'
## bc sqrt of fractions and scale
bb bc <<< 'scale=0; sqrt(10); scale=3; sqrt(10); sqrt(0.01); sqrt(1.21); scale(sqrt(2))'
## bc length of expression
bb bc <<< 'scale=5; length(1/3); length(100); scale(1/3); length(1000000*1000000)'
## bc string and number mix output order
bb bc <<'EOF'
1
"a"
2
"b"
print "c", 3, "\n"
EOF
## bc output without newline then error
printf 'print "partial"\n1/0\n' | bb bc; echo "rc=$?"
## bc interleaved stdout stderr order
printf '1\n2\n1/0\n3\n' | bb bc 2>&1; echo "rc=$?"
## bc deep recursion
bb bc <<'EOF'
define f(n) { if (n == 0) return 0; return 1 + f(n-1) }
f(2000)
EOF
## bc loop performance
bb bc <<'EOF'
s = 0
for (i = 0; i < 20000; i++) s += i
s
EOF
## bc many statements per line
bb bc <<< 'a=1;b=2;c=a+b;c;a;b'
## bc braces and semicolons in block
bb bc <<< '{ a=1; b=2; a+b }'
## bc function body on same line
bb bc <<< 'define f(x){return(x+1)};f(1)'
## bc function brace on next line
bb bc <<'EOF'
define f(x)
{
  return (x + 1)
}
f(1)
EOF
## bc statements spanning lines inside braces
bb bc <<'EOF'
define f(x) {
  auto y

  y = x * 2

  return (y)
}
f(4)
EOF
## bc auto with several on separate lines
bb bc <<'EOF'
define f() {
  auto a, b[]
  a = 1
  b[0] = 2
  return a + b[0]
}
f()
EOF
## bc ibase inside function restores
bb bc <<'EOF'
define f(x) { auto b; b = ibase; ibase = 16; x = x + FF; ibase = b; return x }
f(1)
ibase
EOF
## bc constant parsed with ibase at execution time
bb bc <<'EOF'
ibase=16
define f() { return 10 }
ibase=A
f()
EOF
## bc obase non-integer
printf 'obase=2.5\nobase\n' | bb bc; echo "rc=$?"
## bc obase 10 large numbers decimal
bb bc <<< 'obase=10; 123456789012345678901234567890.123456789'
## bc negative numbers in other bases
bb bc <<< 'obase=16; -255; -0.5; scale=3; -1/3'
## bc fractions in other base
bb bc <<< 'scale=5; obase=3; 1/2; 1/3; 10/7'
## bc ibase fractions
bb bc <<< 'scale=5; ibase=2; 1.1; 0.01; ibase=16; A.8; 0.F'
## bc uppercase letters not variables
printf 'A\nB+1\nibase=16\nA+B\n' | bb bc; echo "rc=$?"
## bc numbers with letters in decimal
printf 'ibase=A\n1A\n' | bb bc; echo "rc=$?"
## bc lowercase variable named like keyword prefix
bb bc <<< 'ifx=1; whilex=2; ifx+whilex'
## bc underscore names
bb bc <<< 'a_b=3; _x=4; a_b'; echo "rc=$?"
## bc digits in names
bb bc <<< 'a1=3; a1+1; x9y=2; x9y'
## bc string comparisons not allowed
printf '"a" < "b"\n' | bb bc; echo "rc=$?"
## bc relational chain
bb bc <<< '1<2<3; 3>2>1; 1==1==1'
## bc not and comparison
bb bc <<< '!1<2; !(1<2); 1 + !0; -!0'
## bc boolean short circuit not
bb bc <<< 'a=0; (a=1) || (a=2); a; b=0; 0 && (b=3); b'
## bc compound assign to array
bb bc <<< 'a[1]=5; a[1]+=2; a[1]*=3; a[1]; a[1]^=2; a[1]'
## bc increment on array and special vars
bb bc <<< 'a[0]=1; a[0]++; ++a[0]; a[0]; scale++; scale; ibase++; ibase; obase++; obase'
## bc last assign
bb bc <<< '5; last=7; last; last++; last'
## bc scale assignment in expression
bb bc <<< '(scale=3)+1; scale; 1/3'
## bc assignment to expression result
printf 'a=1\n(a)=2\n' | bb bc; echo "rc=$?"
## bc assignment to function result
printf 'define f(){return 1}\nf()=2\n' | bb bc; echo "rc=$?"
## bc assignment prints nothing
bb bc <<< 'a=5; (a=6); a=7'
## bc expression statement parenthesized assign prints
bb bc <<< '(a=5)'
## bc print last after assignment not updated
bb bc <<< 'a=5; .; 3; .'
## bc function modifies global array
bb bc <<'EOF'
define f() { g[0] = 5 }
f()
g[0]
EOF
## bc locals shadow globals in recursion
bb bc <<'EOF'
define f(n) { auto a; a = n; if (n > 0) f(n-1); return a }
f(3)
EOF
## bc array local in recursion
bb bc <<'EOF'
define f(n) { auto a[]; a[0] = n; if (n > 0) f(n-1); return a[0] }
f(3)
EOF
## bc returning array element
bb bc <<'EOF'
define f(a[], i) { return a[i] }
x[3] = 33
f(x[], 3)
f(x[], 4)
EOF
## bc array length builtin
bb bc <<< 'a[3]=1; length(a[]); a[7]=1; length(a[])'
## bc length of array in function ref
bb bc <<'EOF'
define f(*a[]) { return length(a[]) }
x[9] = 1
f(x[])
EOF
## bc scale function with array error
printf 'a[0]=1\nscale(a[])\n' | bb bc; echo "rc=$?"
## bc sqrt array error
printf 'a[0]=1\nsqrt(a[])\n' | bb bc; echo "rc=$?"
## bc passing array to scalar op error
printf 'a[0]=1\n1 + a[]\n' | bb bc; echo "rc=$?"
## bc if with assignment condition
bb bc <<< 'if (a = 5) a; if (a = 0) 1 else 2'
## bc while with complex cond
bb bc <<'EOF'
i = 10
while (i > 5 && i % 3 != 0) i--
i
EOF
## bc for loop var scope
bb bc <<'EOF'
for (i = 0; i < 3; i++) { }
i
EOF
## bc nested functions calling each other
bb bc <<'EOF'
define a(x) { return b(x) + 1 }
define b(x) { return c(x) * 2 }
define c(x) { return x + 3 }
a(1)
EOF
## bc function defined after use at runtime
bb bc <<'EOF'
define a(x) { return b(x) }
define b(x) { return x * 7 }
a(6)
EOF
## bc call undefined inside function
printf 'define a(x) { return b(x) }\na(1)\n' | bb bc; echo "rc=$?"
## bc recursion with local arrays and printing
bb bc <<'EOF'
define p(n) { if (n > 0) { p(n-1); print n, " " }; return 0 }
x = p(5)
print "\n"
EOF
## bc multiple definitions on one line
bb bc <<< 'define f(){return(1)} define g(){return(2)} f()+g()'
## bc long string
bb bc <<< '"0123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789"'
## bc string newline tracking and number wrap
BC_LINE_LENGTH=10 bb bc <<'EOF'
print "ab\n"
12345678901234567890
print "abcdef"
12345678901234567890
EOF
## bc print number then number wrap
BC_LINE_LENGTH=8 bb bc <<'EOF'
print 123456789, 123456789, "\n"
EOF
## bc print value tracking after string no newline
BC_LINE_LENGTH=8 bb bc <<'EOF'
"abc"
12345678901234567890
EOF
## bc large input line
bb bc <<< "$(printf '1+%.0s' $(seq 1 500))1"
## bc number with many digits
bb bc <<< "$(printf '9%.0s' $(seq 1 300))+1"
## bc trailing garbage after quit
printf 'quit foo\n' | bb bc; echo "rc=$?"
## bc exit status after error in non-tty
printf '1/0\n' | bb bc >/dev/null 2>&1; echo "rc=$?"
## bc help via no-such usage
bb bc -h; echo "rc=$?"
## bc long option abbreviation
bb bc --quie <<< '3'; echo "rc=$?"
## bc ambiguous long option
bb bc --s <<< '3'; echo "rc=$?"
## bc --standard
bb bc --standard <<< 'halt'; echo "rc=$?"
## bc --warn
bb bc --warn <<< 'halt'; echo "rc=$?"
## bc --interactive
bb bc --interactive <<< '1+1'; echo "rc=$?"
## bc -i
bb bc -i <<< '1+1'; echo "rc=$?"
## bc double dash and file
printf '9\n' > -x.bc
bb bc -- -x.bc < /dev/null; echo "rc=$?"
## bc option after file
printf '9\n' > f.bc
bb bc f.bc -q < /dev/null; echo "rc=$?"
## bc dash as file reads stdin?
printf '9\n' | bb bc -; echo "rc=$?"
