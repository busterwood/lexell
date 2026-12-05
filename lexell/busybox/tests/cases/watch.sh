## watch prints the header and the output of the command once per period
timeout 0.5 "$BB_LINKS/watch" -n 5 echo hi 2>&1 | sed -E 's/[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}/DATE/' | od -c | sed -E 's/ +/ /g'
## watch runs the command again after the period
timeout 1.5 "$BB_LINKS/watch" -n 1 -t sh -c 'echo run' | od -c
## watch -t has no header
timeout 0.5 "$BB_LINKS/watch" -t -n 5 echo plain | od -c
## watch concatenates the arguments for sh -c
timeout 0.5 "$BB_LINKS/watch" -t -n 5 echo a '&&' echo b | od -c
## watch -x runs the program without a shell
timeout 0.5 "$BB_LINKS/watch" -t -x -n 5 echo 'a && b' | od -c
## watch -x header shows the joined command
timeout 0.5 "$BB_LINKS/watch" -x -n 5 echo 'a b' | sed -E 's/[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}/DATE/' | head -c 120 | od -c | sed -E 's/ +/ /g'
## watch header with a fractional period
timeout 0.5 "$BB_LINKS/watch" -n 2.5 true | sed -E 's/[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}/DATE/' | tr -d '\033' | cut -c1-30
## watch header with a period with a suffix
timeout 0.5 "$BB_LINKS/watch" -n 1m true | sed -E 's/[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}/DATE/' | tr -d '\033' | cut -c1-30
## watch default period is two seconds
timeout 0.5 "$BB_LINKS/watch" true | tr -d '\033' | cut -c1-14 | head -1
## watch header uses COLUMNS
COLUMNS=50 timeout 0.5 "$BB_LINKS/watch" -n 5 echo hi | sed -E 's/[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}/DATE/' | tr -d '\033' | head -1
## watch header with a command longer than the width
COLUMNS=30 timeout 0.5 "$BB_LINKS/watch" -n 5 echo a long command line that does not fit | sed -E 's/[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}/DATE/' | tr -d '\033' | head -1
## watch header in a narrow terminal has no room for the time
COLUMNS=20 timeout 0.5 "$BB_LINKS/watch" -n 5 echo hi | tr -d '\033' | head -1
## watch header in a terminal just wide enough for the time
COLUMNS=21 timeout 0.5 "$BB_LINKS/watch" -n 5 echo hi | sed -E 's/[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}/DATE/' | tr -d '\033' | head -1 | od -c | head -3
## watch with no command
bb watch; echo "rc=$?"
## watch with only options
bb watch -t; echo "rc=$?"
## watch bad period
bb watch -n x echo hi; echo "rc=$?"
## watch negative period
bb watch -n -1 echo hi 2>&1 | head -3; echo "rc=$?"
## watch bad option
bb watch -z echo hi; echo "rc=$?"
## watch --help
bb watch --help; echo "rc=$?"
## watch passes the options of the command after the first operand
timeout 0.5 "$BB_LINKS/watch" -t -n 5 ls -d . | od -c
## watch -d is accepted
timeout 0.5 "$BB_LINKS/watch" -d -t -n 5 echo d | od -c
## watch the command exit status does not matter
timeout 0.5 "$BB_LINKS/watch" -t -n 5 false | od -c
## watch missing program with -x
timeout 0.5 "$BB_LINKS/watch" -t -x -n 5 nosuchprog 2>&1 | od -c | head -5
## watch missing program under sh
timeout 0.5 "$BB_LINKS/watch" -t -n 5 nosuchprog 2>&1 | sed -E 's/^[^:]*: //' | od -c | head -5
## watch output without a final newline is flushed
timeout 0.5 "$BB_LINKS/watch" -t -n 5 printf nonl | od -c
## watch stderr of the command is passed through
timeout 0.5 "$BB_LINKS/watch" -t -n 5 'echo err >&2' 2>&1 | od -c
## watch killed by timeout exits with 124 under timeout
timeout 0.5 "$BB_LINKS/watch" -t -n 5 true >/dev/null; echo "rc=$?"
## watch stops on SIGTERM
"$BB_LINKS/watch" -t -n 5 true >/dev/null & p=$!; sleep 0.3; kill $p; wait $p 2>/dev/null; echo "rc=$?"
## watch the header is written to standard output
timeout 0.5 "$BB_LINKS/watch" -n 5 true 2>/dev/null | head -c 12 | od -c
