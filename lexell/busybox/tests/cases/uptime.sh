## uptime format
bb uptime | sed -E 's/[0-9]+/N/g'
## uptime users count
bb uptime | grep -o '[0-9]* users'
## uptime field count after the clock
bb uptime | sed -E 's/^ [0-9:]+ up //' | sed -E 's/[0-9]+/N/g'
## uptime load average is three numbers with two decimals
bb uptime | grep -oE 'load average: [0-9]+\.[0-9]{2}, [0-9]+\.[0-9]{2}, [0-9]+\.[0-9]{2}$' | sed -E 's/[0-9]+/N/g'
## uptime exit status
bb uptime >/dev/null; echo "rc=$?"
## uptime -s prints the boot time
bb uptime -s | sed -E 's/[0-9]/N/g'
## uptime -s date part
bb uptime -s | cut -c1-10
## uptime -s is one line
bb uptime -s | wc -l
## uptime with an operand
bb uptime x | sed -E 's/[0-9]+/N/g'; echo "rc=${PIPESTATUS[0]}"
## uptime bad option
bb uptime -x; echo "rc=$?"
## uptime --help
bb uptime --help; echo "rc=$?"
## uptime -s and -s
bb uptime -s -s | sed -E 's/[0-9]/N/g'
## uptime ends with a newline
bb uptime | tail -c 1 | od -c | head -1
## uptime starts with a space and the time
bb uptime | cut -c1-1 | od -c | head -1
## uptime output to a closed pipe
bb uptime >&-; echo "rc=$?"
