## ascii table
bb ascii; echo "rc=$?"
## ascii ignores arguments
bb ascii foo bar | head -3
## ascii byte count
bb ascii | wc -c
## ascii last line
bb ascii | tail -1
## ascii through a pipe closed early
bb ascii | head -2
## ascii --help is not special
bb ascii --help | head -2; echo "rc=$?"
