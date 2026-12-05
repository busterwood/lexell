## seq one argument
bb seq 5
## seq two arguments
bb seq 3 7
## seq three arguments
bb seq 1 3 12
## seq decreasing
bb seq 5 -1 1
## seq decreasing without step prints nothing
bb seq 5 1; echo "rc=$?"
## seq zero step goes forever so use head
bb seq 1 0 5 | bb head -n 3
## seq negative first
bb seq -3 2
## seq negative all
bb seq -5 -2 -1
## seq fractions
bb seq 0 0.25 1
## seq fraction width
bb seq 1 .5 3; bb seq 1.0 3; bb seq 1 2.0
## seq -w pads
bb seq -w 8 12; bb seq -w 1 3 100
## seq -w with negative
bb seq -w -5 3
## seq -w with fractions
bb seq -w 1 0.5 12
## seq -s separator
bb seq -s, 1 5; bb seq -s ', ' 3; bb seq -s '' 1 3; echo "|"
## seq -s with escapes is literal
bb seq -s '\t' 1 3; echo
## seq -ws
bb seq -ws: 9 11; bb seq -w -s: 9 11
## seq -s attached
bb seq -s: 1 3
## seq empty result prints nothing
bb seq 0; bb seq 3 1; echo "rc=$?"
## seq big numbers
bb seq 9007199254740990 9007199254740995
## seq huge values print
bb seq 1e15 1e15; bb seq 1e3 1e3
## seq hex and special floats
bb seq 0x10 0x12; bb seq 1 nan; echo "rc=$?"
## seq inf start stops
bb seq inf 1; echo "rc=$?"; bb seq -inf -inf | bb head -n 2
## seq -inf with truncation rule
bb seq -3 -inf; echo "rc=$?"
## seq float accumulation avoided
bb seq 0 0.1 1 | tail -n 3; bb seq 0 0.1 0.5
## seq no arguments
bb seq; echo "rc=$?"
## seq too many arguments
bb seq 1 2 3 4; echo "rc=$?"
## seq bad number
bb seq x; echo "rc=$?"; bb seq 1 x; echo "rc=$?"; bb seq 1 2 x; echo "rc=$?"; bb seq 1x 3; echo "rc=$?"
## seq empty string argument
bb seq ''; echo "rc=$?"; bb seq '' 3; echo "rc=$?"
## seq leading space accepted
bb seq ' 1' 3
## seq bad option
bb seq -x 3; echo "rc=$?"
## seq --help
bb seq --help; echo "rc=$?"
## seq -- then number
bb seq -- 3
## seq range error values
bb seq 1e999 2; echo "rc=$?"
## seq options after operands are numbers or errors
bb seq 3 -w; echo "rc=$?"
## seq -w after negative truncation
bb seq -w -1 1; echo "rc=$?"
## seq long run
bb seq 1 100000 | md5sum
## seq long run decimal
bb seq 0 0.01 100 | md5sum
## seq to /dev/full
bb seq 1 5 > /dev/full; echo "rc=$?"
## seq to closed stdout
bb seq 1 5 >&-; echo "rc=$?"
## seq large width
bb seq -w 1 1000000 | tail -n 2
## seq negative step fractions
bb seq 1 -0.5 -1
## seq with plus sign and dot forms
bb seq +1 +3; bb seq .5 2.5; bb seq 1. 3.
## seq first greater with negative step decimals widths
bb seq -w 10 -3.5 -10
## seq -s empty separator and one item
bb seq -s: 1 1; bb seq -s: 2 1; echo "|"
