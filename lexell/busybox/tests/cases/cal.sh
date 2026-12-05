## cal a month
bb cal 2 2024
## cal december
bb cal 12 2023
## cal year only shows the current month of that year
bb cal 2024 | head -3
## cal September 1752 reformation
bb cal 9 1752
## cal -j September 1752
bb cal -j 9 1752
## cal -y 1752
bb cal -y 1752
## cal -y 2024
bb cal -y 2024
## cal -y year 1
bb cal -y 1
## cal -y 9999
bb cal -y 9999
## cal -j 2 2000 julian month
bb cal -j 2 2000
## cal -j 12 2023
bb cal -j 12 2023
## cal -jy 2023
bb cal -jy 2023
## cal -m monday start
bb cal -m 2 2024
## cal -m -j 3 2021
bb cal -mj 3 2021
## cal -my 2024
bb cal -my 2024
## cal -jmy 2000
bb cal -jmy 2000
## cal -y with month operand ignores month
bb cal -y 5 2024
## cal 1 1
bb cal 1 1
## cal 12 9999
bb cal 12 9999
## cal leap year february 1900 vs 2000
bb cal 2 1900; bb cal 2 2000; bb cal 2 1700
## cal -j leap february
bb cal -j 2 1600
## cal -m sep 1752
bb cal -m 9 1752
## cal -jm sep 1752
bb cal -jm 9 1752
## cal month zero
bb cal 0 2024; echo "rc=$?"
## cal month 13
bb cal 13 2024; echo "rc=$?"
## cal year zero
bb cal 1 0; echo "rc=$?"
## cal year 10000
bb cal 1 10000; echo "rc=$?"
## cal non-numeric
bb cal x; echo "rc=$?"; bb cal 1 y; echo "rc=$?"
## cal too many operands
bb cal 1 2 3; echo "rc=$?"
## cal bad option
bb cal -x 1 2000; echo "rc=$?"
## cal --help
bb cal --help; echo "rc=$?"
## cal negative number
bb cal -1 2000; echo "rc=$?"
## cal 8 1752 and 10 1752
bb cal 8 1752; bb cal 10 1752
