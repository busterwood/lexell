## last on an empty file
: > w; bb last -f w; echo "rc=$?"
## last missing file
bb last -f nonexistent; echo "rc=$?"
## last real wtmp does not fail
bb last -f /var/log/wtmp >/dev/null; echo "rc=$?"
## last real wtmp footer
bb last | tail -1 | sed -E 's/begins .*/begins DATE/'
## last login and logout
python3 - <<'PY'
import struct
def rec(t,pid,line,user,host,sec):
    r=struct.pack('<hxxi32s4s32s256s',t,pid,line.encode(),b'',user.encode(),host.encode())
    r+=struct.pack('<hh',0,0)+struct.pack('<iii',0,sec,0)+b'\0'*16+b'\0'*20
    return r.ljust(384,b'\0')
open('w','wb').write(rec(7,1234,'pts/1','alice','10.0.0.1',1700000000)+rec(8,1234,'pts/1','','',1700003600))
PY
bb last -f w
## last reboot records
python3 - <<'PY'
import struct
def rec(t,pid,line,user,host,sec):
    r=struct.pack('<hxxi32s4s32s256s',t,pid,line.encode(),b'',user.encode(),host.encode())
    r+=struct.pack('<hh',0,0)+struct.pack('<iii',0,sec,0)+b'\0'*16+b'\0'*20
    return r.ljust(384,b'\0')
open('w','wb').write(rec(2,0,'~','reboot','5.15.0',1700000000)+rec(7,2000000000,'tty1','bob','',1700000100)+rec(8,2000000000,'tty1','','',1700000700)+rec(1,ord('0'),'~','shutdown','',1700010000)+rec(2,0,'~','reboot','5.15.0',1700020000))
PY
bb last -f w
## last crash and gone
python3 - <<'PY'
import struct
def rec(t,pid,line,user,host,sec):
    r=struct.pack('<hxxi32s4s32s256s',t,pid,line.encode(),b'',user.encode(),host.encode())
    r+=struct.pack('<hh',0,0)+struct.pack('<iii',0,sec,0)+b'\0'*16+b'\0'*20
    return r.ljust(384,b'\0')
open('w','wb').write(rec(2,0,'~','reboot','k',1700000000)+rec(7,2000000000,'pts/2','carol','h',1700000500)+rec(2,0,'~','reboot','k',1700100000)+rec(7,2000000001,'pts/3','dave','h',1700100500))
PY
bb last -f w
## last still logged in with a live pid (pid 1)
python3 - <<'PY'
import struct
def rec(t,pid,line,user,host,sec):
    r=struct.pack('<hxxi32s4s32s256s',t,pid,line.encode(),b'',user.encode(),host.encode())
    r+=struct.pack('<hh',0,0)+struct.pack('<iii',0,sec,0)+b'\0'*16+b'\0'*20
    return r.ljust(384,b'\0')
open('w','wb').write(rec(7,1,'pts/9','erin','here',1700000000))
PY
bb last -f w
## last wide host column
python3 - <<'PY'
import struct
def rec(t,pid,line,user,host,sec):
    r=struct.pack('<hxxi32s4s32s256s',t,pid,line.encode(),b'',user.encode(),host.encode())
    r+=struct.pack('<hh',0,0)+struct.pack('<iii',0,sec,0)+b'\0'*16+b'\0'*20
    return r.ljust(384,b'\0')
open('w','wb').write(rec(7,1,'pts/1','frank','2001:db8:85a3:0000:0000:8a2e:0370:7334',1700000000)+rec(8,1,'pts/1','','',1700000060))
PY
bb last -f w; bb last -W -f w
## last long user and line names
python3 - <<'PY'
import struct
def rec(t,pid,line,user,host,sec):
    r=struct.pack('<hxxi32s4s32s256s',t,pid,line.encode(),b'',user.encode(),host.encode())
    r+=struct.pack('<hh',0,0)+struct.pack('<iii',0,sec,0)+b'\0'*16+b'\0'*20
    return r.ljust(384,b'\0')
open('w','wb').write(rec(7,1,'pts/123456789012345','averyveryverylongusername','host',1700000000)+rec(8,1,'pts/123456789012345','','',1700090000))
PY
bb last -f w
## last duration over a day
python3 - <<'PY'
import struct
def rec(t,pid,line,user,host,sec):
    r=struct.pack('<hxxi32s4s32s256s',t,pid,line.encode(),b'',user.encode(),host.encode())
    r+=struct.pack('<hh',0,0)+struct.pack('<iii',0,sec,0)+b'\0'*16+b'\0'*20
    return r.ljust(384,b'\0')
open('w','wb').write(rec(7,1,'pts/1','gina','',1700000000)+rec(8,1,'pts/1','','',1700000000+3*86400+5*3600+7*60+9))
PY
bb last -f w
## last interleaved sessions on the same line
python3 - <<'PY'
import struct
def rec(t,pid,line,user,host,sec):
    r=struct.pack('<hxxi32s4s32s256s',t,pid,line.encode(),b'',user.encode(),host.encode())
    r+=struct.pack('<hh',0,0)+struct.pack('<iii',0,sec,0)+b'\0'*16+b'\0'*20
    return r.ljust(384,b'\0')
w=b''
for i in range(4):
    w+=rec(7,10+i,'pts/1','user%d'%i,'',1700000000+i*1000)+rec(8,10+i,'pts/1','','',1700000500+i*1000)
open('w','wb').write(w)
PY
bb last -f w
## last runlevel changes
python3 - <<'PY'
import struct
def rec(t,pid,line,user,host,sec):
    r=struct.pack('<hxxi32s4s32s256s',t,pid,line.encode(),b'',user.encode(),host.encode())
    r+=struct.pack('<hh',0,0)+struct.pack('<iii',0,sec,0)+b'\0'*16+b'\0'*20
    return r.ljust(384,b'\0')
open('w','wb').write(rec(7,1,'pts/1','hal','',1700000000)+rec(1,ord('6'),'~','runlevel','',1700000500)+rec(7,2,'pts/1','ivy','',1700001000)+rec(1,ord('3'),'~','runlevel','',1700001500))
PY
bb last -f w
## last date change records are ignored
python3 - <<'PY'
import struct
def rec(t,pid,line,user,host,sec):
    r=struct.pack('<hxxi32s4s32s256s',t,pid,line.encode(),b'',user.encode(),host.encode())
    r+=struct.pack('<hh',0,0)+struct.pack('<iii',0,sec,0)+b'\0'*16+b'\0'*20
    return r.ljust(384,b'\0')
open('w','wb').write(rec(4,0,'|','date','',1700000000)+rec(3,0,'{','date','',1700000100)+rec(7,1,'pts/1','jo','',1700000200))
PY
bb last -f w
## last truncated record is ignored
python3 - <<'PY'
import struct
def rec(t,pid,line,user,host,sec):
    r=struct.pack('<hxxi32s4s32s256s',t,pid,line.encode(),b'',user.encode(),host.encode())
    r+=struct.pack('<hh',0,0)+struct.pack('<iii',0,sec,0)+b'\0'*16+b'\0'*20
    return r.ljust(384,b'\0')
open('w','wb').write(rec(7,1,'pts/1','kim','',1700000000)+b'x'*100)
PY
bb last -f w
## last init and login processes are not sessions
python3 - <<'PY'
import struct
def rec(t,pid,line,user,host,sec):
    r=struct.pack('<hxxi32s4s32s256s',t,pid,line.encode(),b'',user.encode(),host.encode())
    r+=struct.pack('<hh',0,0)+struct.pack('<iii',0,sec,0)+b'\0'*16+b'\0'*20
    return r.ljust(384,b'\0')
open('w','wb').write(rec(6,5,'tty2','LOGIN','',1700000000)+rec(5,6,'tty3','','',1700000100)+rec(7,1,'tty4','leo','',1700000200))
PY
bb last -f w
## last file is a directory
bb last -f .; echo "rc=$?"
## last bad option
bb last -z; echo "rc=$?"
## last missing option argument
bb last -f; echo "rc=$?"
## last --help
bb last --help; echo "rc=$?"
