## stty no arguments
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S"
## stty print all
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -a"
## stty print all on a narrow window
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; PCOLS=40 PROWS=10 pt "$S -a"
## stty print all with COLUMNS
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "COLUMNS=30 $S -a"
## stty print all piped
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -a | cat"
## stty print all piped with COLUMNS
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "COLUMNS=50 $S -a | cat"
## stty print recoverable
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -g"
## stty print speed
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S speed"
## stty print size
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S size"
## stty print size with other window
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; PROWS=7 PCOLS=33 pt "$S size"
## stty print size with LINES and COLUMNS
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; PROWS=7 PCOLS=33 pt "LINES=50 COLUMNS=60 $S size"
## stty set rows and columns
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S rows 30 cols 100; $S size; $S -a"
## stty set columns alias
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S columns 90; $S size"
## stty rows with a suffix
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S rows 2k; $S size"
## stty rows zero is rejected
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S rows 0; echo rc=\$?"
## stty rows needs a number
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S rows abc; echo rc=\$?"
## stty rows needs an argument
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S rows"
## stty line discipline
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S line 1; $S -a | head -3; $S line 0"
## stty combination mode sane
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S sane; $S -a"
## stty combination mode raw
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S raw; $S -a"
## stty combination mode -raw
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S -raw; $S -a"
## stty combination mode cooked
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S cooked; $S -a"
## stty combination mode -cooked
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S -cooked; $S -a"
## stty combination mode evenp
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S evenp; $S -a"
## stty combination mode -evenp
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S -evenp; $S -a"
## stty combination mode parity
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S parity; $S -a"
## stty combination mode -parity
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S -parity; $S -a"
## stty combination mode oddp
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S oddp; $S -a"
## stty combination mode -oddp
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S -oddp; $S -a"
## stty combination mode nl
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S nl; $S -a"
## stty combination mode -nl
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S -nl; $S -a"
## stty combination mode ek
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S ek; $S -a"
## stty combination mode cbreak
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S cbreak; $S -a"
## stty combination mode -cbreak
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S -cbreak; $S -a"
## stty combination mode pass8
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S pass8; $S -a"
## stty combination mode -pass8
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S -pass8; $S -a"
## stty combination mode litout
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S litout; $S -a"
## stty combination mode -litout
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S -litout; $S -a"
## stty combination mode crt
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S crt; $S -a"
## stty combination mode dec
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S dec; $S -a"
## stty combination mode decctlq
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S decctlq; $S -a"
## stty combination mode -decctlq
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S -decctlq; $S -a"
## stty combination mode tabs
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S tabs; $S -a"
## stty combination mode -tabs
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S -tabs; $S -a"
## stty combination mode lcase
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S lcase; $S -a"
## stty combination mode -lcase
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S -lcase; $S -a"
## stty combination mode LCASE
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S LCASE; $S -a"
## stty combination mode -LCASE
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S sane; $S -LCASE; $S -a"
## stty control mode parenb
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S parenb; $S -a"
## stty control mode -parenb
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -parenb; $S -a"
## stty control mode parodd
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S parodd; $S -a"
## stty control mode -parodd
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -parodd; $S -a"
## stty control mode cmspar
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S cmspar; $S -a"
## stty control mode cs5
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S cs5; $S -a"
## stty control mode cs6
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S cs6; $S -a"
## stty control mode cs7
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S cs7; $S -a"
## stty control mode cs8
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S cs8; $S -a"
## stty control mode hupcl
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S hupcl; $S -a"
## stty control mode -hupcl
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -hupcl; $S -a"
## stty control mode hup
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S hup; $S -a"
## stty control mode -hup
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -hup; $S -a"
## stty control mode cstopb
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S cstopb; $S -a"
## stty control mode -cstopb
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -cstopb; $S -a"
## stty control mode -cread
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -cread; $S -a"
## stty control mode cread
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S cread; $S -a"
## stty control mode clocal
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S clocal; $S -a"
## stty control mode -clocal
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -clocal; $S -a"
## stty control mode crtscts
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S crtscts; $S -a"
## stty control mode -crtscts
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -crtscts; $S -a"
## stty input mode ignbrk
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S ignbrk; $S -a"
## stty input mode -brkint
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -brkint; $S -a"
## stty input mode ignpar
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S ignpar; $S -a"
## stty input mode parmrk
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S parmrk; $S -a"
## stty input mode inpck
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S inpck; $S -a"
## stty input mode istrip
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S istrip; $S -a"
## stty input mode inlcr
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S inlcr; $S -a"
## stty input mode igncr
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S igncr; $S -a"
## stty input mode -icrnl
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -icrnl; $S -a"
## stty input mode ixon
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S ixon; $S -a"
## stty input mode -ixon
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -ixon; $S -a"
## stty input mode ixoff
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S ixoff; $S -a"
## stty input mode tandem
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S tandem; $S -a"
## stty input mode iuclc
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S iuclc; $S -a"
## stty input mode ixany
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S ixany; $S -a"
## stty input mode -imaxbel
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -imaxbel; $S -a"
## stty input mode iutf8
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S iutf8; $S -a"
## stty input mode -iutf8
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -iutf8; $S -a"
## stty output mode -opost
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -opost; $S -a"
## stty output mode olcuc
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S olcuc; $S -a"
## stty output mode ocrnl
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S ocrnl; $S -a"
## stty output mode -onlcr
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -onlcr; $S -a"
## stty output mode onocr
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S onocr; $S -a"
## stty output mode onlret
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S onlret; $S -a"
## stty output mode ofill
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S ofill; $S -a"
## stty output mode ofdel
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S ofdel; $S -a"
## stty output mode nl1
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S nl1; $S -a"
## stty output mode cr1
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S cr1; $S -a"
## stty output mode cr2
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S cr2; $S -a"
## stty output mode cr3
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S cr3; $S -a"
## stty output mode tab1
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S tab1; $S -a"
## stty output mode tab2
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S tab2; $S -a"
## stty output mode tab3
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S tab3; $S -a"
## stty output mode bs1
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S bs1; $S -a"
## stty output mode vt1
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S vt1; $S -a"
## stty output mode ff1
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S ff1; $S -a"
## stty output mode nl0
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S nl0; $S -a"
## stty output mode tab0
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S tab0; $S -a"
## stty local mode -isig
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -isig; $S -a"
## stty local mode -icanon
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -icanon; $S -a"
## stty local mode -iexten
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -iexten; $S -a"
## stty local mode -echo
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -echo; $S -a"
## stty local mode -echoe
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -echoe; $S -a"
## stty local mode crterase
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S crterase; $S -a"
## stty local mode -crterase
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -crterase; $S -a"
## stty local mode -echok
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -echok; $S -a"
## stty local mode echonl
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S echonl; $S -a"
## stty local mode noflsh
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S noflsh; $S -a"
## stty local mode xcase
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S xcase; $S -a"
## stty local mode tostop
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S tostop; $S -a"
## stty local mode echoprt
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S echoprt; $S -a"
## stty local mode prterase
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S prterase; $S -a"
## stty local mode -echoctl
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -echoctl; $S -a"
## stty local mode ctlecho
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S ctlecho; $S -a"
## stty local mode -echoke
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -echoke; $S -a"
## stty local mode crtkill
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S crtkill; $S -a"
## stty local mode flusho
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S flusho; $S -a"
## stty local mode extproc
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S extproc; $S -a"
## stty local mode -extproc
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -extproc; $S -a"
## stty several modes at once
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -echo -icanon cs7 parenb ixoff; $S -a"
## stty modes shown in the short listing
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -echo -icrnl ignbrk; $S"
## stty control char with caret
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S intr ^A kill ^U quit ^\\; $S -a"
## stty control char with delete
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S erase ^?; $S -a"
## stty control char undefined
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S eof ^-; $S eol undef; $S -a"
## stty control char single character
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S start x stop y; $S -a"
## stty control char numeric
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S susp 26 eof 0x05 eol 8; $S -a"
## stty control char caret junk
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S intr ^Cjunk; $S -a"
## stty control char high values
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S eol 200 eol2 255; $S -a"
## stty control char out of range
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S intr 300; echo rc=\$?"
## stty control char bad number
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S intr abc; echo rc=\$?"
## stty control char missing argument
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S intr; echo rc=\$?"
## stty control char rprnt werase lnext flush
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S rprnt ^A werase ^B lnext ^C flush ^D swtch ^E eol2 ^F; $S -a"
## stty min and time
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -icanon min 3 time 5; $S -a"
## stty min and time with suffix
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -icanon min 1b time 1k; $S -a"
## stty min too large
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S min 256; echo rc=\$?"
## stty baud rate
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S 9600; $S speed; $S 115200; $S speed; $S 0; $S speed"
## stty baud rate invalid
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S 12345; echo rc=\$?"
## stty baud rate not a number
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S fast; echo rc=\$?"
## stty ispeed and ospeed
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S ispeed 19200 ospeed 9600; $S -a; $S speed"
## stty ispeed alone
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S 9600; $S ispeed 1200; $S -a"
## stty ospeed alone
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S 9600; $S ospeed 2400; $S -a"
## stty high baud rates
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S 460800; $S speed; $S 1000000; $S speed; $S 4000000; $S speed"
## stty speed missing argument
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S ispeed; echo rc=\$?"
## stty recoverable round trip
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "s=\$($S -g); $S sane raw -echo; $S \$s; test \"\$s\" = \"\$($S -g)\" && echo same"
## stty recoverable bad string
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S 500:5:bf:8a3b:3:1c; echo rc=\$?"
## stty recoverable too many fields
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S \$($S -g):0; echo rc=\$?"
## stty recoverable with leading space fields
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S \"\$($S -g)\"; echo rc=\$?; $S -g"
## stty device option
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -F \$(tty) -a"
## stty device option attached
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -F\$(tty) -g"
## stty device option set
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -F \$(tty) -echo; $S -a"
## stty device option twice
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -F /dev/null -F /dev/null; echo rc=\$?"
## stty device option missing argument
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -F; echo rc=\$?"
## stty device option not a terminal
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -F /dev/null; echo rc=\$?"
## stty device option missing file
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -F /nonexistent/tty; echo rc=\$?"
## stty stdin not a terminal
bb stty </dev/null; echo rc=$?
## stty stdin not a terminal with modes
bb stty -echo </dev/null; echo rc=$?
## stty stdin not a terminal print all
bb stty -a </dev/null; echo rc=$?
## stty stdin is a pipe
echo | bb stty -g; echo rc=$?
## stty invalid option
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -x; echo rc=\$?"
## stty invalid argument
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S foo; echo rc=\$?"
## stty mode that cannot be reversed
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -cs8; echo rc=\$?"
## stty mode not reversible with a dash
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -sane; echo rc=\$?"
## stty lone dash is ignored
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -; echo rc=\$?"
## stty print all and recoverable
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -a -g; echo rc=\$?"
## stty print all with modes
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -a raw; echo rc=\$?"
## stty print recoverable with modes
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -g echo; echo rc=\$?"
## stty combined options
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -ag; echo rc=\$?"
## stty option a twice
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -aa | head -3"
## stty first pass checks before any change
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -echo bogus; echo rc=\$?; $S -a | grep -c -- -echo"
## stty options after modes
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -echo -a; echo rc=\$?"
## stty size twice and speed in one call
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S size speed size"
## stty window size reports
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S rows 10 cols 20; $S -a | head -2"
## stty sane restores defaults
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -echo -icanon -isig raw min 4 intr ^X; $S sane; $S -a"
## stty sane on top of raw
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S raw; $S sane; $S -g"
## stty cooked after raw
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S raw; $S cooked; $S -a"
## stty ek sets erase and kill
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S erase x kill y; $S ek; $S -a"
## stty dec sets control chars
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S dec; $S -a"
## stty pass8 and litout round trip
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S litout; $S -a; $S -litout; $S -a"
## stty evenp then oddp
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S evenp; $S -a; $S oddp; $S -a"
## stty setting echo changes the terminal
pt() { python3 -c 'import os,pty,sys,fcntl,termios,struct
rows=int(os.environ.get("PROWS","24")); cols=int(os.environ.get("PCOLS","80"))
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",rows,cols,0,0))
    os.execvp("sh",["sh","-c",sys.argv[1]])
out=b""
while True:
    try: d=os.read(fd,4096)
    except OSError: break
    if not d: break
    out+=d
_,st=os.waitpid(pid,0)
sys.stdout.write(out.decode("latin1").replace("\r\n","\n"))
print("rc=%d"%(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128+os.WTERMSIG(st)))' "$1"; }; S=$BB_LINKS/stty; pt "$S -echo; $S -g; $S echo; $S -g"
