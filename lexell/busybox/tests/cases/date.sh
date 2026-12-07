## date -d @0
touch -d '2020-03-04 05:06:07' f
bb date -d @0; echo "rc=$?"
## date -d @1700000000 +%s
touch -d '2020-03-04 05:06:07' f
bb date -d @1700000000 +%s; echo "rc=$?"
## date -d @-1
touch -d '2020-03-04 05:06:07' f
bb date -d @-1; echo "rc=$?"
## date -d @99999999999999999999
touch -d '2020-03-04 05:06:07' f
bb date -d @99999999999999999999; echo "rc=$?"
## date -d @67768036191676799
touch -d '2020-03-04 05:06:07' f
bb date -d @67768036191676799; echo "rc=$?"
## date -d @67768036191676800
touch -d '2020-03-04 05:06:07' f
bb date -d @67768036191676800; echo "rc=$?"
## date -d @9999999999999 +%Y
touch -d '2020-03-04 05:06:07' f
bb date -d @9999999999999 +%Y; echo "rc=$?"
## date -d @abc
touch -d '2020-03-04 05:06:07' f
bb date -d @abc; echo "rc=$?"
## date -d @
touch -d '2020-03-04 05:06:07' f
bb date -d @; echo "rc=$?"
## date -d 2020-01-02
touch -d '2020-03-04 05:06:07' f
bb date -d 2020-01-02; echo "rc=$?"
## date -d "2020-01-02 03:04"
touch -d '2020-03-04 05:06:07' f
bb date -d "2020-01-02 03:04"; echo "rc=$?"
## date -d "2020-01-02 03:04:05"
touch -d '2020-03-04 05:06:07' f
bb date -d "2020-01-02 03:04:05"; echo "rc=$?"
## date -d "2020-01-02 03"
touch -d '2020-03-04 05:06:07' f
bb date -d "2020-01-02 03"; echo "rc=$?"
## date -d "2020-01-02 03:04:05 +0530"
touch -d '2020-03-04 05:06:07' f
bb date -d "2020-01-02 03:04:05 +0530"; echo "rc=$?"
## date -d "2020-01-02 03:04 -0800"
touch -d '2020-03-04 05:06:07' f
bb date -d "2020-01-02 03:04 -0800"; echo "rc=$?"
## date -d "2020.01.02-03:04"
touch -d '2020-03-04 05:06:07' f
bb date -d "2020.01.02-03:04"; echo "rc=$?"
## date -d "2020.01.02-03:04:05"
touch -d '2020-03-04 05:06:07' f
bb date -d "2020.01.02-03:04:05"; echo "rc=$?"
## date -d "01.02-03:04"
touch -d '2020-03-04 05:06:07' f
bb date -d "01.02-03:04"; echo "rc=$?"
## date -d "01.02-03:04:05"
touch -d '2020-03-04 05:06:07' f
bb date -d "01.02-03:04:05"; echo "rc=$?"
## date -d "Jan 02 03:04:05 2020"
touch -d '2020-03-04 05:06:07' f
bb date -d "Jan 02 03:04:05 2020"; echo "rc=$?"
## date -d 12:34
touch -d '2020-03-04 05:06:07' f
bb date -d 12:34; echo "rc=$?"
## date -d 12:34:56
touch -d '2020-03-04 05:06:07' f
bb date -d 12:34:56; echo "rc=$?"
## date -d 2020-13-01
touch -d '2020-03-04 05:06:07' f
bb date -d 2020-13-01; echo "rc=$?"
## date -d 2020-02-30
touch -d '2020-03-04 05:06:07' f
bb date -d 2020-02-30; echo "rc=$?"
## date -d 2020-02-31
touch -d '2020-03-04 05:06:07' f
bb date -d 2020-02-31; echo "rc=$?"
## date -d "2020-01-02 25:00"
touch -d '2020-03-04 05:06:07' f
bb date -d "2020-01-02 25:00"; echo "rc=$?"
## date -d garbage
touch -d '2020-03-04 05:06:07' f
bb date -d garbage; echo "rc=$?"
## date -d ""
touch -d '2020-03-04 05:06:07' f
bb date -d ""; echo "rc=$?"
## date -d 1234
touch -d '2020-03-04 05:06:07' f
bb date -d 1234; echo "rc=$?"
## date -d 0102
touch -d '2020-03-04 05:06:07' f
bb date -d 0102; echo "rc=$?"
## date -d 01021234
touch -d '2020-03-04 05:06:07' f
bb date -d 01021234; echo "rc=$?"
## date -d 1234.56
touch -d '2020-03-04 05:06:07' f
bb date -d 1234.56; echo "rc=$?"
## date -d 202001021234
touch -d '2020-03-04 05:06:07' f
bb date -d 202001021234; echo "rc=$?"
## date -d 202001021234.56
touch -d '2020-03-04 05:06:07' f
bb date -d 202001021234.56; echo "rc=$?"
## date -d 2001021234
touch -d '2020-03-04 05:06:07' f
bb date -d 2001021234; echo "rc=$?"
## date -d 9901021234
touch -d '2020-03-04 05:06:07' f
bb date -d 9901021234; echo "rc=$?"
## date -d 5001021234
touch -d '2020-03-04 05:06:07' f
bb date -d 5001021234; echo "rc=$?"
## date -d 4901021234
touch -d '2020-03-04 05:06:07' f
bb date -d 4901021234; echo "rc=$?"
## date -d 0001021234
touch -d '2020-03-04 05:06:07' f
bb date -d 0001021234; echo "rc=$?"
## date -d 2001021234.56
touch -d '2020-03-04 05:06:07' f
bb date -d 2001021234.56; echo "rc=$?"
## date -d 0102123456
touch -d '2020-03-04 05:06:07' f
bb date -d 0102123456; echo "rc=$?"
## date -d 20180923
touch -d '2020-03-04 05:06:07' f
bb date -d 20180923; echo "rc=$?"
## date -d 01021234.5
touch -d '2020-03-04 05:06:07' f
bb date -d 01021234.5; echo "rc=$?"
## date -d 01021234.
touch -d '2020-03-04 05:06:07' f
bb date -d 01021234.; echo "rc=$?"
## date -d 01021234.x
touch -d '2020-03-04 05:06:07' f
bb date -d 01021234.x; echo "rc=$?"
## date -d 01021234.5x
touch -d '2020-03-04 05:06:07' f
bb date -d 01021234.5x; echo "rc=$?"
## date -d 01021234.99
touch -d '2020-03-04 05:06:07' f
bb date -d 01021234.99; echo "rc=$?"
## date -d 01021234.60
touch -d '2020-03-04 05:06:07' f
bb date -d 01021234.60; echo "rc=$?"
## date -d 01021234.61
touch -d '2020-03-04 05:06:07' f
bb date -d 01021234.61; echo "rc=$?"
## date -d 13021234
touch -d '2020-03-04 05:06:07' f
bb date -d 13021234; echo "rc=$?"
## date -d 00021234
touch -d '2020-03-04 05:06:07' f
bb date -d 00021234; echo "rc=$?"
## date -d 01321234
touch -d '2020-03-04 05:06:07' f
bb date -d 01321234; echo "rc=$?"
## date -d 01022534
touch -d '2020-03-04 05:06:07' f
bb date -d 01022534; echo "rc=$?"
## date -d 01026034
touch -d '2020-03-04 05:06:07' f
bb date -d 01026034; echo "rc=$?"
## date -d ' 1234'
touch -d '2020-03-04 05:06:07' f
bb date -d ' 1234'; echo "rc=$?"
## date -d '+1234'
touch -d '2020-03-04 05:06:07' f
bb date -d '+1234'; echo "rc=$?"
## date -d '-1234'
touch -d '2020-03-04 05:06:07' f
bb date -d '-1234'; echo "rc=$?"
## date -d '1 34'
touch -d '2020-03-04 05:06:07' f
bb date -d '1 34'; echo "rc=$?"
## date -d 12
touch -d '2020-03-04 05:06:07' f
bb date -d 12; echo "rc=$?"
## date -d 123456
touch -d '2020-03-04 05:06:07' f
bb date -d 123456; echo "rc=$?"
## date -d 12.5
touch -d '2020-03-04 05:06:07' f
bb date -d 12.5; echo "rc=$?"
## date -d 1234.5
touch -d '2020-03-04 05:06:07' f
bb date -d 1234.5; echo "rc=$?"
## date -d 4
touch -d '2020-03-04 05:06:07' f
bb date -d 4; echo "rc=$?"
## date -d 99999999999999999999
touch -d '2020-03-04 05:06:07' f
bb date -d 99999999999999999999; echo "rc=$?"
## date -d 0102123499999
touch -d '2020-03-04 05:06:07' f
bb date -d 0102123499999; echo "rc=$?"
## date -d @0 -u
touch -d '2020-03-04 05:06:07' f
bb date -d @0 -u; echo "rc=$?"
## date -d @0 -R
touch -d '2020-03-04 05:06:07' f
bb date -d @0 -R; echo "rc=$?"
## date -d @0 -I
touch -d '2020-03-04 05:06:07' f
bb date -d @0 -I; echo "rc=$?"
## date -d @0 -Idate
touch -d '2020-03-04 05:06:07' f
bb date -d @0 -Idate; echo "rc=$?"
## date -d @0 -Ihours
touch -d '2020-03-04 05:06:07' f
bb date -d @0 -Ihours; echo "rc=$?"
## date -d @0 -Iminutes
touch -d '2020-03-04 05:06:07' f
bb date -d @0 -Iminutes; echo "rc=$?"
## date -d @0 -Iseconds
touch -d '2020-03-04 05:06:07' f
bb date -d @0 -Iseconds; echo "rc=$?"
## date -d @0 -Ins
touch -d '2020-03-04 05:06:07' f
bb date -d @0 -Ins; echo "rc=$?"
## date -d @0 -Ih
touch -d '2020-03-04 05:06:07' f
bb date -d @0 -Ih; echo "rc=$?"
## date -d @0 -Ix
touch -d '2020-03-04 05:06:07' f
bb date -d @0 -Ix; echo "rc=$?"
## date -d @0 -I -R
touch -d '2020-03-04 05:06:07' f
bb date -d @0 -I -R; echo "rc=$?"
## date -d @0 -R -I
touch -d '2020-03-04 05:06:07' f
bb date -d @0 -R -I; echo "rc=$?"
## date -d @0 +%A%B%C%D%E%F%G%H%I%J%K%L%M%N%O%P%Q%R%S%T%U%V%W%X%Y%Z
touch -d '2020-03-04 05:06:07' f
bb date -d @0 +%A%B%C%D%E%F%G%H%I%J%K%L%M%N%O%P%Q%R%S%T%U%V%W%X%Y%Z; echo "rc=$?"
## date -d @0 +
touch -d '2020-03-04 05:06:07' f
bb date -d @0 +; echo "rc=$?"
## date -d @0 +%%
touch -d '2020-03-04 05:06:07' f
bb date -d @0 +%%; echo "rc=$?"
## date -d @0 +%-d
touch -d '2020-03-04 05:06:07' f
bb date -d @0 +%-d; echo "rc=$?"
## date -d @0 +%s
touch -d '2020-03-04 05:06:07' f
bb date -d @0 +%s; echo "rc=$?"
## date -d @0 +%z
touch -d '2020-03-04 05:06:07' f
bb date -d @0 +%z; echo "rc=$?"
## date -d @0 +%:z
touch -d '2020-03-04 05:06:07' f
bb date -d @0 +%:z; echo "rc=$?"
## date -d @0 "+a b"
touch -d '2020-03-04 05:06:07' f
bb date -d @0 "+a b"; echo "rc=$?"
## date -d @0 +%Ex%Oy
touch -d '2020-03-04 05:06:07' f
bb date -d @0 +%Ex%Oy; echo "rc=$?"
## date -d @0 -D %s
touch -d '2020-03-04 05:06:07' f
bb date -d @0 -D %s; echo "rc=$?"
## date -D %Y/%m/%d -d 2020/05/06
touch -d '2020-03-04 05:06:07' f
bb date -D %Y/%m/%d -d 2020/05/06; echo "rc=$?"
## date -D %Y/%m/%d -d "2020/05/06 trailing"
touch -d '2020-03-04 05:06:07' f
bb date -D %Y/%m/%d -d "2020/05/06 trailing"; echo "rc=$?"
## date -D %Y/%m/%d -d bad
touch -d '2020-03-04 05:06:07' f
bb date -D %Y/%m/%d -d bad; echo "rc=$?"
## date -D %H:%M -d 12:34 +%T
touch -d '2020-03-04 05:06:07' f
bb date -D %H:%M -d 12:34 +%T; echo "rc=$?"
## date -D %s -d 86400
touch -d '2020-03-04 05:06:07' f
bb date -D %s -d 86400; echo "rc=$?"
## date -D %s 86400
touch -d '2020-03-04 05:06:07' f
bb date -D %s 86400; echo "rc=$?"
## date -D "%Y %j" -d "2020 100" +%F
touch -d '2020-03-04 05:06:07' f
bb date -D "%Y %j" -d "2020 100" +%F; echo "rc=$?"
## date -d 1 -s 2
touch -d '2020-03-04 05:06:07' f
[ "$(id -u)" = 0 ] && echo "skipped as root" || { bb date -d 1 -s 2; echo "rc=$?"; }
## date -s 2020-01-01
touch -d '2020-03-04 05:06:07' f
[ "$(id -u)" = 0 ] && echo "skipped as root" || { bb date -s 2020-01-01; echo "rc=$?"; }
## date -s 2020-01-01 -d @0
touch -d '2020-03-04 05:06:07' f
[ "$(id -u)" = 0 ] && echo "skipped as root" || { bb date -s 2020-01-01 -d @0; echo "rc=$?"; }
## date -s
touch -d '2020-03-04 05:06:07' f
bb date -s; echo "rc=$?"
## date -d
touch -d '2020-03-04 05:06:07' f
bb date -d; echo "rc=$?"
## date -r
touch -d '2020-03-04 05:06:07' f
bb date -r; echo "rc=$?"
## date -r nofile
touch -d '2020-03-04 05:06:07' f
bb date -r nofile; echo "rc=$?"
## date -r f
touch -d '2020-03-04 05:06:07' f
bb date -r f; echo "rc=$?"
## date -r f -d 12:00
touch -d '2020-03-04 05:06:07' f
bb date -r f -d 12:00; echo "rc=$?"
## date -r f +%F
touch -d '2020-03-04 05:06:07' f
bb date -r f +%F; echo "rc=$?"
## date -r f -u +%F
touch -d '2020-03-04 05:06:07' f
bb date -r f -u +%F; echo "rc=$?"
## date -I -d @0 -u
touch -d '2020-03-04 05:06:07' f
bb date -I -d @0 -u; echo "rc=$?"
## date extra
touch -d '2020-03-04 05:06:07' f
bb date extra; echo "rc=$?"
## date -d @0 extra
touch -d '2020-03-04 05:06:07' f
bb date -d @0 extra; echo "rc=$?"
## date -d @0 +%s extra
touch -d '2020-03-04 05:06:07' f
bb date -d @0 +%s extra; echo "rc=$?"
## date +%Y extra
touch -d '2020-03-04 05:06:07' f
bb date +%Y extra; echo "rc=$?"
## date -d @0 --utc
touch -d '2020-03-04 05:06:07' f
bb date -d @0 --utc; echo "rc=$?"
## date -d @0 --date=@5
touch -d '2020-03-04 05:06:07' f
bb date -d @0 --date=@5; echo "rc=$?"
## date --date @5
touch -d '2020-03-04 05:06:07' f
bb date --date @5; echo "rc=$?"
## date --date=@5 --date=@6
touch -d '2020-03-04 05:06:07' f
bb date --date=@5 --date=@6; echo "rc=$?"
## date --rfc-2822 -d @0
touch -d '2020-03-04 05:06:07' f
bb date --rfc-2822 -d @0; echo "rc=$?"
## date --rfc-822 -d @0
touch -d '2020-03-04 05:06:07' f
bb date --rfc-822 -d @0; echo "rc=$?"
## date --reference=f +%s
touch -d '2020-03-04 05:06:07' f
bb date --reference=f +%s; echo "rc=$?"
## date --set=2020-01-01
touch -d '2020-03-04 05:06:07' f
[ "$(id -u)" = 0 ] && echo "skipped as root" || { bb date --set=2020-01-01; echo "rc=$?"; }
## date -d @0 -x
touch -d '2020-03-04 05:06:07' f
bb date -d @0 -x; echo "rc=$?"
## date --help
touch -d '2020-03-04 05:06:07' f
bb date --help; echo "rc=$?"
## date -I --help
touch -d '2020-03-04 05:06:07' f
bb date -I --help; echo "rc=$?"
## date -d @0 -- +%s
touch -d '2020-03-04 05:06:07' f
bb date -d @0 -- +%s; echo "rc=$?"
## date -- -d @0
touch -d '2020-03-04 05:06:07' f
bb date -- -d @0; echo "rc=$?"
## date in America/New_York: -d @0
touch -d '2020-03-04 05:06:07' f
TZ=America/New_York bb date -d @0; echo "rc=$?"
## date in America/New_York: -d @1700000000
touch -d '2020-03-04 05:06:07' f
TZ=America/New_York bb date -d @1700000000; echo "rc=$?"
## date in America/New_York: -d @1720000000 +%Z%z
touch -d '2020-03-04 05:06:07' f
TZ=America/New_York bb date -d @1720000000 +%Z%z; echo "rc=$?"
## date in America/New_York: -d "2020-06-02 03:04"
touch -d '2020-03-04 05:06:07' f
TZ=America/New_York bb date -d "2020-06-02 03:04"; echo "rc=$?"
## date in America/New_York: -d "2020-03-08 02:30"
touch -d '2020-03-04 05:06:07' f
TZ=America/New_York bb date -d "2020-03-08 02:30"; echo "rc=$?"
## date in America/New_York: -d "2020-11-01 01:30"
touch -d '2020-03-04 05:06:07' f
TZ=America/New_York bb date -d "2020-11-01 01:30"; echo "rc=$?"
## date in America/New_York: -d "2020-03-29 01:30"
touch -d '2020-03-04 05:06:07' f
TZ=America/New_York bb date -d "2020-03-29 01:30"; echo "rc=$?"
## date in America/New_York: -d "2020-06-02 03:04 +0530"
touch -d '2020-03-04 05:06:07' f
TZ=America/New_York bb date -d "2020-06-02 03:04 +0530"; echo "rc=$?"
## date in America/New_York: -d 06021234
touch -d '2020-03-04 05:06:07' f
TZ=America/New_York bb date -d 06021234; echo "rc=$?"
## date in America/New_York: -d 2006021234
touch -d '2020-03-04 05:06:07' f
TZ=America/New_York bb date -d 2006021234; echo "rc=$?"
## date in America/New_York: -d @1700000000 -Iseconds
touch -d '2020-03-04 05:06:07' f
TZ=America/New_York bb date -d @1700000000 -Iseconds; echo "rc=$?"
## date in America/New_York: -d @1720000000 -Ihours
touch -d '2020-03-04 05:06:07' f
TZ=America/New_York bb date -d @1720000000 -Ihours; echo "rc=$?"
## date in America/New_York: -d @1720000000 -R
touch -d '2020-03-04 05:06:07' f
TZ=America/New_York bb date -d @1720000000 -R; echo "rc=$?"
## date in America/New_York: -d @1720000000 -u
touch -d '2020-03-04 05:06:07' f
TZ=America/New_York bb date -d @1720000000 -u; echo "rc=$?"
## date in America/New_York: -r f
touch -d '2020-03-04 05:06:07' f
TZ=America/New_York bb date -r f; echo "rc=$?"
## date in America/New_York: -r f +%Z
touch -d '2020-03-04 05:06:07' f
TZ=America/New_York bb date -r f +%Z; echo "rc=$?"
## date in America/New_York: -d 12:34 +%T
touch -d '2020-03-04 05:06:07' f
TZ=America/New_York bb date -d 12:34 +%T; echo "rc=$?"
## date in Asia/Kolkata: -d @0
touch -d '2020-03-04 05:06:07' f
TZ=Asia/Kolkata bb date -d @0; echo "rc=$?"
## date in Asia/Kolkata: -d @1700000000
touch -d '2020-03-04 05:06:07' f
TZ=Asia/Kolkata bb date -d @1700000000; echo "rc=$?"
## date in Asia/Kolkata: -d @1720000000 +%Z%z
touch -d '2020-03-04 05:06:07' f
TZ=Asia/Kolkata bb date -d @1720000000 +%Z%z; echo "rc=$?"
## date in Asia/Kolkata: -d "2020-06-02 03:04"
touch -d '2020-03-04 05:06:07' f
TZ=Asia/Kolkata bb date -d "2020-06-02 03:04"; echo "rc=$?"
## date in Asia/Kolkata: -d "2020-03-08 02:30"
touch -d '2020-03-04 05:06:07' f
TZ=Asia/Kolkata bb date -d "2020-03-08 02:30"; echo "rc=$?"
## date in Asia/Kolkata: -d "2020-11-01 01:30"
touch -d '2020-03-04 05:06:07' f
TZ=Asia/Kolkata bb date -d "2020-11-01 01:30"; echo "rc=$?"
## date in Asia/Kolkata: -d "2020-03-29 01:30"
touch -d '2020-03-04 05:06:07' f
TZ=Asia/Kolkata bb date -d "2020-03-29 01:30"; echo "rc=$?"
## date in Asia/Kolkata: -d "2020-06-02 03:04 +0530"
touch -d '2020-03-04 05:06:07' f
TZ=Asia/Kolkata bb date -d "2020-06-02 03:04 +0530"; echo "rc=$?"
## date in Asia/Kolkata: -d 06021234
touch -d '2020-03-04 05:06:07' f
TZ=Asia/Kolkata bb date -d 06021234; echo "rc=$?"
## date in Asia/Kolkata: -d 2006021234
touch -d '2020-03-04 05:06:07' f
TZ=Asia/Kolkata bb date -d 2006021234; echo "rc=$?"
## date in Asia/Kolkata: -d @1700000000 -Iseconds
touch -d '2020-03-04 05:06:07' f
TZ=Asia/Kolkata bb date -d @1700000000 -Iseconds; echo "rc=$?"
## date in Asia/Kolkata: -d @1720000000 -Ihours
touch -d '2020-03-04 05:06:07' f
TZ=Asia/Kolkata bb date -d @1720000000 -Ihours; echo "rc=$?"
## date in Asia/Kolkata: -d @1720000000 -R
touch -d '2020-03-04 05:06:07' f
TZ=Asia/Kolkata bb date -d @1720000000 -R; echo "rc=$?"
## date in Asia/Kolkata: -d @1720000000 -u
touch -d '2020-03-04 05:06:07' f
TZ=Asia/Kolkata bb date -d @1720000000 -u; echo "rc=$?"
## date in Asia/Kolkata: -r f
touch -d '2020-03-04 05:06:07' f
TZ=Asia/Kolkata bb date -r f; echo "rc=$?"
## date in Asia/Kolkata: -r f +%Z
touch -d '2020-03-04 05:06:07' f
TZ=Asia/Kolkata bb date -r f +%Z; echo "rc=$?"
## date in Asia/Kolkata: -d 12:34 +%T
touch -d '2020-03-04 05:06:07' f
TZ=Asia/Kolkata bb date -d 12:34 +%T; echo "rc=$?"
## date in Australia/Lord_Howe: -d @0
touch -d '2020-03-04 05:06:07' f
TZ=Australia/Lord_Howe bb date -d @0; echo "rc=$?"
## date in Australia/Lord_Howe: -d @1700000000
touch -d '2020-03-04 05:06:07' f
TZ=Australia/Lord_Howe bb date -d @1700000000; echo "rc=$?"
## date in Australia/Lord_Howe: -d @1720000000 +%Z%z
touch -d '2020-03-04 05:06:07' f
TZ=Australia/Lord_Howe bb date -d @1720000000 +%Z%z; echo "rc=$?"
## date in Australia/Lord_Howe: -d "2020-06-02 03:04"
touch -d '2020-03-04 05:06:07' f
TZ=Australia/Lord_Howe bb date -d "2020-06-02 03:04"; echo "rc=$?"
## date in Australia/Lord_Howe: -d "2020-03-08 02:30"
touch -d '2020-03-04 05:06:07' f
TZ=Australia/Lord_Howe bb date -d "2020-03-08 02:30"; echo "rc=$?"
## date in Australia/Lord_Howe: -d "2020-11-01 01:30"
touch -d '2020-03-04 05:06:07' f
TZ=Australia/Lord_Howe bb date -d "2020-11-01 01:30"; echo "rc=$?"
## date in Australia/Lord_Howe: -d "2020-03-29 01:30"
touch -d '2020-03-04 05:06:07' f
TZ=Australia/Lord_Howe bb date -d "2020-03-29 01:30"; echo "rc=$?"
## date in Australia/Lord_Howe: -d "2020-06-02 03:04 +0530"
touch -d '2020-03-04 05:06:07' f
TZ=Australia/Lord_Howe bb date -d "2020-06-02 03:04 +0530"; echo "rc=$?"
## date in Australia/Lord_Howe: -d 06021234
touch -d '2020-03-04 05:06:07' f
TZ=Australia/Lord_Howe bb date -d 06021234; echo "rc=$?"
## date in Australia/Lord_Howe: -d 2006021234
touch -d '2020-03-04 05:06:07' f
TZ=Australia/Lord_Howe bb date -d 2006021234; echo "rc=$?"
## date in Australia/Lord_Howe: -d @1700000000 -Iseconds
touch -d '2020-03-04 05:06:07' f
TZ=Australia/Lord_Howe bb date -d @1700000000 -Iseconds; echo "rc=$?"
## date in Australia/Lord_Howe: -d @1720000000 -Ihours
touch -d '2020-03-04 05:06:07' f
TZ=Australia/Lord_Howe bb date -d @1720000000 -Ihours; echo "rc=$?"
## date in Australia/Lord_Howe: -d @1720000000 -R
touch -d '2020-03-04 05:06:07' f
TZ=Australia/Lord_Howe bb date -d @1720000000 -R; echo "rc=$?"
## date in Australia/Lord_Howe: -d @1720000000 -u
touch -d '2020-03-04 05:06:07' f
TZ=Australia/Lord_Howe bb date -d @1720000000 -u; echo "rc=$?"
## date in Australia/Lord_Howe: -r f
touch -d '2020-03-04 05:06:07' f
TZ=Australia/Lord_Howe bb date -r f; echo "rc=$?"
## date in Australia/Lord_Howe: -r f +%Z
touch -d '2020-03-04 05:06:07' f
TZ=Australia/Lord_Howe bb date -r f +%Z; echo "rc=$?"
## date in Australia/Lord_Howe: -d 12:34 +%T
touch -d '2020-03-04 05:06:07' f
TZ=Australia/Lord_Howe bb date -d 12:34 +%T; echo "rc=$?"
## date in Europe/London: -d @0
touch -d '2020-03-04 05:06:07' f
TZ=Europe/London bb date -d @0; echo "rc=$?"
## date in Europe/London: -d @1700000000
touch -d '2020-03-04 05:06:07' f
TZ=Europe/London bb date -d @1700000000; echo "rc=$?"
## date in Europe/London: -d @1720000000 +%Z%z
touch -d '2020-03-04 05:06:07' f
TZ=Europe/London bb date -d @1720000000 +%Z%z; echo "rc=$?"
## date in Europe/London: -d "2020-06-02 03:04"
touch -d '2020-03-04 05:06:07' f
TZ=Europe/London bb date -d "2020-06-02 03:04"; echo "rc=$?"
## date in Europe/London: -d "2020-03-08 02:30"
touch -d '2020-03-04 05:06:07' f
TZ=Europe/London bb date -d "2020-03-08 02:30"; echo "rc=$?"
## date in Europe/London: -d "2020-11-01 01:30"
touch -d '2020-03-04 05:06:07' f
TZ=Europe/London bb date -d "2020-11-01 01:30"; echo "rc=$?"
## date in Europe/London: -d "2020-03-29 01:30"
touch -d '2020-03-04 05:06:07' f
TZ=Europe/London bb date -d "2020-03-29 01:30"; echo "rc=$?"
## date in Europe/London: -d "2020-06-02 03:04 +0530"
touch -d '2020-03-04 05:06:07' f
TZ=Europe/London bb date -d "2020-06-02 03:04 +0530"; echo "rc=$?"
## date in Europe/London: -d 06021234
touch -d '2020-03-04 05:06:07' f
TZ=Europe/London bb date -d 06021234; echo "rc=$?"
## date in Europe/London: -d 2006021234
touch -d '2020-03-04 05:06:07' f
TZ=Europe/London bb date -d 2006021234; echo "rc=$?"
## date in Europe/London: -d @1700000000 -Iseconds
touch -d '2020-03-04 05:06:07' f
TZ=Europe/London bb date -d @1700000000 -Iseconds; echo "rc=$?"
## date in Europe/London: -d @1720000000 -Ihours
touch -d '2020-03-04 05:06:07' f
TZ=Europe/London bb date -d @1720000000 -Ihours; echo "rc=$?"
## date in Europe/London: -d @1720000000 -R
touch -d '2020-03-04 05:06:07' f
TZ=Europe/London bb date -d @1720000000 -R; echo "rc=$?"
## date in Europe/London: -d @1720000000 -u
touch -d '2020-03-04 05:06:07' f
TZ=Europe/London bb date -d @1720000000 -u; echo "rc=$?"
## date in Europe/London: -r f
touch -d '2020-03-04 05:06:07' f
TZ=Europe/London bb date -r f; echo "rc=$?"
## date in Europe/London: -r f +%Z
touch -d '2020-03-04 05:06:07' f
TZ=Europe/London bb date -r f +%Z; echo "rc=$?"
## date in Europe/London: -d 12:34 +%T
touch -d '2020-03-04 05:06:07' f
TZ=Europe/London bb date -d 12:34 +%T; echo "rc=$?"
## date prints the current time in the default format
bb date | grep -Eq '^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9][0-9] [0-9:]{8} UTC [0-9]{4}$' && echo ok
## date -u prints the current time in UTC
bb date -u | grep -Eq '^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9][0-9] [0-9:]{8} UTC [0-9]{4}$' && echo ok
## date current year format
[ "$(bb date +%Y)" = "$(date +%Y)" ] && echo ok
## date format longer than the buffer
bb date -d @0 +"$(printf 'x%.0s' $(seq 1 2000))" | wc -c
## date format of exactly 1023 bytes
bb date -d @0 +"$(printf 'x%.0s' $(seq 1 1023))" | wc -c
## date format of exactly 1024 bytes
bb date -d @0 +"$(printf 'x%.0s' $(seq 1 1024))" | wc -c
## date format with a conversion straddling the buffer end
bb date -d @0 +"$(printf 'x%.0s' $(seq 1 1020))%Y%Y" | wc -c
## date format with a conversion past the buffer end
bb date -d @0 +"$(printf 'x%.0s' $(seq 1 1022))%Y" | od -c | tail -3
## date -r on a missing file in a message
bb date -r nofile; echo "rc=$?"
## date -r directory
mkdir d; touch -d @86400 d; bb date -r d +%s
## date -r with nanoseconds in the file time
touch -d '@5.123456789' f; bb date -r f +%s; bb date -r f -Ins
## date to /dev/full
bb date -d @0 > /dev/full; echo "rc=$?"
## date unicode and escapes in a format
bb date -d @0 +'%Y é \n %%'
## date -s with an invalid date never sets the clock
bb date -s garbage; echo "rc=$?"; bb date -s '2020-13-45'; echo "rc=$?"
## date can't set date as an ordinary user
[ "$(id -u)" = 0 ] && echo "can't set date: skipped as root" || { bb date -s '2020-01-02 03:04:05'; echo "rc=$?"; bb date 010203042020; echo "rc=$?"; }
