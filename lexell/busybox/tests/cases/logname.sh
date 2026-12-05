## logname with argument
bb logname x; echo "rc=$?"
## logname with option
bb logname -x; echo "rc=$?"
## logname without a login (no controlling terminal)
bb logname 2>&1 </dev/null | sed 's/[^:]*: //' | sed -n 1p | awk '{print NF > 0}'
## logname rc
bb logname >/dev/null 2>&1; echo "rc=$?"
## logname stderr text
bb logname 2>&1 >/dev/null | head -1
## logname full device
bb logname > /dev/full 2>/dev/null; echo "rc=$?"
## logname under setsid
setsid bb logname 2>&1 </dev/null; echo "rc=$?"
## logname with LOGNAME set
LOGNAME=nobody bb logname 2>&1 | awk '{print $0 != "nobody"}'; echo done
