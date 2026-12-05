## time runs a command and reports on stderr
bb time true 2>&1 | sed -E 's/[0-9]+/N/g'
## time exit status passes through
bb time -f '' sh -c 'exit 5' 2>/dev/null; echo "rc=$?"
## time prints the status of a failing command
bb time -f '' false 2>&1; echo "rc=$?"
## time command output is not touched
bb time -f '' echo hello 2>/dev/null
## time posix format
bb time -p true 2>&1 | sed -E 's/[0-9]+/N/g'
## time verbose format
bb time -v true 2>&1 | sed -E 's/[0-9]+/N/g; s/job got: .*/job got: PCT/'
## time verbose command line
bb time -v echo a b 2>&1 | sed -n 1p
## time format with the command
bb time -f '%C' echo a b 2>&1 >/dev/null
## time format exit status
bb time -f '%x' sh -c 'exit 9' 2>&1 >/dev/null
## time format page size
bb time -f '%Z' true 2>&1
## time format percent
bb time -f '100%%' true 2>&1
## time format unknown percent
bb time -f '%q' true 2>&1
## time format trailing percent
bb time -f 'abc%' true 2>&1; echo
## time format escapes
bb time -f 'a\tb\nc\\d' true 2>&1
## time format unknown escape
bb time -f '\q' true 2>&1
## time format trailing backslash
bb time -f 'abc\' echo cmd 2>&1 >/dev/null
## time format environment variable
TIME='env %C' bb time echo from env 2>&1 >/dev/null
## time option overrides the environment
TIME='env' bb time -f 'opt' true 2>&1
## time posix overrides the format option
bb time -f 'fmt' -p true 2>&1 | head -1 | cut -c1-4
## time output file
bb time -o out -f '%x' true; cat out
## time output file append
echo first > out; bb time -a -o out -f '%x' true; cat out
## time output file truncates without -a
echo first > out; bb time -o out -f '%x' true; cat out
## time output file cannot be created
bb time -o /nonexistent/out true; echo "rc=$?"
## time signal death
bb time -f '' sh -c 'kill -9 $$' 2>&1; echo "rc=$?"
## time signal death status
bb time -f '' sh -c 'kill -TERM $$' 2>&1; echo "rc=$?"
## time command not found
bb time -f x /nonexistent/cmd 2>&1; echo "rc=$?"
## time no command
bb time; echo "rc=$?"
## time only options
bb time -p; echo "rc=$?"
## time command options are not parsed
bb time -f '%C' echo -n -v 2>&1 >/dev/null
## time bad option
bb time -z true; echo "rc=$?"
## time elapsed format shape
bb time -f '%E' sleep 0.1 2>&1 | sed -E 's/[0-9]+/N/g'
## time elapsed seconds shape
bb time -f '%e' true 2>&1 | sed -E 's/[0-9]+/N/g'
## time user and system shapes
bb time -f '%U %S %u %T' true 2>&1 | sed -E 's/[0-9]+/N/g'
## time cpu percent shape
bb time -f '%P' sleep 0.1 2>&1 | sed -E 's/[0-9]+/N/g'
## time memory fields are numbers
bb time -f '%M %X %D %p %K %t' true 2>&1 | sed -E 's/[0-9]+/N/g'
## time counters are numbers
bb time -f '%F %R %w %c %W %I %O %s %r %k' true 2>&1 | sed -E 's/[0-9]+/N/g'
## time stdin stays attached to the command
echo input | bb time -f '' cat 2>/dev/null
## time with a long running child
bb time -f '%x' sh -c 'sleep 0.2; exit 4' 2>&1
## time of a shell builtin name
bb time -f '%C' cd 2>&1; echo "rc=$?"
