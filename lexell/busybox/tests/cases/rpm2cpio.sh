## rpm2cpio gz payload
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
build('t.rpm', FILES, comp='gz')
PY
rm -rf __pycache__ mk.py
bb rpm2cpio t.rpm | md5sum; bb rpm2cpio t.rpm > out.cpio; echo "rc=$?"; bb cpio -t < out.cpio
## rpm2cpio bz2 payload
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
build('t.rpm', FILES, comp='bz2')
PY
rm -rf __pycache__ mk.py
bb rpm2cpio t.rpm | md5sum; bb rpm2cpio t.rpm > out.cpio; echo "rc=$?"; bb cpio -t < out.cpio
## rpm2cpio xz payload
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
build('t.rpm', FILES, comp='xz')
PY
rm -rf __pycache__ mk.py
bb rpm2cpio t.rpm | md5sum; bb rpm2cpio t.rpm > out.cpio; echo "rc=$?"; bb cpio -t < out.cpio
## rpm2cpio lzma payload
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
build('t.rpm', FILES, comp='lzma')
PY
rm -rf __pycache__ mk.py
bb rpm2cpio t.rpm | md5sum; bb rpm2cpio t.rpm > out.cpio; echo "rc=$?"; bb cpio -t < out.cpio
## rpm2cpio none payload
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
build('t.rpm', FILES, comp='none')
PY
rm -rf __pycache__ mk.py
bb rpm2cpio t.rpm | md5sum; bb rpm2cpio t.rpm > out.cpio; echo "rc=$?"; bb cpio -t < out.cpio
## rpm2cpio unknown compression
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
build('t.rpm', FILES, comp='garbage-data-here')
PY
rm -rf __pycache__ mk.py
bb rpm2cpio t.rpm | od -c | head -4; echo "rc=$?"
## rpm2cpio unknown compressor, gzip data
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
build('t.rpm', FILES, comp='gz', extra=[s(1125, 'zstd')])
PY
rm -rf __pycache__ mk.py
bb rpm2cpio t.rpm | md5sum
## rpm2cpio no compressor tag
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
bb rpm2cpio t.rpm | md5sum
## rpm2cpio from stdin file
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
bb rpm2cpio < t.rpm | md5sum
## rpm2cpio from a pipe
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
cat t.rpm | bb rpm2cpio 2>&1 | head -3; echo "rc=$?"
## rpm2cpio missing file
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
bb rpm2cpio nofile.rpm; echo "rc=$?"
## rpm2cpio not an rpm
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
head -c 300 /dev/zero > t.rpm; bb rpm2cpio t.rpm; echo "rc=$?"
## rpm2cpio truncated gzip payload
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
build('t.rpm', FILES * 50)
d = open('t.rpm', 'rb').read(); open('t.rpm', 'wb').write(d[:-30])
PY
rm -rf __pycache__ mk.py
bb rpm2cpio t.rpm > out.cpio; echo "rc=$?"; wc -c < out.cpio
## rpm2cpio second argument ignored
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
bb rpm2cpio t.rpm nofile | md5sum
## rpm2cpio to a full device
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
bb rpm2cpio t.rpm > /dev/full; echo "rc=$?"
## rpm2cpio large payload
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
build('t.rpm', [{'name': './big', 'data': bytes(range(256)) * 3000}], comp='gz')
PY
rm -rf __pycache__ mk.py
bb rpm2cpio t.rpm | md5sum
