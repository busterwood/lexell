"""Build helpers shared by the lxl test runners.

    build_lxl(src, out, ...)  lxl -> binary: native by default, or C through the cache
    cc_build(csrc, cmd, out)  C text -> binary; cmd uses '@SRC@' and '@OUT@' placeholders

Native is the default: build_lxl runs `lxlc src -o out`. `LXL_CC=1` (or
`LXL_CACHE=1`, or `LXL_CACHE=/dir`) builds through the C backend
(`lxlc --emit-c-json`) and enables the cache; `LXL_NOCACHE=1` forces native.
`build_lxl(..., backend='c')` forces the C side for a runner that must compare
it; `backend='native'` forces native.

The cache's key is the hash of the C text (rt.h is embedded in it), the exact C
compiler command and the compiler's version string. A hit hard-links (or copies)
the cached binary to `out`; a miss builds into a temporary file in the cache and
renames it (atomic, so parallel runners are safe). Cached binaries are read-only
(0555): a hit's `out` is the same file, so writing into `out` in place (`cp new
out`, say) would change the cache entry and every other checkout linked to it;
read-only, that write fails instead. `private=True` gives `out` its own copy,
for a file people replace by hand. `LXL_CACHE` names the directory
(`~/.cache/lxl-build` by default); `LXL_CACHE=1` uses the default. It is trimmed
to `LXL_CACHE_MB` (default 2000) megabytes, oldest use first. Compile errors
from lxlc produce no C and are never cached.

The compiler is $LXLC, else compiler/out/lxlc (built from the C seed by compiler/build.sh).
"""
import contextlib, functools, hashlib, json, os, random, shutil, subprocess, sys, tempfile
try:
    import fcntl
except ImportError:
    fcntl = None

HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT = os.path.normpath(os.path.join(HERE, '..', 'compiler', 'out', 'lxlc'))
# The compiler the runners use: $LXLC, default the self-hosted compiler's out/lxlc.
LXLC = os.path.abspath(os.environ['LXLC']) if os.environ.get('LXLC') else DEFAULT


def lxlc_argv(lxlc=None):
    lxlc = lxlc or LXLC
    if not os.path.exists(lxlc):
        sys.exit(f"{lxlc} not found: build it with lexell/compiler/build.sh" if lxlc == DEFAULT
                 else f"compiler {lxlc} not found")
    return [sys.executable, lxlc] if lxlc.endswith('.py') else [lxlc]


def _truthy(name):
    return os.environ.get(name, '').strip().lower() in ('1', 'true', 'on', 'yes')


def enabled():
    """The C backend and its cache: LXL_CC=1 or LXL_CACHE, unless LXL_NOCACHE=1."""
    if _truthy('LXL_NOCACHE'):
        return False
    if _truthy('LXL_CC'):
        return True
    v = os.environ.get('LXL_CACHE', '').strip().lower()
    return v not in ('', '0', 'false', 'off', 'no')


def cache_dir():
    v = os.environ.get('LXL_CACHE', '').strip()
    if v.lower() in ('', '1', 'true', 'on', 'yes', '0', 'false', 'off', 'no'):
        v = os.path.expanduser('~/.cache/lxl-build')
    os.makedirs(v, exist_ok=True)
    return v


@functools.lru_cache(maxsize=None)
def cc_version(cc):
    try:
        r = subprocess.run([cc, '--version'], capture_output=True, text=True)
        m = subprocess.run([cc, '-dumpmachine'], capture_output=True, text=True)
        return r.stdout.splitlines()[0] + ' ' + m.stdout.strip() if r.stdout else cc
    except OSError:
        return cc


def _place(src, out, private=False):
    try:
        os.remove(out)
    except OSError:
        pass
    if os.stat(src).st_mode & 0o222:
        os.chmod(src, 0o555)          # entries from before the cache was read-only
    if not private:
        try:
            os.link(src, out)
            return
        except OSError:
            pass
    shutil.copyfile(src, out)
    os.chmod(out, 0o755)


def _trim(d):
    cap = int(os.environ.get('LXL_CACHE_MB', '2000')) * 1024 * 1024
    files = []
    for n in os.listdir(d):
        p = os.path.join(d, n)
        try:
            st = os.stat(p)
        except OSError:
            continue
        if os.path.isdir(p):
            continue
        files.append((st.st_mtime, st.st_size, p))
    total = sum(f[1] for f in files)
    for _, size, p in sorted(files):
        if total <= cap:
            break
        try:
            os.remove(p)
            total -= size
        except OSError:
            pass


@contextlib.contextmanager
def _cache_lock(d, key):
    if fcntl is None:
        yield
        return
    ld = os.path.join(d, 'locks')
    os.makedirs(ld, exist_ok=True)
    with open(os.path.join(ld, key[:2]), 'w') as lf:
        fcntl.flock(lf, fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(lf, fcntl.LOCK_UN)


def cc_build(csrc, cmd, out, timeout=None, private=False):
    """Compile csrc with cmd (placeholders @SRC@, @OUT@) into out.
    Returns (returncode, stderr); the binary is at out when the code is 0."""
    def run(src, dst):
        argv = [dst if a == '@OUT@' else src if a == '@SRC@' else a for a in cmd]
        return subprocess.run(argv, capture_output=True, text=True, timeout=timeout)
    if not enabled():
        with tempfile.TemporaryDirectory(prefix='lxlcc_') as t:
            c = os.path.join(t, 'prog.c')
            open(c, 'w').write(csrc)
            r = run(c, out)
            return r.returncode, r.stderr
    key = hashlib.sha256(json.dumps([csrc, cmd, cc_version(cmd[0])]).encode()).hexdigest()
    d = cache_dir()
    hit = os.path.join(d, key)
    if os.path.exists(hit):
        os.utime(hit)
        _place(hit, out, private)
        return 0, ''
    with _cache_lock(d, key):
        if os.path.exists(hit):
            os.utime(hit)
            _place(hit, out, private)
            return 0, ''
        with tempfile.TemporaryDirectory(prefix='tmp_', dir=d) as t:
            c, exe = os.path.join(t, 'prog.c'), os.path.join(t, 'prog')
            open(c, 'w').write(csrc)
            r = run(c, exe)
            if r.returncode:
                return r.returncode, r.stderr
            os.chmod(exe, 0o555)
            os.rename(exe, hit)       # atomic; a racing runner stored the same bytes
    _place(hit, out, private)
    if random.random() < 0.05:
        _trim(d)
    return 0, ''


def build_lxl(src, out, extra_args=(), cflags=(), lxlc=None, cwd=None, timeout=None, backend=None):
    """Like `lxlc src -o out [extra_args]`: returns (returncode, stdout, stderr).
    Native by default; backend="c" or LXL_CC/LXL_CACHE builds through C and its
    cache. cflags force the C backend and go before -o (they are part of the key)."""
    py = lxlc_argv(lxlc)
    use_c = (backend == 'c') if backend is not None else (enabled() or bool(cflags))
    if not use_c:
        r = subprocess.run(py + [src, '-o', out, *extra_args], capture_output=True, text=True,
                           errors='replace', timeout=timeout, cwd=cwd)
        return r.returncode, r.stdout, r.stderr
    r = subprocess.run(py + [src, '--emit-c-json', *extra_args], capture_output=True, text=True,
                       errors='replace', timeout=timeout, cwd=cwd)
    if r.returncode:
        return r.returncode, r.stdout, r.stderr
    j = json.loads(r.stdout)
    cmd = j['cmd']
    i = cmd.index('-o')
    cmd = cmd[:i] + list(cflags) + cmd[i:]
    rc, err = cc_build(j['c'], cmd, out, timeout)
    if rc:
        return 3, '', f"lxlc: internal error: the C compiler failed\n{err[:4000]}"
    return 0, '', ''
