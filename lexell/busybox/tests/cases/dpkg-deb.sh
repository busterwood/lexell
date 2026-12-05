## dpkg-deb -c lists the data
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb; echo "rc=$?"; ls
## dpkg-deb --contents is not an option
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb --contents a.deb 2>&1 | head -3; echo "rc=$?"
## dpkg-deb -e extracts the control files to DEBIAN
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -e a.deb; echo "rc=$?"; find DEBIAN | sort; cat DEBIAN/control
## dpkg-deb -e to a directory
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -e a.deb ctl; echo "rc=$?"; find ctl | sort
## dpkg-deb -f prints the control file
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -f a.deb; echo "rc=$?"
## dpkg-deb -f with a directory shows usage
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -f a.deb x 2>&1 | head -3; echo "rc=$?"
## dpkg-deb -c with a directory shows usage
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb x 2>&1 | head -3; echo "rc=$?"
## dpkg-deb -x extracts
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -x a.deb out; echo "rc=$?"; find out | sort; ls -l out/bin | awk '{print $1, $9, $10, $11}'
## dpkg-deb -X verbose
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -X a.deb out; echo "rc=$?"; find out | sort
## dpkg-deb -x without a directory shows usage
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -x a.deb 2>&1 | head -3; echo "rc=$?"
## dpkg-deb -x into an existing directory
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
PY
rm -rf __pycache__ mk.py
mkdir out; bb dpkg-deb -x a.deb out; echo "rc=$?"; ls out
## dpkg-deb -x with a relative nested directory
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -x a.deb out/deep; echo "rc=$?"; ls
## dpkg-deb file modes
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -x a.deb out; stat -c '%a %n' out/bin/hello
## dpkg-deb bz2 members
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb', comp='bz2')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb; echo "rc=$?"; bb dpkg-deb -f a.deb | head -2; bb dpkg-deb -x a.deb out; find out | sort
## dpkg-deb xz members
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb', comp='xz')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb; echo "rc=$?"; bb dpkg-deb -f a.deb | head -2; bb dpkg-deb -x a.deb out; find out | sort
## dpkg-deb lzma members
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb', comp='lzma')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb; echo "rc=$?"; bb dpkg-deb -f a.deb | head -2; bb dpkg-deb -x a.deb out; find out | sort
## dpkg-deb none members
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb', comp='none')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb; echo "rc=$?"; bb dpkg-deb -f a.deb | head -2; bb dpkg-deb -x a.deb out; find out | sort
## dpkg-deb data before control
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb', order='dc')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -x a.deb out; echo "rc=$?"; find out | sort; bb dpkg-deb -f a.deb; echo "rc=$?"
## dpkg-deb only data
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb', order='d')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -f a.deb; echo "rc=$?"; bb dpkg-deb -c a.deb
## dpkg-deb only control
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb', order='c')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -f a.deb; echo "rc=$?"; bb dpkg-deb -c a.deb; echo "rc=$?"
## dpkg-deb unknown member names
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb', names=('ctl.tar.gz', 'dat.tar.gz'))
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb; echo "rc=$?"; bb dpkg-deb -f a.deb; echo "rc=$?"
## dpkg-deb member without extension
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb', names=('control.tar.gz', 'data.tar.gz'))
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb | head -2
## dpkg-deb from stdin
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -f - < a.deb; echo "rc=$?"; cat a.deb | bb dpkg-deb -c - 2>&1 | head -3; echo "rc=$?"
## dpkg-deb missing file
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c nofile.deb; echo "rc=$?"
## dpkg-deb no arguments
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
PY
rm -rf __pycache__ mk.py
bb dpkg-deb 2>&1 | head -3; echo "rc=$?"
## dpkg-deb no action
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb a.deb 2>&1 | head -3; echo "rc=$?"
## dpkg-deb two actions
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c -e a.deb 2>&1 | head -3; echo "rc=$?"
## dpkg-deb too many arguments
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -x a.deb out extra 2>&1 | head -3; echo "rc=$?"
## dpkg-deb invalid ar magic
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb', magic=b'!<arcX>\n')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb; echo "rc=$?"
## dpkg-deb not an ar file
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
PY
rm -rf __pycache__ mk.py
head -c 500 /dev/zero > a.deb; bb dpkg-deb -c a.deb; echo "rc=$?"
## dpkg-deb empty file
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
PY
rm -rf __pycache__ mk.py
: > a.deb; bb dpkg-deb -c a.deb; echo "rc=$?"
## dpkg-deb ar magic only
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
PY
rm -rf __pycache__ mk.py
printf '!<arch>\n' > a.deb; bb dpkg-deb -c a.deb; echo "rc=$?"
## dpkg-deb bad member magic
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
d = bytearray(open('a.deb', 'rb').read()); d[8 + 58] = ord('x'); open('a.deb', 'wb').write(bytes(d))
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb; echo "rc=$?"
## dpkg-deb bad size field
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
d = bytearray(open('a.deb', 'rb').read()); d[8 + 48:8 + 58] = b'12x       '; open('a.deb', 'wb').write(bytes(d))
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb; echo "rc=$?"
## dpkg-deb empty size field
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
d = bytearray(open('a.deb', 'rb').read()); d[8 + 48:8 + 58] = b'          '; open('a.deb', 'wb').write(bytes(d))
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb; echo "rc=$?"
## dpkg-deb bad mode field
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
d = bytearray(open('a.deb', 'rb').read()); d[8 + 40:8 + 48] = b'99999999'; open('a.deb', 'wb').write(bytes(d))
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb; echo "rc=$?"
## dpkg-deb bad date field
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
d = bytearray(open('a.deb', 'rb').read()); d[8 + 16:8 + 28] = b'abc         '; open('a.deb', 'wb').write(bytes(d))
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb; echo "rc=$?"
## dpkg-deb huge number field
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
d = bytearray(open('a.deb', 'rb').read()); d[8 + 28:8 + 34] = b'999999'; d[8 + 16:8 + 28] = b'99999999999 '; open('a.deb', 'wb').write(bytes(d))
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb; echo "rc=$?"
## dpkg-deb long filename member
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
d = bytearray(open('a.deb', 'rb').read()); d[8 + 0:8 + 16] = b'//              '; open('a.deb', 'wb').write(bytes(d))
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb; echo "rc=$?"
## dpkg-deb long name reference
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
d = bytearray(open('a.deb', 'rb').read()); d[8 + 0:8 + 16] = b'/0              '; open('a.deb', 'wb').write(bytes(d))
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb; echo "rc=$?"
## dpkg-deb symbol table member is skipped
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb', magic=b'!<arch>\n' + arm('/', b'\0\0\0\0'))
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb; echo "rc=$?"
## dpkg-deb members separated by a newline
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
d = open('a.deb', 'rb').read()
open('a.deb', 'wb').write(d)
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -x a.deb out; find out | sort
## dpkg-deb odd sized member padding
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb', cfiles=[('./control', b'Package: x\n', 0o644)])
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -f a.deb; bb dpkg-deb -c a.deb | head -2
## dpkg-deb truncated archive
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
d = open('a.deb', 'rb').read(); open('a.deb', 'wb').write(d[:len(d) // 2])
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb; echo "rc=$?"; bb dpkg-deb -e a.deb; echo "rc=$?"
## dpkg-deb truncated data member
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb', comp='none')
d = open('a.deb', 'rb').read(); open('a.deb', 'wb').write(d[:-300])
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb; echo "rc=$?"
## dpkg-deb trailing garbage
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb', extra=b'garbage!' * 20)
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb; echo "rc=$?"
## dpkg-deb file list with a hard link and symlink escape
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb', dfiles=[('./a', b'x\n', 0o644), ('./h', ('a',), 0), ('./up', ('../../etc',), 0), ('./abs', ('/etc/passwd',), 0)])
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -x a.deb out; echo "rc=$?"; ls -l out | awk '{print $9, $10, $11}'
## dpkg-deb path traversal in the data
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb', dfiles=[('../evil', b'x\n', 0o644), ('/abs/f', b'y\n', 0o644), ('ok', b'z\n', 0o644)])
PY
rm -rf __pycache__ mk.py
mkdir w; cd w; bb dpkg-deb -x ../a.deb out 2>&1; echo "rc=$?"; cd ..; find . -type f | sort
## dpkg-deb -e with selected controls from another dir
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
PY
rm -rf __pycache__ mk.py
mkdir x; cd x; bb dpkg-deb -e ../a.deb; echo "rc=$?"; ls DEBIAN
## dpkg-deb -f of a control file with a missing control member
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb', cfiles=[('./md5sums', b'x\n', 0o644)])
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -f a.deb; echo "rc=$?"
## dpkg-deb -f with control not prefixed by ./
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb', cfiles=[('control', b'Package: y\n', 0o644)])
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -f a.deb; echo "rc=$?"
## dpkg-deb -c long listing format
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb', dfiles=[('./f', b'12345', 0o640), ('./d/', None, 0)])
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -c a.deb
## dpkg-deb -X lists names
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -X a.deb out 2>&1; echo "rc=$?"
## dpkg-deb -Xx combination shows usage
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -Xx a.deb out 2>&1 | head -3; echo "rc=$?"
## dpkg-deb gzip data truncated
cat > mk.py <<'PY'
import tarfile, io, gzip, bz2, lzma, sys
def mktar(files, comp='gz'):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode='w', format=tarfile.GNU_FORMAT) as t:
        for n, d, m in files:
            i = tarfile.TarInfo(n)
            i.mtime = 1000000000
            i.uname = i.gname = 'root'
            if d is None:
                i.type = tarfile.DIRTYPE; i.mode = 0o755
            elif isinstance(d, tuple):
                i.type = tarfile.SYMTYPE; i.linkname = d[0]; i.mode = 0o777
            else:
                i.size = len(d); i.mode = m
            t.addfile(i, io.BytesIO(d) if isinstance(d, bytes) else None)
    raw = b.getvalue()
    if comp == 'gz': return gzip.compress(raw, mtime=0)
    if comp == 'bz2': return bz2.compress(raw)
    if comp == 'xz': return lzma.compress(raw, format=lzma.FORMAT_XZ)
    if comp == 'lzma': return lzma.compress(raw, format=lzma.FORMAT_ALONE)
    return raw
def arm(name, data, mode=0o100644, mtime=1000000000, fields=None):
    f = fields or {}
    h = ('%-16s%-12d%-6d%-6d%-8o%-10d`\n' % (name, mtime, 0, 0, mode, len(data))).encode()
    assert len(h) == 60
    return h + data + (b'\n' if len(data) & 1 else b'')
CONTROL = b'Package: hello\nVersion: 1.2-3\nArchitecture: amd64\nDescription: example\n more text\n'
CFILES = [('./control', CONTROL, 0o644), ('./md5sums', b'abc  bin/hello\n', 0o644)]
DFILES = [('./', None, 0), ('./bin/', None, 0), ('./bin/hello', b'#!/bin/sh\necho Hello\n', 0o755), ('./bin/hi', ('hello',), 0)]
def deb(path, comp='gz', order='cd', extra=b'', names=None, magic=b'!<arch>\n', cfiles=CFILES, dfiles=DFILES):
    ext = {'gz': '.gz', 'bz2': '.bz2', 'xz': '.xz', 'lzma': '.lzma', 'none': ''}[comp]
    cn = 'control.tar' + ext; dn = 'data.tar' + ext
    if names: cn, dn = names
    parts = {'c': arm(cn + '/', mktar(cfiles, comp)), 'd': arm(dn + '/', mktar(dfiles, comp))}
    out = magic + arm('debian-binary/', b'2.0\n')
    for k in order: out += parts[k]
    open(path, 'wb').write(out + extra)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
deb('a.deb')
d = open('a.deb', 'rb').read(); open('a.deb', 'wb').write(d[:-40])
PY
rm -rf __pycache__ mk.py
bb dpkg-deb -x a.deb out 2>&1; echo "rc=$?"; find out 2>&1 | sort
