## unzip extracts
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; find . -not -name '*.zip' | sort; ls -l d | awk '{print $1, $9, $10, $11}'; cat d/a.txt | head -2
## unzip -q is quiet
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -q t.zip; echo "rc=$?"; find d | sort
## unzip -qq is quiet
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -qq t.zip; echo "rc=$?"; find d | sort
## unzip -l lists
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -l t.zip; echo "rc=$?"; ls
## unzip -lv lists in the long form
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -lv t.zip
## unzip -v is the same
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -v t.zip
## unzip -lq lists without the Archive line
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -lq t.zip
## unzip -lqq lists nothing
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -lqq t.zip; echo "rc=$?"
## unzip -l with member names
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -l t.zip d/a.txt
## unzip -l with several members
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -l t.zip d/a.txt d/l
## unzip -l with wildcard
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -l t.zip 'd/*.txt'
## unzip -l with excluded members
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -l t.zip -x d/a.txt
## unzip -x excludes and accepts
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -l t.zip 'd/*' -x d/a.txt d/l
## unzip -x before the members
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -l -x t.zip d/a.txt
## unzip -p extracts to stdout
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -p t.zip d/a.txt | head -c 30; echo; echo "rc=$?"; ls
## unzip -p of all members
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -p t.zip | md5sum
## unzip -t tests
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -t t.zip; echo "rc=$?"; ls
## unzip -tq
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -tq t.zip; echo "rc=$?"
## unzip -d extracts into a directory
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -d out t.zip; echo "rc=$?"; find out | sort
## unzip -dout joined
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -dout t.zip; find out | sort
## unzip -d with an existing directory
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
mkdir out; bb unzip -d out t.zip; find out | sort
## unzip -d missing argument
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip -d 2>&1 | head -3; echo "rc=$?"
## unzip -d nested path
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -d a/b/c t.zip 2>&1; echo "rc=$?"; find a 2>&1 | sort
## unzip -j junks paths
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -j t.zip; echo "rc=$?"; find . -not -name '*.zip' | sort
## unzip -j with a member
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -j t.zip d/a.txt; ls
## unzip members selected
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip d/b.bin; echo "rc=$?"; find . -not -name '*.zip' | sort
## unzip wildcard members
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip 'd/*.bin'; find . -not -name '*.zip' | sort
## unzip -x extract excluding
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip -x 'd/*.bin'; find . -not -name '*.zip' | sort
## unzip without .zip extension
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip t; echo "rc=$?"; ls d | head -3
## unzip with .ZIP extension
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
mv t.zip T.ZIP; bb unzip T; echo "rc=$?"; ls d | head -3
## unzip missing file
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
PY
rm -rf __pycache__ mk.py
bb unzip nofile.zip; echo "rc=$?"
## unzip missing file without extension
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
PY
rm -rf __pycache__ mk.py
bb unzip nofile; echo "rc=$?"
## unzip no arguments
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
PY
rm -rf __pycache__ mk.py
bb unzip 2>&1 | head -3; echo "rc=$?"
## unzip invalid option
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -z t.zip 2>&1 | head -3; echo "rc=$?"
## unzip -- ends options and drops the rest
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -- t.zip 2>&1 | head -3; echo "rc=$?"
## unzip option after the file
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip -q; echo "rc=$?"; ls
## unzip from stdin streams
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
cat t.zip | bb unzip - ; echo "rc=$?"; find . -not -name '*.zip' | sort
## unzip from a redirected file uses the central directory
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip - < t.zip; echo "rc=$?"; find . -not -name '*.zip' | sort
## unzip -l from stdin pipe
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
cat t.zip | bb unzip -l -; echo "rc=$?"
## unzip -p from a pipe
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
cat t.zip | bb unzip -p - | md5sum
## unzip does not overwrite from stdin
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
mkdir d; printf 'old\n' > d/a.txt; cat t.zip | bb unzip - ; cat d/a.txt
## unzip -n never overwrites
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
mkdir d; printf 'old\n' > d/a.txt; bb unzip -n t.zip; echo "rc=$?"; cat d/a.txt; ls d
## unzip -o overwrites
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
mkdir d; printf 'old\n' > d/a.txt; bb unzip -o t.zip; echo "rc=$?"; head -c 12 d/a.txt
## unzip prompts y
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
mkdir d; printf 'old\n' > d/a.txt; printf 'y\n' | bb unzip t.zip; echo "rc=$?"; head -c 12 d/a.txt
## unzip prompts n
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
mkdir d; printf 'old\n' > d/a.txt; printf 'n\n' | bb unzip t.zip; echo "rc=$?"; cat d/a.txt
## unzip prompts A
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
mkdir d; printf 'old\n' > d/a.txt; printf 'old\n' > d/b.bin; printf 'A\n' | bb unzip t.zip; echo "rc=$?"; head -c 12 d/a.txt; ls -l d/b.bin | awk '{print $5}'
## unzip prompts N
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
mkdir d; printf 'old\n' > d/a.txt; printf 'old\n' > d/b.bin; printf 'N\n' | bb unzip t.zip; echo "rc=$?"; cat d/a.txt d/b.bin
## unzip prompts r rename
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
mkdir d; printf 'old\n' > d/a.txt; printf 'r\nnewname\n' | bb unzip t.zip; echo "rc=$?"; ls d; cat d/a.txt; head -c 12 newname
## unzip prompts r rename to an existing file then y
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
mkdir d; printf 'old\n' > d/a.txt; printf 'x\n' > other; printf 'r\nother\ny\n' | bb unzip t.zip; echo "rc=$?"; cat d/a.txt; head -c 12 other
## unzip prompts invalid answer then y
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
mkdir d; printf 'old\n' > d/a.txt; printf 'q\ny\n' | bb unzip t.zip; echo "rc=$?"; head -c 12 d/a.txt
## unzip prompt at end of input
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
mkdir d; printf 'old\n' > d/a.txt; bb unzip t.zip < /dev/null 2>&1; echo "rc=$?"
## unzip prompt with a long answer line
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
mkdir d; printf 'old\n' > d/a.txt; (python3 -c "print('n' + 'x' * 200)") | bb unzip t.zip 2>&1 | head -12; echo "rc=$?"
## unzip prompt where the target is a directory
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
mkdir -p d/a.txt; bb unzip t.zip; echo "rc=$?"
## unzip prompt where the target is a symlink
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
mkdir d; ln -s nowhere d/a.txt; bb unzip t.zip; echo "rc=$?"
## unzip existing directory for a directory member
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
mkdir d; bb unzip t.zip; echo "rc=$?"; ls d
## unzip existing file for a directory member
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
printf 'x\n' > d; bb unzip t.zip; echo "rc=$?"
## unzip streaming zip without central directory
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'one\n'), FILE('dir/b', b'two\n' * 100)], cdf=False)
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; ls -R
## unzip streaming from a pipe without central directory
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'one\n'), FILE('dir/b', b'two\n' * 100)], cdf=False)
PY
rm -rf __pycache__ mk.py
cat t.zip | bb unzip -; echo "rc=$?"; ls -R
## unzip data descriptor zip is refused in streaming mode
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'one\n', flags=8)], cdf=False)
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"
## unzip data descriptor zip with a central directory
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'one\n' * 50, flags=8), FILE('b', b'two\n', flags=8, method=0)])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; cat a | head -1; cat b
## unzip encrypted flag
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'one\n', flags=1)])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"
## unzip bzip2 method
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'bzip2 data\n' * 100, method=12), FILE('b', b'x', method=12)])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; wc -c a b; bb unzip -lv t.zip | sed -n 3,4p
## unzip xz method
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'xz data\n' * 100, method=95)])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; wc -c a; bb unzip -lv t.zip | sed -n 3,3p
## unzip lzma method
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'lzma data\n' * 100, method=14)])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip 2>&1; echo "rc=$?"; ls -l a | awk '{print $5}'; bb unzip -lv t.zip | sed -n 3,3p
## unzip unsupported method
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x', method=9, comp=b'zzz')])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; bb unzip -lv t.zip | sed -n 3,3p
## unzip method numbers in the listing
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x', method=1, comp=b'z'), FILE('b', b'x', method=99, comp=b'z')])
PY
rm -rf __pycache__ mk.py
bb unzip -lv t.zip | sed -n 3,4p
## unzip deflate flag letters in the listing
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x' * 100, flags=2), FILE('b', b'x' * 100, flags=4), FILE('c', b'x' * 100, flags=6)])
PY
rm -rf __pycache__ mk.py
bb unzip -lv t.zip | sed -n 3,5p
## unzip crc error
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'hello' * 100, crc=0x12345678)])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; ls
## unzip bad length
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'hello' * 100, usize=7, method=8)])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; wc -c a
## unzip bad length with bzip2
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'hello' * 100, usize=7, method=12)])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; wc -c a
## unzip unknown length
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'hello' * 100, usize=0xffffffff, method=12)])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; wc -c a
## unzip corrupt deflate stream
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'hello' * 100, comp=b'\xff\xff\xff\xff\xff\xff')])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"
## unzip corrupt bzip2 stream
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'hello' * 100, method=12, comp=b'BZh9garbage-garbage')])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"
## unzip truncated archive
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
d = open('t.zip', 'rb').read(); open('t.zip', 'wb').write(d[:len(d) - 40])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; find . -not -name '*.zip' | sort
## unzip truncated in the middle
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
d = open('t.zip', 'rb').read(); open('t.zip', 'wb').write(d[:150])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; find . -not -name '*.zip' | sort
## unzip not a zip
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
PY
rm -rf __pycache__ mk.py
head -c 300 /dev/zero > t.zip; bb unzip t.zip; echo "rc=$?"
## unzip bad magic in streaming mode
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
PY
rm -rf __pycache__ mk.py
printf 'PK\x09\x09garbagegarbagegarbage' > t.zip; bb unzip t.zip; echo "rc=$?"
## unzip empty file
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
PY
rm -rf __pycache__ mk.py
: > t.zip; bb unzip t.zip; echo "rc=$?"; bb unzip -l t.zip; echo "rc=$?"
## unzip empty zip
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; bb unzip -l t.zip
## unzip long file name field
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a' * 5000, b'x')])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"
## unzip name length 4095
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a' * 4095, b'x')])
PY
rm -rf __pycache__ mk.py
bb unzip -l t.zip | sed -n 3,3p | wc -c
## unzip leading slash is removed
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('/abs/a', b'x\n'), FILE('/abs/b', b'y\n')])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; find . -type f | sort
## unzip dot-dot members
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('../up', b'x\n'), FILE('a/../../up2', b'y\n'), FILE('ok/../fine', b'z\n')])
PY
rm -rf __pycache__ mk.py
mkdir w; cd w; bb unzip ../t.zip 2>&1; echo "rc=$?"; cd ..; find . -type f | sort
## unzip dot-dot only member
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('..', b'x\n'), FILE('a', b'y\n')])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip 2>&1; echo "rc=$?"; ls
## unzip extra field is skipped
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x\n', extra=b'\x55\x54\x05\x00\x01\x00\x00\x00\x00' + b'\0' * 3), FILE('b', b'y\n')])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; cat a b
## unzip comment in the central directory
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x\n', comment=b'a comment'), FILE('b', b'y\n')])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; cat a b
## unzip prefix data before the archive
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x\n')], prefix=b'prefixprefix')
PY
rm -rf __pycache__ mk.py
bb unzip t.zip 2>&1; echo "rc=$?"; ls
## unzip trailing data after the archive
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x\n')], suffix=b'trailing' * 10)
PY
rm -rf __pycache__ mk.py
bb unzip t.zip 2>&1; echo "rc=$?"; cat a
## unzip file permissions
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x\n', 0o600), FILE('b', b'x\n', 0o755), FILE('c', b'x\n', 0o777), FILE('d', b'x\n', 0o4755), FILE('e', b'x\n', 0o2755)])
PY
rm -rf __pycache__ mk.py
umask 022; bb unzip t.zip; stat -c '%a %n' a b c d e
## unzip -K keeps setuid bits
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('d', b'x\n', 0o4755), FILE('e', b'x\n', 0o2755)])
PY
rm -rf __pycache__ mk.py
umask 022; bb unzip -K t.zip; stat -c '%a %n' d e
## unzip directory permissions
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('a/', 0o700), DIR('b/', 0o755), DIR('c/', 0o777), FILE('a/f', b'x', 0o644)])
PY
rm -rf __pycache__ mk.py
umask 022; bb unzip t.zip; stat -c '%a %n' a b c
## unzip permissions of non unix archives
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x\n', 0o600, made_by=0), DIR('d/', 0o700, made_by=0)], made_by=0)
PY
rm -rf __pycache__ mk.py
umask 022; bb unzip t.zip; stat -c '%a %n' a d
## unzip permissions with umask
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x\n', 0o666), FILE('b', b'x\n', 0o777)])
PY
rm -rf __pycache__ mk.py
umask 077; bb unzip t.zip; stat -c '%a %n' a b
## unzip symlinks
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x\n'), LINK('l', 'a'), LINK('abs', '/etc/passwd'), LINK('up', '../x'), LINK('sub/l2', 'a')])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip 2>&1; echo "rc=$?"; ls -lR | awk '{print $1, $9, $10, $11}'
## unzip symlink is not followed when overwriting
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [LINK('l', 'a'), FILE('l2', b'x\n')])
PY
rm -rf __pycache__ mk.py
mkdir x; printf 'orig\n' > x/a; ln -s x/a l; bb unzip -o t.zip 2>&1; echo "rc=$?"; cat x/a; ls -l l | awk '{print $9, $10, $11}'
## unzip compressed symlink
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [dict(name='l', data=b'target', method=8, attr=0o120777)])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; ls
## unzip symlink bigger than 4095
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [dict(name='l', data=b't' * 5000, method=0, attr=0o120777)])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; ls
## unzip symlink to stdout is skipped
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [LINK('l', 'a'), FILE('f', b'data\n')])
PY
rm -rf __pycache__ mk.py
bb unzip -p t.zip; echo "rc=$?"
## unzip empty member name
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('', b'x\n'), FILE('a', b'y\n')])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; ls
## unzip member name of only a slash
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('/'), FILE('a', b'y\n')])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip 2>&1; echo "rc=$?"; ls
## unzip nested directory members
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('a/'), DIR('a/b/'), DIR('a/b/c/'), FILE('a/b/c/f', b'x\n')])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; find . -not -name '*.zip' | sort
## unzip file in a missing directory
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('x/y/z/f', b'x\n')])
PY
rm -rf __pycache__ mk.py
bb unzip -q t.zip; echo "rc=$?"; find x | sort
## unzip file where a directory path is a file
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('x/f', b'x\n')])
PY
rm -rf __pycache__ mk.py
printf 'f\n' > x; bb unzip t.zip; echo "rc=$?"
## unzip -j with a trailing slash name
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('a/'), FILE('a/f', b'x\n')])
PY
rm -rf __pycache__ mk.py
bb unzip -j t.zip; echo "rc=$?"; ls
## unzip duplicate members
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'first\n'), FILE('a', b'second\n')])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip < /dev/null 2>&1; echo "rc=$?"; cat a
## unzip duplicate members with -o
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'first\n'), FILE('a', b'second\n')])
PY
rm -rf __pycache__ mk.py
bb unzip -o t.zip; echo "rc=$?"; cat a
## unzip duplicate members with answer y
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'first\n'), FILE('a', b'second\n')])
PY
rm -rf __pycache__ mk.py
printf 'y\n' | bb unzip t.zip; echo "rc=$?"; cat a
## unzip stored member with a wrong size
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'hello', method=0, usize=100)])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip 2>&1; echo "rc=$?"; wc -c a
## unzip names printed with question marks
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('caf\u00e9', b'x\n'), FILE('a\x01b', b'y\n')])
PY
rm -rf __pycache__ mk.py
bb unzip -l t.zip; bb unzip t.zip | od -c | head -5
## unzip -l totals with 0 files
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [])
PY
rm -rf __pycache__ mk.py
bb unzip -lv t.zip
## unzip -lv percent when compressed is bigger
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x', method=8)])
PY
rm -rf __pycache__ mk.py
bb unzip -lv t.zip
## unzip -lv empty member
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'', method=0)])
PY
rm -rf __pycache__ mk.py
bb unzip -lv t.zip
## unzip -lv large sizes
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x', method=0, usize=4000000000, csize=1, comp=b'x'), FILE('b', b'x', method=0, usize=4000000000, csize=1, comp=b'x')])
PY
rm -rf __pycache__ mk.py
bb unzip -lv t.zip; bb unzip -l t.zip
## unzip -t with a corrupt member
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'hello' * 100, crc=0x12345678)])
PY
rm -rf __pycache__ mk.py
bb unzip -t t.zip; echo "rc=$?"
## unzip -tq of a good archive prints nothing
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -tq t.zip | wc -c
## unzip -p with -x
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -p t.zip -x d/b.bin | md5sum
## unzip -d and -j and members
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -j -d flat t.zip 'd/*.txt'; find flat | sort
## unzip -x with no members
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip -x; echo "rc=$?"; ls
## unzip -o with -n last wins
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
mkdir d; printf 'old\n' > d/a.txt; bb unzip -o -n t.zip; cat d/a.txt
## unzip -n with -o last wins
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
mkdir d; printf 'old\n' > d/a.txt; bb unzip -n -o t.zip; head -c 5 d/a.txt
## unzip -qd combined
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -qd out t.zip; find out | sort
## unzip -dq takes q as the directory
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -dq t.zip; find . -not -name '*.zip' | sort
## unzip stdout write error
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [DIR('d/'), FILE('d/a.txt', b'hello world\n' * 20), FILE('d/b.bin', bytes(range(256)) * 10, 0o755, method=0), LINK('d/l', 'a.txt')])
PY
rm -rf __pycache__ mk.py
bb unzip -p t.zip d/a.txt > /dev/full; echo "rc=$?"
## unzip write error on extraction
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x' * 100000)])
PY
rm -rf __pycache__ mk.py
ln -s /dev/full a; bb unzip -o t.zip 2>&1; echo "rc=$?"
## unzip large file
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
import os; os.urandom
mkzip('t.zip', [FILE('big', bytes(range(256)) * 20000), FILE('big0', b'\0' * 3000000, method=0)])
PY
rm -rf __pycache__ mk.py
bb unzip -q t.zip; echo "rc=$?"; md5sum big; wc -c big0
## unzip a 70000 byte central directory tail
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x\n')], suffix=b'z' * 70000)
PY
rm -rf __pycache__ mk.py
bb unzip t.zip 2>&1 | head -3; echo "rc=$?"
## unzip comment after the central directory end
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x\n')])
d = bytearray(open('t.zip', 'rb').read()); d[-2:] = b'\x05\x00'; open('t.zip', 'wb').write(bytes(d) + b'hello')
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; echo "rc=$?"; cat a
## unzip central directory offset past the end
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x\n')])
d = bytearray(open('t.zip', 'rb').read()); d[-6:-2] = b'\xff\xff\x00\x00'; open('t.zip', 'wb').write(bytes(d))
PY
rm -rf __pycache__ mk.py
bb unzip t.zip 2>&1; echo "rc=$?"
## unzip local header offset past the end
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x\n')])
d = bytearray(open('t.zip', 'rb').read()); i = d.index(b'PK\x01\x02'); d[i + 42:i + 46] = b'\xf0\xff\x00\x00'; open('t.zip', 'wb').write(bytes(d))
PY
rm -rf __pycache__ mk.py
bb unzip t.zip 2>&1; echo "rc=$?"
## unzip multiple CDE signatures
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x\n')], prefix=b'')
d = open('t.zip', 'rb').read(); open('t.zip', 'wb').write(d + d)
PY
rm -rf __pycache__ mk.py
bb unzip t.zip 2>&1; echo "rc=$?"; cat a
## unzip zip64 end of central directory marker
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x\n')])
d = bytearray(open('t.zip', 'rb').read()); i = d.index(b'PK\x05\x06'); d[i:i + 4] = b'PK\x06\x06'; open('t.zip', 'wb').write(bytes(d))
PY
rm -rf __pycache__ mk.py
bb unzip t.zip 2>&1; echo "rc=$?"; cat a
## unzip running as root keeps owner [root]
cat > mk.py <<'PY'
import struct, zlib, bz2, lzma, sys
def deflate(d):
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(d) + c.flush()
def comp(method, d):
    if method == 0: return d
    if method == 8: return deflate(d)
    if method == 12: return bz2.compress(d)
    if method == 95: return lzma.compress(d, format=lzma.FORMAT_XZ)
    if method == 14:
        f = [{'id': lzma.FILTER_LZMA1, 'dict_size': 1 << 16, 'lc': 3, 'lp': 0, 'pb': 2}]
        raw = lzma.compress(d, format=lzma.FORMAT_RAW, filters=f)
        return struct.pack('<BBH', 9, 20, 5) + bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack('<I', 1 << 16) + raw
    raise ValueError(method)
def dostime(t=(2001, 2, 3, 4, 5, 6)):
    return ((t[3] << 11) | (t[4] << 5) | (t[5] // 2), ((t[0] - 1980) << 9) | (t[1] << 5) | t[2])
def mkzip(path, entries, cdf=True, made_by=3, prefix=b'', suffix=b''):
    out = prefix
    cd = b''
    for e in entries:
        name = e['name'].encode()
        data = e.get('data', b'')
        method = e.get('method', 8)
        flags = e.get('flags', 0)
        cdata = e['comp'] if 'comp' in e else comp(method, data)
        crc = e.get('crc', zlib.crc32(data) & 0xffffffff)
        usize = e.get('usize', len(data))
        csize = e.get('csize', len(cdata))
        mt, md = dostime(e.get('time', (2001, 2, 3, 4, 5, 6)))
        extra = e.get('extra', b'')
        off = len(out)
        dd = flags & 8
        lh = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, method, mt, md,
                         0 if dd else crc, 0 if dd else csize, 0 if dd else usize, len(name), len(extra))
        out += lh + name + extra + cdata
        if dd: out += struct.pack('<IIII', 0x08074b50, crc, csize, usize)
        attr = e.get('attr', 0)
        cd += struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, (e.get('made_by', made_by) << 8) | 20, 20, flags, method, mt, md,
                          crc, csize, usize, len(name), len(extra), len(e.get('comment', b'')), 0, 0, attr << 16, off) + name + extra + e.get('comment', b'')
    cdoff = len(out)
    if cdf:
        out += cd
        out += struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(entries), len(entries), len(cd), cdoff, 0)
    else:
        out += struct.pack('<I', 0x02014b50)
    open(path, 'wb').write(out + suffix)
FILE = lambda n, d, mode=0o644, **k: dict(name=n, data=d, attr=0o100000 | mode, **k)
DIR = lambda n, mode=0o755, **k: dict(name=n, data=b'', method=0, attr=0o040000 | mode, **k)
LINK = lambda n, t, **k: dict(name=n, data=t.encode(), method=0, attr=0o120777, **k)
PY
python3 - <<'PY'
import sys; sys.path.insert(0, '.')
from mk import *
mkzip('t.zip', [FILE('a', b'x\n', 0o4755)])
PY
rm -rf __pycache__ mk.py
bb unzip t.zip; stat -c '%a %u' a
