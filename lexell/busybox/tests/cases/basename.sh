## basename simple
bb basename /usr/bin/foo
## basename strips trailing slashes
bb basename /usr/bin/foo///; bb basename ///; bb basename /; bb basename a/b/
## basename with suffix operand
bb basename /a/b/file.txt .txt; bb basename file.txt txt; bb basename file.txt file.txt; bb basename .txt .txt
## basename suffix not at end
bb basename a.txt.bak .txt
## basename -s suffix
bb basename -s .c a.c; bb basename -s c a.c
## basename -a multiple
bb basename -a /a/b /c/d.e f/
## basename -as
bb basename -as .c x.c y.c z
## basename -a no arguments
bb basename -a; echo "rc=$?"
## basename no arguments
bb basename; echo "rc=$?"
## basename too many arguments
bb basename a b c; echo "rc=$?"
## basename empty string
bb basename ""; echo "rc=$?"; bb basename a ""
## basename unknown option
bb basename -x a; echo "rc=$?"
## basename option after operand is an operand (+ stops)
bb basename a -a; echo "rc=$?"
## basename -- stops options
bb basename -- -a; echo "rc=$?"
## basename -s missing argument
bb basename -s; echo "rc=$?"
## basename with -s and extra operand does not use it as suffix
bb basename -s .c a.c b.c; echo "rc=$?"
## basename long path
p=$(printf 'd/%.0s' $(seq 1 600)); bb basename "${p}file"
## basename output to closed stdout
bb basename a >&-; echo "rc=$?"
## basename to /dev/full
bb basename a > /dev/full; echo "rc=$?"
## basename --help
bb basename --help; echo "rc=$?"
