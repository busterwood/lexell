## rpm -qp name
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES)
PY
rm -rf __pycache__ mk.py
bb rpm -qp t.rpm; echo "rc=$?"
## rpm -qpi info
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES)
PY
rm -rf __pycache__ mk.py
bb rpm -qpi t.rpm
## rpm -qpi without optional tags
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES, srpm=None)
PY
rm -rf __pycache__ mk.py
bb rpm -qpi t.rpm | head -8
## rpm -qpl list
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES)
PY
rm -rf __pycache__ mk.py
bb rpm -qpl t.rpm
## rpm -qpd docs
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES)
PY
rm -rf __pycache__ mk.py
bb rpm -qpd t.rpm
## rpm -qpc config
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES)
PY
rm -rf __pycache__ mk.py
bb rpm -qpc t.rpm
## rpm -qpdc docs and config
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES)
PY
rm -rf __pycache__ mk.py
bb rpm -qpdc t.rpm
## rpm -qpli info and list
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES)
PY
rm -rf __pycache__ mk.py
bb rpm -qpli t.rpm | tail -5
## rpm -q -p -l separate options
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES)
PY
rm -rf __pycache__ mk.py
bb rpm -q -p -l t.rpm
## rpm options after the file
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES)
PY
rm -rf __pycache__ mk.py
bb rpm t.rpm -qpl
## rpm -- ends options
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES)
PY
rm -rf __pycache__ mk.py
bb rpm -qpl -- t.rpm
## rpm several files
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('a.rpm', FILES); build('b.rpm', FILES[:1])
PY
rm -rf __pycache__ mk.py
bb rpm -qpl a.rpm b.rpm
## rpm -qp several files
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('a.rpm', FILES); build('b.rpm', FILES[:1])
PY
rm -rf __pycache__ mk.py
bb rpm -qp a.rpm b.rpm
## rpm -qp missing file
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
PY
rm -rf __pycache__ mk.py
bb rpm -qp nofile.rpm; echo "rc=$?"
## rpm no arguments
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
PY
rm -rf __pycache__ mk.py
bb rpm 2>&1 | head -3; echo "rc=$?"
## rpm -q alone shows usage
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES)
PY
rm -rf __pycache__ mk.py
bb rpm -q t.rpm 2>&1 | head -3; echo "rc=$?"
## rpm -iq shows usage
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES)
PY
rm -rf __pycache__ mk.py
bb rpm -iq t.rpm 2>&1 | head -3; echo "rc=$?"
## rpm -qq shows usage
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES)
PY
rm -rf __pycache__ mk.py
bb rpm -qq t.rpm 2>&1 | head -3; echo "rc=$?"
## rpm invalid option
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES)
PY
rm -rf __pycache__ mk.py
bb rpm -x t.rpm 2>&1 | head -3; echo "rc=$?"
## rpm long option
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES)
PY
rm -rf __pycache__ mk.py
bb rpm --query t.rpm 2>&1 | head -3; echo "rc=$?"
## rpm not an rpm
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
PY
rm -rf __pycache__ mk.py
head -c 300 /dev/zero > t.rpm; bb rpm -qp t.rpm; echo "rc=$?"
## rpm short file
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
PY
rm -rf __pycache__ mk.py
head -c 50 /dev/zero > t.rpm; bb rpm -qp t.rpm; echo "rc=$?"
## rpm from stdin is not seekable
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES)
PY
rm -rf __pycache__ mk.py
cat t.rpm | bb rpm -qp 2>&1 | head -3; echo "rc=$?"
## rpm bad header magic
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES)
data = bytearray(open('t.rpm', 'rb').read()); data[96] = 0; open('t.rpm', 'wb').write(bytes(data))
PY
rm -rf __pycache__ mk.py
bb rpm -qp t.rpm; echo "rc=$?"
## rpm too many entries
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES)
data = bytearray(open('t.rpm', 'rb').read()); data[96 + 8:96 + 12] = bytes([0x7f, 0, 0, 0]); open('t.rpm', 'wb').write(bytes(data))
PY
rm -rf __pycache__ mk.py
bb rpm -qp t.rpm; echo "rc=$?"
## rpm entries in reverse order (bsearch on unsorted tags)
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES, shuffle=True)
PY
rm -rf __pycache__ mk.py
bb rpm -qpi t.rpm 2>&1 | head -6; bb rpm -qpl t.rpm 2>&1 | head -4; echo "rc=$?"
## rpm with a truncated store
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES)
d = open('t.rpm', 'rb').read(); open('t.rpm', 'wb').write(d[:400])
PY
rm -rf __pycache__ mk.py
bb rpm -qpi t.rpm 2>&1 | head -6; echo "rc=$?"
## rpm string tag past the end of the map
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES, extra=[(1020, 6, 1, b'x')])
d = bytearray(open('t.rpm', 'rb').read())
PY
rm -rf __pycache__ mk.py
bb rpm -qpi t.rpm 2>&1 | tail -4; echo "rc=$?"
## rpm tag count larger than the data
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES, sigentries=[i32(1000, [5])])
PY
rm -rf __pycache__ mk.py
bb rpm -qpl t.rpm; echo "rc=$?"
## rpm file with int8 and int16 flags
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES[:1], extra=[])
PY
rm -rf __pycache__ mk.py
bb rpm -qpc t.rpm
## rpm build date tag missing is the epoch minus 1
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES)
import re
d = open('t.rpm', 'rb').read()
PY
rm -rf __pycache__ mk.py
bb rpm -qpi t.rpm | grep Build
## rpm missing tags print null
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES, srpm=None)
PY
rm -rf __pycache__ mk.py
bb rpm -qpi t.rpm | grep -c null
## rpm -i installs into the current directory for a source rpm
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES, srpm=None)
PY
rm -rf __pycache__ mk.py
bb rpm -i t.rpm; echo "rc=$?"; find . -type f | sort; cat etc/foo.conf
## rpm -i keeps the config file as .rpmorig
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES, srpm=None)
PY
rm -rf __pycache__ mk.py
mkdir -p etc; printf 'old\n' > etc/foo.conf; bb rpm -i t.rpm; echo "rc=$?"; cat etc/foo.conf etc/foo.conf.rpmorig
## rpm -i does not touch other existing files
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES, srpm=None)
PY
rm -rf __pycache__ mk.py
mkdir -p usr/bin; printf 'old\n' > usr/bin/foo; bb rpm -i t.rpm; echo "rc=$?"; cat usr/bin/foo | head -1; ls usr/bin; ls etc
## rpm -i file modes
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES, srpm=None)
PY
rm -rf __pycache__ mk.py
bb rpm -i t.rpm; stat -c '%a %n' etc/foo.conf usr/bin/foo
## rpm -i restores mtime
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES, srpm=None)
PY
rm -rf __pycache__ mk.py
bb rpm -i t.rpm; stat -c '%Y' usr/bin/foo
## rpm -i xz payload
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES, comp='xz', srpm=None)
PY
rm -rf __pycache__ mk.py
bb rpm -i t.rpm; echo "rc=$?"; cat usr/share/doc/foo/README
## rpm -i bzip2 payload
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES, comp='bz2', srpm=None)
PY
rm -rf __pycache__ mk.py
bb rpm -i t.rpm; echo "rc=$?"; cat usr/share/doc/foo/README
## rpm -i uncompressed payload
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES, comp='none', srpm=None)
PY
rm -rf __pycache__ mk.py
bb rpm -i t.rpm 2>&1; echo "rc=$?"
## rpm -i lzma payload is not detected
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES, comp='lzma', srpm=None)
PY
rm -rf __pycache__ mk.py
bb rpm -i t.rpm 2>&1; echo "rc=$?"
## rpm -i symlink and hard link payload
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
FILES2 = [{'name': './a', 'data': b'x\n'}, {'name': './l', 'mode': 0o120777, 'data': b'a'}, {'name': './h1', 'data': b'hh\n', 'nlink': 2, 'ino': 77}, {'name': './h2', 'nlink': 2, 'ino': 77}]
build('t.rpm', FILES2, srpm=None)
PY
rm -rf __pycache__ mk.py
bb rpm -i t.rpm; echo "rc=$?"; ls -li a l h1 h2 | awk '{print $2, $10, $11}'
## rpm -ii
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES, srpm=None)
PY
rm -rf __pycache__ mk.py
bb rpm -ii t.rpm 2>&1 | head -3; echo "rc=$?"
## rpm -i with a missing payload
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
build('t.rpm', FILES, srpm=None)
d = open('t.rpm', 'rb').read(); import re; open('t.rpm', 'wb').write(d[:d.rindex(b'\x1f\x8b')])
PY
rm -rf __pycache__ mk.py
bb rpm -i t.rpm 2>&1; echo "rc=$?"
## rpm -i a second config copy with a hard link
cat > mk.py <<'PY'
import sys, struct, gzip, bz2, lzma, io

def cpio_newc(files):
    out = b''
    ino = 1
    for f in files:
        name, data, mode = f['name'], f.get('data', b''), f.get('mode', 0o100644)
        nlink = f.get('nlink', 1)
        n = name.encode() + b'\0'
        h = b'070701' + b''.join(b'%08X' % v for v in (f.get('ino', ino), mode, 0, 0, nlink, 1000000000, len(data), 0, 0, 0, 0, len(n), 0))
        ino += 1
        h += n
        h += b'\0' * ((-len(h)) & 3)
        h += data + b'\0' * ((-len(data)) & 3)
        out += h
    t = b'TRAILER!!!\0'
    h = b'070701' + b''.join(b'%08X' % v for v in (0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(t), 0)) + t
    h += b'\0' * ((-len(h)) & 3)
    return out + h

def header(entries, order=None):
    # entries: list of (tag, type, count, bytes_value)
    store = b''
    idx = b''
    for tag, ty, count, val in entries:
        if ty == 4:
            store += b'\0' * ((-len(store)) & 3)
        elif ty == 3:
            store += b'\0' * ((-len(store)) & 1)
        idx += struct.pack('>IIII', tag, ty, len(store), count)
        store += val
    return struct.pack('>IIII', 0x8eade801, 0, len(entries), len(store)) + idx + store

def s(tag, v): return (tag, 6, 1, v.encode() + b'\0')
def sa(tag, vs): return (tag, 8, len(vs), b''.join(x.encode() + b'\0' for x in vs))
def i32(tag, vs): return (tag, 4, len(vs), b''.join(struct.pack('>i', v) for v in vs))
def i16(tag, vs): return (tag, 3, len(vs), b''.join(struct.pack('>h', v) for v in vs))
def i8(tag, vs): return (tag, 2, len(vs), b''.join(struct.pack('>b', v) for v in vs))

def build(path, files, comp='gz', srpm='foo-1.0-1.src.rpm', extra=None, shuffle=False, sigentries=None, lead=True):
    payload = cpio_newc(files)
    if comp == 'gz': pl = gzip.compress(payload)
    elif comp == 'bz2': pl = bz2.compress(payload)
    elif comp == 'xz': pl = lzma.compress(payload, format=lzma.FORMAT_XZ)
    elif comp == 'lzma': pl = lzma.compress(payload, format=lzma.FORMAT_ALONE)
    elif comp == 'none': pl = payload
    else: pl = comp.encode()
    dirs = []
    dirindex = []
    bases = []
    for f in files:
        d, _, b = f['name'].lstrip('./').rpartition('/')
        d = '/' + d + '/' if d else '/'
        if d not in dirs: dirs.append(d)
        dirindex.append(dirs.index(d)); bases.append(b)
    ents = [
        s(1000, 'foo'), s(1001, '1.0'), s(1002, '1'), s(1004, 'A summary'), s(1005, 'A long\ndescription'),
        i32(1006, [1500000000]), s(1007, 'buildhost.example'), i32(1009, [12345]), s(1011, 'Vendor Inc'),
        s(1014, 'GPL'), s(1016, 'Applications/Test'), s(1020, 'http://example.com'),
        i32(1037, [f.get('flags', 0) for f in files]),
        sa(1039, [f.get('user', 'root') for f in files]), sa(1040, [f.get('group', 'root') for f in files]),
        s(1098, '/usr'),
        i32(1116, dirindex), sa(1117, bases), sa(1118, dirs), s(1125, comp if comp in ('gz', 'bz2', 'xz', 'lzma', 'none') else 'weird'),
    ]
    if srpm: ents.append(s(1044, srpm))
    if extra: ents += extra
    ents.sort(key=lambda e: e[0])
    if shuffle: ents = ents[::-1]
    sig = header(sigentries if sigentries is not None else [i32(1000, [len(pl)])])
    sig += b'\0' * ((-len(sig)) & 7)
    ld = struct.pack('>IBBhh66shh16s', 0xedabeedb, 3, 0, 0, 1, b'foo-1.0-1', 1, 5, b'')
    assert len(ld) == 96
    open(path, 'wb').write((ld if lead else b'') + sig + header(ents) + pl)

PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
FILES = [{'name': './etc/foo.conf', 'data': b'conf\n', 'flags': 1}, {'name': './usr/share/doc/foo/README', 'data': b'readme\n', 'flags': 2}, {'name': './usr/bin/foo', 'data': b'#!/bin/sh\n', 'mode': 0o100755}]
FILES3 = [{'name': './etc/a.conf', 'data': b'a\n', 'flags': 1}, {'name': './etc/a.conf', 'data': b'a\n', 'flags': 1}]
build('t.rpm', FILES3, srpm=None)
PY
rm -rf __pycache__ mk.py
mkdir etc; printf 'old\n' > etc/a.conf; bb rpm -i t.rpm 2>&1; echo "rc=$?"; ls etc; cat etc/a.conf
