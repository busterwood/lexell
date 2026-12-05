## getopt simple options
bb getopt ab -a -b; echo "rc=$?"
## getopt option with argument
bb getopt a:b -a foo -b; echo "rc=$?"
## getopt attached argument
bb getopt a:b -afoo -b; echo "rc=$?"
## getopt clustered options
bb getopt abc -abc x y; echo "rc=$?"
## getopt operands are permuted to the end
bb getopt ab x -a y -b z; echo "rc=$?"
## getopt double dash ends options
bb getopt ab -a -- -b c; echo "rc=$?"
## getopt quoting
bb getopt a: -a "it's here" "x y"; echo "rc=$?"
## getopt -o form
bb getopt -o ab: -- -a -b val rest; echo "rc=$?"
## getopt -o with name via -n
bb getopt -n prog -o a -- -a -x; echo "rc=$?"
## getopt invalid option
bb getopt ab -a -x -b; echo "rc=$?"
## getopt missing argument
bb getopt a: -a; echo "rc=$?"
## getopt -q quiet errors
bb getopt -q -o ab -- -a -x -b; echo "rc=$?"
## getopt -Q quiet output
bb getopt -Q -o ab -- -a -x -b; echo "rc=$?"
## getopt -qQ
bb getopt -qQ -o ab -- -a -x -b; echo "rc=$?"
## getopt -u unquoted
bb getopt -u -o a: -- -a "x y" "it's"; echo "rc=$?"
## getopt -T test
bb getopt -T; echo "rc=$?"
## getopt --test
bb getopt --test; echo "rc=$?"
## getopt long options
bb getopt -o a -l foo,bar: -- --foo --bar val -a x; echo "rc=$?"
## getopt long option equals
bb getopt -o a -l foo,bar: -- --bar=val x; echo "rc=$?"
## getopt long option abbreviation
bb getopt -o a -l foobar,baz: -- --foo --ba=1; echo "rc=$?"
## getopt ambiguous long option
bb getopt -o a -l foobar,fooqux -- --foo; echo "rc=$?"
## getopt ambiguous but identical long option
bb getopt -o a -l foobar,foo: -- --fo=1; echo "rc=$?"
## getopt unrecognized long option
bb getopt -o a -l foo -- --zzz; echo "rc=$?"
## getopt long option not allowing an argument
bb getopt -o a -l foo -- --foo=1; echo "rc=$?"
## getopt long option missing argument
bb getopt -o a -l foo: -- --foo; echo "rc=$?"
## getopt optional long argument
bb getopt -o a -l foo:: -- --foo --foo=bar x; echo "rc=$?"
## getopt --longoptions spelling
bb getopt --options=a --longoptions=zeta -- --zeta a; echo "rc=$?"
## getopt --longoptions separate
bb getopt --options a --longoptions zeta: -- --zeta=1; echo "rc=$?"
## getopt multiple -l
bb getopt -o a -l one -l two: -- --one --two 2; echo "rc=$?"
## getopt long options split by spaces and commas
bb getopt -o a -l 'one two,three:' -- --two --three 3; echo "rc=$?"
## getopt long options split with tabs and newlines
bb getopt -o a -l "one	two
three" -- --one --three; echo "rc=$?"
## getopt empty long option
bb getopt -o a -l : -- -a; echo "rc=$?"
## getopt empty long option optional
bb getopt -o a -l :: -- -a; echo "rc=$?"
## getopt --name
bb getopt --name foo -o a -- -x; echo "rc=$?"
## getopt -a alternative (long only)
bb getopt -a -o a -l foo,bar: -- -foo -bar val -a; echo "rc=$?"
## getopt -a abbreviation
bb getopt -a -o a -l foobar -- -foo; echo "rc=$?"
## getopt -a short wins for valid short
bb getopt -a -o f -l foo -- -f; echo "rc=$?"
## getopt -a unknown
bb getopt -a -o a -l foo -- -zz; echo "rc=$?"
## getopt --alternative
bb getopt --alternative -o a -l foo -- -foo; echo "rc=$?"
## getopt shell tcsh quoting
bb getopt -s tcsh -o a: -- -a "x y!z" "a
b" "it's"; echo "rc=$?"
## getopt shell csh
bb getopt -s csh -o a: -- -a "x y!z"; echo "rc=$?"
## getopt shell bash
bb getopt -s bash -o a: -- -a "x y!z"; echo "rc=$?"
## getopt shell sh
bb getopt -s sh -o a: -- -a "x y!z"; echo "rc=$?"
## getopt shell unknown
bb getopt -s zsh -o a: -- -a x; echo "rc=$?"
## getopt --shell
bb getopt --shell tcsh -o a -- -a "q r"; echo "rc=$?"
## getopt old style: first arg not an option
bb getopt ab: -a -b val x; echo "rc=$?"
## getopt old style optstring with leading + is stripped
bb getopt +ab -a x -b; echo "rc=$?"
## getopt old style optstring with leading -
bb getopt -ab -a x -b; echo "rc=$?"
## getopt old style quoting is off
bb getopt a: -a "x y"; echo "rc=$?"
## getopt old style with no arguments
bb getopt ab; echo "rc=$?"
## getopt old style with name
bb getopt ab -z; echo "rc=$?"
## getopt old style quiet via colon
bb getopt :ab -z -a; echo "rc=$?"
## getopt colon: missing argument returns colon
bb getopt :a: -a; echo "rc=$?"
## getopt optional short argument
bb getopt a::b -a -b -acc x; echo "rc=$?"
## getopt optional short argument separate is not taken
bb getopt a::b -a cc; echo "rc=$?"
## getopt missing optstring
bb getopt; echo "rc=$?"
## getopt missing optstring after options
bb getopt -u; echo "rc=$?"
## getopt GETOPT_COMPATIBLE no arguments
GETOPT_COMPATIBLE=1 bb getopt; echo "rc=$?"
## getopt GETOPT_COMPATIBLE with arguments
GETOPT_COMPATIBLE=1 bb getopt -o a -- -a "x y"; echo "rc=$?"
## getopt GETOPT_COMPATIBLE empty value
GETOPT_COMPATIBLE= bb getopt ab -a x; echo "rc=$?"
## getopt POSIXLY_CORRECT stops at operand
POSIXLY_CORRECT=1 bb getopt ab -a x -b; echo "rc=$?"
## getopt + optstring stops at the first operand
bb getopt -o +ab -- -a x -b; echo "rc=$?"
## getopt - optstring returns operands in order
bb getopt -o -ab -- -a x -b y; echo "rc=$?"
## getopt - optstring with long options
bb getopt -o -a -l foo -- x --foo y; echo "rc=$?"
## getopt no options
bb getopt -o a -- x y z; echo "rc=$?"
## getopt empty argument
bb getopt -o a -- -a "" x ""; echo "rc=$?"
## getopt empty argument unquoted
bb getopt -u -o a -- -a "" x ""; echo "rc=$?"
## getopt single dash is an operand
bb getopt -o a -- - -a; echo "rc=$?"
## getopt option needs argument that looks like an option
bb getopt -o a: -- -a -b; echo "rc=$?"
## getopt long needs argument that looks like an option
bb getopt -o a -l foo: -- --foo -a; echo "rc=$?"
## getopt double dash twice
bb getopt -o a -- -a -- -- b; echo "rc=$?"
## getopt dash dash as short option optstring char
bb getopt -o a -- --a; echo "rc=$?"
## getopt no long options means -- foo is short options
bb getopt -o f -- --foo; echo "rc=$?"
## getopt bad applet option
bb getopt -z; echo "rc=$?"
## getopt --help
bb getopt --help; echo "rc=$?"
## getopt output when quote char in option names
bb getopt -o "ab:" -- -b "\$x \`y\` \"z\""; echo "rc=$?"
## getopt unicode argument
bb getopt -o a: -- -a 'héllo wörld'; echo "rc=$?"
## getopt missing argument for -o
bb getopt -o; echo "rc=$?"
## getopt missing argument for -l
bb getopt -o a -l; echo "rc=$?"
## getopt usage use in eval
eval set -- "$(bb getopt -o ab: --long alpha,beta: -- -a --beta 'x y' file)"; echo "$#"; for i in "$@"; do echo "[$i]"; done
## getopt later options after -- are operands
bb getopt -o ab -- -a -- -b -a; echo "rc=$?"
## getopt cluster stops at argument option
bb getopt -o ab:c -- -abc -c; echo "rc=$?"
## getopt invalid in cluster
bb getopt ab -azb; echo "rc=$?"
## getopt invalid colon option
bb getopt ab -: ; echo "rc=$?"
## getopt invalid semicolon option
bb getopt ab: -b x -';'; echo "rc=$?"
## getopt long option exact beats abbreviation
bb getopt -o a -l foo,foobar -- --foo; echo "rc=$?"
## getopt -q with long errors
bb getopt -q -o a -l foo -- --bar --foo=1 x; echo "rc=$?"
## getopt -a with ambiguous
bb getopt -a -o a -l foobar,fooqux -- -foo; echo "rc=$?"
## getopt -a with explicit equals
bb getopt -a -o a -l foo: -- -foo=bar; echo "rc=$?"
## getopt -a three-letter abbrev vs short cluster
bb getopt -a -o abc -l abcd -- -abc; echo "rc=$?"
## getopt -a two chars vs short
bb getopt -a -o ab -l abcd -- -ab; echo "rc=$?"
