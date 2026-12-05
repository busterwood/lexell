## tty on a non-terminal
bb tty < /dev/null; echo "rc=$?"
## tty -s is silent
bb tty -s < /dev/null; echo "rc=$?"
## tty on a closed stdin
bb tty <&-; echo "rc=$?"
## tty on a pipe
echo x | bb tty; echo "rc=$?"
## tty on a file
echo x > f; bb tty < f; echo "rc=$?"
## tty with arguments
bb tty a b < /dev/null; echo "rc=$?"
## tty -s with arguments
bb tty -s a < /dev/null; echo "rc=$?"
## tty bad option
bb tty -x < /dev/null; echo "rc=$?"
## tty --help
bb tty --help; echo "rc=$?"
## tty output to a closed stdout
bb tty < /dev/null >&-; echo "rc=$?"
## tty -s -s
bb tty -ss < /dev/null; echo "rc=$?"
## tty to /dev/full
bb tty < /dev/null > /dev/full; echo "rc=$?"
## tty -- operands
bb tty -- -s < /dev/null; echo "rc=$?"
