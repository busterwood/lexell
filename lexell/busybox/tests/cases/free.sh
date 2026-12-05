## free header
bb free | head -1
## free line names
bb free | awk '{print $1}'
## free field counts
bb free | awk '{print NF}'
## free numbers are right-aligned in 12 columns
bb free | sed -E 's/[0-9]+/N/g' | awk '{print length($0)}'
## free total memory in kibibytes
bb free | awk 'NR==2{print $2}'
## free -k
bb free -k | awk 'NR==2{print $2}'; bb free -k | head -1
## free -b total memory
bb free -b | awk 'NR==2{print $2}'
## free -m total memory
bb free -m | awk 'NR==2{print $2}'
## free -g total memory
bb free -g | awk 'NR==2{print $2}'
## free -h format
bb free -h | sed -E 's/[0-9.]+/N/g'
## free -h units
bb free -h | awk 'NR==2{print $2}' | sed -E 's/[0-9.]+//'
## free swap total in each unit
bb free -b | awk 'NR==3{print $2}'; bb free -k | awk 'NR==3{print $2}'; bb free -m | awk 'NR==3{print $2}'
## free swap line
bb free | awk 'NR==3{print NF, $1}'
## free -b format
bb free -b | sed -E 's/[0-9]+/N/g'
## free -m format
bb free -m | sed -E 's/[0-9]+/N/g'
## free -g format
bb free -g | sed -E 's/[0-9]+/N/g'
## free bad option
bb free -x; echo "rc=$?"
## free -t is not terabytes
bb free -t; echo "rc=$?"
## free only looks at the first argument
bb free -m -x | awk 'NR==2{print $2}'
## free operand without dash
bb free foo | head -1
## free dash alone
bb free -; echo "rc=$?"
## free -bkm uses the first letter only
bb free -bkm | awk 'NR==2{print $2}'
## free exit status
bb free >/dev/null; echo "rc=$?"
## free --help
bb free --help; echo "rc=$?"
## free line count
bb free | wc -l
## free used plus free is at most total
bb free -k | awk 'NR==2{ if ($3+$4 <= $2) print "ok"; else print "bad" }'
