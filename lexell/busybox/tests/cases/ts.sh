## ts absolute time default format
printf 'a\nb\n' | bb ts | sed -E 's/^[A-Z][a-z]{2} [0-9 ]{2} [0-9:]{8} /DATE /'
## ts -s elapsed
printf 'a\nb\n' | bb ts -s | sed -E 's/^[0-9:]{8} /ELAPSED /'
## ts -i incremental
printf 'a\nb\nc\n' | bb ts -i | sed -E 's/^[0-9:]{8} /DELTA /'
## ts -s with format
printf 'a\n' | bb ts -s '%H-%M' | sed -E 's/[0-9]/N/g'
## ts custom format
printf 'x\n' | bb ts '%Y' | sed -E 's/^[0-9]{4} /YEAR /'
## ts fractional seconds -s
printf 'x\n' | bb ts -s '%H:%M:%.S' | sed -E 's/^[0-9:]{8}\.[0-9]{6} /FRAC /'
## ts fractional seconds epoch
printf 'x\n' | bb ts '%.s' | sed -E 's/^[0-9]+\.[0-9]{6} /FRAC /'
## ts format without fraction suffix in the middle
printf 'x\n' | bb ts -s '%.S %H' | sed -E 's/[0-9]/N/g'
## ts -si together
printf 'a\nb\n' | bb ts -si | sed -E 's/^[0-9:]{8} /T /'
## ts -is together
printf 'a\nb\n' | bb ts -is | sed -E 's/^[0-9:]{8} /T /'
## ts empty input
printf '' | bb ts; echo "rc=$?"
## ts line without trailing newline
printf 'tail' | bb ts -s '%S' | sed -E 's/^[0-9]{2} /T /'
## ts empty lines
printf '\n\n' | bb ts -s | sed -E 's/^[0-9:]{8} /T /'
## ts long line
head -c 5000 /dev/zero | tr '\0' x | bb ts -s | sed -E 's/^[0-9:]{8} /T /' | wc -c
## ts too many arguments
bb ts a b; echo "rc=$?"
## ts bad option
bb ts -z; echo "rc=$?"
## ts --help
bb ts --help; echo "rc=$?"
## ts NUL in input
printf 'a\0b\n' | bb ts -s | sed -E 's/^[0-9:]{8} /T /' | od -c | head -3
## ts format with literal text
printf 'x\n' | bb ts -s 'at %S'| sed -E 's/[0-9]/N/g'
## ts timezone is UTC with -s
printf 'x\n' | TZ=Asia/Tokyo bb ts -s '%Z' 
## ts local zone without -s
printf 'x\n' | TZ=UTC bb ts '%Z'
## ts empty format
printf 'x\n' | bb ts ''
