## touch creates a file
bb touch f; ls -l f | cut -c1-10; wc -c < f
## touch creates several files
bb touch a b c; ls
## touch existing file keeps content
echo hi > f; bb touch f; cat f
## touch updates mtime to now
echo hi > f; touch -d '2000-01-01 00:00:00' f; bb touch f; [ "$(date +%Y -r f)" -ge 2024 ] && echo updated
## touch -c does not create
bb touch -c f; echo "rc=$?"; ls
## touch -c on existing file
touch -d '2000-01-01 00:00:00' f; bb touch -c f; [ "$(date +%Y -r f)" -ge 2024 ] && echo updated
## touch --no-create
bb touch --no-create f; echo "rc=$?"; ls
## touch no operand
bb touch; echo "rc=$?"
## touch only options
bb touch -c; echo "rc=$?"
## touch -d date
bb touch -d '2020-03-04 05:06:07' f; date -r f '+%F %T'
## touch -d with date only
bb touch -d 2020-03-04 f; date -r f '+%F %T'
## touch -d with @epoch
bb touch -d @86400 f; date -r f '+%F %T'
## touch -d with negative epoch
bb touch -d @-86400 f; date -r f '+%F %T'
## touch -d with a time zone
bb touch -d '2020-03-04 05:06:07 +0200' f; date -r f '+%F %T'
## touch -d invalid
bb touch -d garbage f; echo "rc=$?"; ls
## touch -d invalid does not create
bb touch -d '2020-13-45' f; echo "rc=$?"; ls
## touch -d empty
bb touch -d '' f; echo "rc=$?"
## touch -d month name
bb touch -d 'Mar 04 05:06:07 2020' f; date -r f '+%F %T'
## touch -d HH:MM uses today
bb touch -d 12:34 f; date -r f '+%T'; [ "$(date -r f +%F)" = "$(date +%F)" ] && echo today
## touch -d with dots and dash
bb touch -d '2020.03.04-05:06' f; date -r f '+%F %T'
## touch -d --date long form
bb touch --date='2020-03-04 05:06:07' f; date -r f '+%F %T'
## touch --date separate argument
bb touch --date '2020-03-04 05:06:07' f; date -r f '+%F %T'
## touch -t CCYYMMDDhhmm
bb touch -t 202003040506 f; date -r f '+%F %T'
## touch -t with seconds
bb touch -t 202003040506.07 f; date -r f '+%F %T'
## touch -t YYMMDDhhmm
bb touch -t 2003040506 f; date -r f '+%F %T'
## touch -t YYMMDDhhmm 1999
bb touch -t 9903040506 f; date -r f '+%F %T'
## touch -t MMDDhhmm
bb touch -t 03040506 f; date -r f '+%m-%d %T'
## touch -t DDhhmm
bb touch -t 040506 f; date -r f '+%d %T'
## touch -t hhmm
bb touch -t 0506 f; date -r f '+%T'
## touch -t mm
bb touch -t 06 f; date -r f '+%M:%S'
## touch -t mm.ss
bb touch -t 06.07 f; date -r f '+%M:%S'
## touch -t invalid length
bb touch -t 123 f; echo "rc=$?"; ls
## touch -t invalid digits
bb touch -t abcd f; echo "rc=$?"
## touch -t out of range
bb touch -t 202013040506 f; echo "rc=$?"; bb touch -t 202003320506 f; echo "rc=$?"; bb touch -t 202003042506 f; echo "rc=$?"; bb touch -t 202003040560 f; echo "rc=$?"
## touch -t seconds out of range
bb touch -t 202003040506.61 f; echo "rc=$?"; bb touch -t 202003040506.60 f; echo "rc=$?"
## touch -t trailing garbage
bb touch -t 202003040506x f; echo "rc=$?"; bb touch -t 202003040506.07x f; echo "rc=$?"; bb touch -t 202003040506. f; echo "rc=$?"
## touch -d and -t both: the last wins
bb touch -d '2001-02-03 04:05:06' -t 202003040506 f; date -r f '+%F %T'; bb touch -t 202003040506 -d '2001-02-03 04:05:06' f; date -r f '+%F %T'
## touch -r reference
touch -d '2001-02-03 04:05:06' ref; bb touch -r ref f; date -r f '+%F %T'
## touch -r reference with nanoseconds
touch -d '@5.123456789' ref; bb touch -r ref f; stat -c '%.9Y' f
## touch -r keeps the atime of the reference
touch -a -d '2001-02-03 04:05:06' ref; touch -m -d '2002-03-04 05:06:07' ref; bb touch -r ref f; stat -c '%X %Y' f
## touch --reference
touch -d '2001-02-03 04:05:06' ref; bb touch --reference=ref f; date -r f '+%F %T'
## touch -r missing
bb touch -r nofile f; echo "rc=$?"; ls
## touch -r and -t are exclusive
touch ref; bb touch -r ref -t 202003040506 f; echo "rc=$?"; ls
## touch -r and -d together
touch -d '2001-02-03 04:05:06' ref; bb touch -r ref -d '2020-03-04 05:06:07' f; date -r f '+%F %T'
## touch -r creates a missing file with the reference time
touch -d '2001-02-03 04:05:06' ref; bb touch -r ref new; date -r new '+%F %T'
## touch -d creates a missing file with that time
bb touch -d '2001-02-03 04:05:06' new; date -r new '+%F %T'
## touch -a only changes atime
touch -d '2001-02-03 04:05:06' f; bb touch -a -d '2020-03-04 05:06:07' f; stat -c '%X %Y' f
## touch -m only changes mtime
touch -d '2001-02-03 04:05:06' f; bb touch -m -d '2020-03-04 05:06:07' f; stat -c '%X %Y' f
## touch -a -m changes both
touch -d '2001-02-03 04:05:06' f; bb touch -a -m -d '2020-03-04 05:06:07' f; stat -c '%X %Y' f
## touch -am bundled
touch -d '2001-02-03 04:05:06' f; bb touch -am -d '2020-03-04 05:06:07' f; stat -c '%X %Y' f
## touch -a without a time sets now
touch -d '2001-02-03 04:05:06' f; bb touch -a f; stat -c '%Y' f; [ "$(stat -c %X f)" -gt 1700000000 ] && echo now
## touch -m without a time sets now
touch -d '2001-02-03 04:05:06' f; bb touch -m f; stat -c '%X' f; [ "$(stat -c %Y f)" -gt 1700000000 ] && echo now
## touch -f is ignored
bb touch -f f; echo "rc=$?"; ls
## touch -h on a symlink
touch -d '2001-02-03 04:05:06' f; ln -s f l; bb touch -h -d '2020-03-04 05:06:07' l; stat -c '%Y' f; stat -h -c '%Y' l 2>/dev/null || stat -c '%Y' -- l
## touch on a symlink follows it
touch -d '2001-02-03 04:05:06' f; ln -s f l; bb touch -d '2020-03-04 05:06:07' l; date -r f '+%F %T'
## touch --no-dereference
touch -d '2001-02-03 04:05:06' f; ln -s f l; bb touch --no-dereference -d '2020-03-04 05:06:07' l; date -r f '+%F %T'; date -r l '+%F' 
## touch on a dangling symlink creates the target
ln -s target l; bb touch l; echo "rc=$?"; ls
## touch -h on a dangling symlink
ln -s target l; bb touch -h l; echo "rc=$?"; ls
## touch -c -h on a dangling symlink
ln -s target l; bb touch -c -h l; echo "rc=$?"; ls
## touch a directory
mkdir d; bb touch -d '2020-03-04 05:06:07' d; date -r d '+%F %T'
## touch in a missing directory
bb touch nodir/f; echo "rc=$?"
## touch in a read-only directory
mkdir d; chmod 500 d; bb touch d/f; echo "rc=$?"; chmod 700 d
## touch a read-only file
echo x > f; chmod 400 f; bb touch f; echo "rc=$?"; chmod 600 f
## touch a file we don't own
bb touch /proc/version; echo "rc=$?"
## touch continues after an error
bb touch nodir/f g; echo "rc=$?"; ls
## touch non-existent file with -c and others
bb touch -c nofile g; echo "rc=$?"; ls
## touch with -- and a name starting with a dash
bb touch -- -f; ls
## touch a name with spaces and unicode
bb touch 'a b' 'é'; ls
## touch the same file twice
bb touch f f; echo "rc=$?"; ls
## touch the empty name
bb touch ''; echo "rc=$?"
## touch a name that is too long
bb touch "$(printf 'x%.0s' $(seq 1 300))"; echo "rc=$?"
## touch bad option
bb touch -x f; echo "rc=$?"
## touch --help
bb touch --help; echo "rc=$?"
## touch -d without argument
bb touch -d; echo "rc=$?"
## touch -r without argument
bb touch -r; echo "rc=$?"
## touch -d before the epoch
bb touch -d '@-1' f; date -r f '+%F %T'
## touch -d far future
bb touch -d '2100-01-01 00:00:00' f; date -r f '+%F %T'
## touch -d with 4-digit year 1900
bb touch -d '1900-01-01' f; date -r f '+%F %T'
## touch -d beyond the representable range
bb touch -d '@99999999999999999999' f; echo "rc=$?"
## touch time zone from the environment
TZ=America/New_York bb touch -d '2020-06-02 03:04:05' f; TZ=UTC date -r f '+%F %T'
## touch time zone DST gap
TZ=America/New_York bb touch -d '2020-03-08 02:30' f; TZ=UTC date -r f '+%F %T'
## touch time zone DST overlap
TZ=America/New_York bb touch -d '2020-11-01 01:30' f; TZ=UTC date -r f '+%F %T'
## touch -t in another zone
TZ=Asia/Kolkata bb touch -t 202006020304 f; TZ=UTC date -r f '+%F %T'
## touch mtime option compare
bb touch -d '2020-03-04 05:06:07' f; ls -l --time-style=full-iso f | cut -d' ' -f6-7
