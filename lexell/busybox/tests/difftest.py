#!/usr/bin/env python3
"""Side-by-side tests: each case runs under the reference BusyBox and under the
Lexell port, and everything observable must match.

    python3 busybox/tests/difftest.py --bin PORT [-j 8] [-k PATTERN] [-v] [APPLET...]

Cases live in busybox/tests/cases/APPLET.sh. A file holds blocks; each starts
with a line `## TITLE` and is a bash script run in a fresh empty directory:

    ## cat numbers lines
    printf 'a\\nb\\n' > f
    bb cat -n f

`bb APPLET ARGS...` runs the applet through a link named APPLET (so argv[0]
is a path ending in the applet's name, as when installed). Everything else in
the block is ordinary bash and runs the same for both sides (fixtures, pipes,
redirections). Never call an applet by bare name: bash has builtins of the
same name (echo, printf, test, kill, pwd...) and the host has the GNU tools.

Compared: stdout, stderr, the exit status of the block (the last command's,
unless the block says otherwise with `echo "rc=$?"`), and the tree left in
the directory (type, permission bits, size, content, link targets). Options
on the title line, in brackets:

    ## title [mtime]      also compare modification times (to the second)
    ## title [skip]       recorded but not run (say why in the title)
    ## title [timeout=N]  seconds before the block is killed (default 10)
    ## title [root]       run under `unshare -r` (uid 0 in a user namespace)
    ## title [noretry]    do not retry a failure (see below)

Lines before the first block (helper functions, variables) are run at the
start of every block of the file.

Normalised before comparing: the BusyBox banner line, the links directory
(LINKS), the case directory (CASE).

A failing case is run once more from the start of a fresh second: files a
case makes carry the current time, so the sides differ when a second
boundary falls between them.

The reference is $BB_REF/busybox (default ~/Work/ref/busybox-dl/busybox).
Exit status 0 when every case matches; failures print a diff.
"""
import argparse, concurrent.futures as cf, difflib, hashlib, os, re, shutil, stat, subprocess, sys, tempfile, time

HERE = os.path.dirname(os.path.abspath(__file__))
CASES = os.path.join(HERE, 'cases')
REF = os.environ.get('BB_REF', os.path.expanduser('~/Work/ref/busybox-dl/busybox'))
BANNER = re.compile(rb'^BusyBox v[^\n]* multi-call binary\.', re.M)

def parse(path):
    cases, cur, head = [], None, b''
    with open(path, 'rb') as f:
        for line in f:
            if line.startswith(b'## '):
                title = line[3:].decode().rstrip('\n')
                opts = {}
                m = re.search(r'\s*\[([^\]]*)\]\s*$', title)
                if m:
                    for o in m.group(1).split(','):
                        k, _, v = o.strip().partition('=')
                        opts[k] = v or True
                    title = title[:m.start()]
                cur = {'title': title.strip(), 'opts': opts, 'body': head}
                cases.append(cur)
            elif cur is not None:
                cur['body'] += line
            else:
                head += line      # the file's preamble (helper functions): part of every case
    return cases

def make_links(binary, names, d):
    os.makedirs(d, exist_ok=True)
    for n in names:
        p = os.path.join(d, n)
        if not os.path.lexists(p):
            os.symlink(binary, p)

# Address-space cap for every process a case runs: catches absurd allocations
# only (the reference head -n -2147483647 reserves 16 GB it never touches);
# gate.sh caps real memory with a cgroup (systemd-run MemoryMax).
CASE_AS_LIMIT = 32 << 30

def memcap_scope():
    """Re-exec this script inside a transient systemd scope whose memory is
    capped (MemoryMax 16G, swap 2G), so a runaway is killed by the kernel
    inside the scope instead of filling RAM and swap until systemd-oomd kills
    the whole terminal scope (and Claude Code with it). Set BB_MEMCAP=0 to
    skip it."""
    if os.environ.get('BB_MEMCAP') in ('0', 'scoped') or not shutil.which('systemd-run'):
        return
    os.environ['BB_MEMCAP'] = 'scoped'
    cmd = ['systemd-run', '--user', '--scope', '-q', '-p', 'MemoryMax=16G', '-p', 'MemorySwapMax=2G', '-p', 'CPUWeight=20',
           sys.executable] + sys.argv
    try:
        os.execvp(cmd[0], cmd)
    except OSError:
        pass

def kill_group(pgid):
    try:
        os.killpg(pgid, 9)
    except (ProcessLookupError, PermissionError):
        pass

def sweep(prefix):
    """Kill any process still running a binary from under prefix (the run's
    links directories): one that left its group with setsid."""
    me = os.getpid()
    for d in os.listdir('/proc'):
        if not d.isdigit() or int(d) == me:
            continue
        try:
            with open('/proc/%s/cmdline' % d, 'rb') as f:
                a0 = f.read().split(b'\0', 1)[0].decode('utf-8', 'replace')
            if a0.startswith(prefix):
                os.kill(int(d), 9)
        except (OSError, ValueError):
            pass

def limit_case():
    """preexec_fn: cap a case's address space so a runaway fails instead of
    filling RAM and swap (systemd-oomd then kills the whole terminal scope)."""
    import resource
    resource.setrlimit(resource.RLIMIT_AS, (CASE_AS_LIMIT, CASE_AS_LIMIT))
    os.nice(10)  # share the machine: tests yield to interactive work

HASH_BLOCK = 1 << 16
HASH_BUDGET = 256 << 20

def file_hash(p, size):
    """Hash a regular file's content without reading it whole: only the
    nonzero 64K blocks (by absolute offset) of its data extents, so a sparse
    file of 9 EB apparent size (dd seek=) costs nothing, and a hole hashes the
    same as written zeros. Reads at most HASH_BUDGET bytes; a '+' marks a
    truncated hash."""
    h = hashlib.sha1()
    budget = HASH_BUDGET
    with open(p, 'rb') as f:
        fd = f.fileno()
        off = 0
        while off < size:
            try:
                data = os.lseek(fd, off, os.SEEK_DATA)
                hole = os.lseek(fd, data, os.SEEK_HOLE)
            except OSError:
                break  # ENXIO: no data after off
            except AttributeError:
                data, hole = off, size
            pos = max(data - data % HASH_BLOCK, off)
            while pos < hole:
                if budget <= 0:
                    return h.hexdigest()[:12] + '+'
                f.seek(pos)
                b = f.read(HASH_BLOCK)  # pos is block-aligned
                if not b:
                    break
                budget -= len(b)
                if b.count(0) != len(b):
                    h.update(b'@%d:' % pos)
                    h.update(b)
                pos += len(b)
            off = max(pos, hole)
    return h.hexdigest()[:12]

def tree(root, mtime):
    out = []
    for dp, dns, fns in os.walk(root):
        dns.sort()
        for n in sorted(dns + fns):
            p = os.path.join(dp, n)
            rel = os.path.relpath(p, root)
            try:
                st = os.lstat(p)
            except PermissionError:
                out.append('%s unsearchable' % rel)
                continue
            m = stat.S_IMODE(st.st_mode)
            if stat.S_ISLNK(st.st_mode):
                out.append('%s -> %s' % (rel, os.readlink(p)))
            elif stat.S_ISDIR(st.st_mode):
                out.append('%s/ %o' % (rel, m) + (' t=%d' % st.st_mtime if mtime else ''))
            elif stat.S_ISREG(st.st_mode):
                try:
                    h = file_hash(p, st.st_size)
                except PermissionError:
                    h = 'unreadable'
                out.append('%s %o %d %s' % (rel, m, st.st_size, h) + (' t=%d' % st.st_mtime if mtime else '') +
                           (' nlink=%d' % st.st_nlink if st.st_nlink > 1 else ''))
            else:
                out.append('%s type=%o %o' % (rel, stat.S_IFMT(st.st_mode), m))
    return '\n'.join(out)

PRELUDE = b'''set +e
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
cd "$BB_CASE" || exit 99
'''

def run_side(case, links, workroot, side):
    d = os.path.join(workroot, side)
    os.makedirs(d)
    script = os.path.join(workroot, side + '.sh')
    with open(script, 'wb') as f:
        f.write(PRELUDE + case['body'])
    env = dict(os.environ, BB_LINKS=links, BB_CASE=d, LC_ALL='C', TZ='UTC', HOME=d, COLUMNS='80')
    env.pop('POSIXLY_CORRECT', None)
    cmd = ['bash', script]
    if case['opts'].get('root'):
        cmd = ['unshare', '-r'] + cmd
    t = int(case['opts'].get('timeout', 10))
    # The case runs in its own process group; the whole group is killed when
    # it ends or times out, so a looping or backgrounded command cannot
    # outlive its case and spin on a CPU for hours.
    p = subprocess.Popen(cmd, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                         stderr=subprocess.PIPE, preexec_fn=limit_case, start_new_session=True)
    try:
        so, se = p.communicate(timeout=t)
        rc = p.returncode
    except subprocess.TimeoutExpired:
        kill_group(p.pid)
        try:
            so, se = p.communicate(timeout=5)
        except subprocess.TimeoutExpired:  # a setsid'd child still holds the pipes
            p.kill()
            so, se = b'', b''
        rc = 'TIMEOUT'
    finally:
        kill_group(p.pid)
    def norm(b):
        b = BANNER.sub(b'BusyBox BANNER multi-call binary.', b)
        b = b.replace(links.encode(), b'LINKS').replace(d.encode(), b'CASE')
        return b
    return {'rc': rc, 'stdout': norm(so), 'stderr': norm(se),
            'tree': tree(d, case['opts'].get('mtime'))}

def run_case(args, applet, case, refl, portl):
    if case['opts'].get('skip'):
        return ('skip', applet, case['title'], '')
    with tempfile.TemporaryDirectory(prefix='bbdt.') as w:
        a = run_side(case, refl, w, 'ref')
        b = run_side(case, portl, w, 'port')
    if a != b and not case['opts'].get('noretry'):
        # Files a case creates carry the current time (an archive of them
        # stores it), so the sides differ when a second boundary falls
        # between them. Retry once from the start of a fresh second, so a
        # fast case runs both sides within one second; a real difference
        # still fails. [noretry] turns this off for a case.
        time.sleep(1.0 - time.time() % 1.0 + 0.005)
        with tempfile.TemporaryDirectory(prefix='bbdt.') as w:
            a = run_side(case, refl, w, 'ref')
            b = run_side(case, portl, w, 'port')
    diffs = []
    for k in ('rc', 'stdout', 'stderr', 'tree'):
        if a[k] != b[k]:
            if k != 'rc' and isinstance(a[k], (bytes, str)) and isinstance(b[k], (bytes, str)):
                x = a[k].decode('utf-8', 'replace') if isinstance(a[k], bytes) else a[k]
                y = b[k].decode('utf-8', 'replace') if isinstance(b[k], bytes) else b[k]
                d = difflib.unified_diff(x.splitlines(), y.splitlines(), 'reference', 'port', lineterm='', n=2)
                diffs.append('  %s differs:\n    ' % k + '\n    '.join(list(d)[:40]))
            else:
                diffs.append('  %s: reference %s, port %s' % (k, a[k], b[k]))
    return ('pass' if not diffs else 'FAIL', applet, case['title'], '\n'.join(diffs))

def main():
    memcap_scope()
    sys.stdout.reconfigure(errors="backslashreplace")
    ap = argparse.ArgumentParser()
    ap.add_argument('--bin', required=True, help='the port binary')
    ap.add_argument('-j', type=int, default=4)
    ap.add_argument('-k', help='only cases whose title contains this')
    ap.add_argument('-v', action='store_true', help='list passing cases too')
    ap.add_argument('applets', nargs='*')
    args = ap.parse_args()
    port = os.path.abspath(args.bin)
    ref = os.path.join(REF, 'busybox')
    names = subprocess.run([port, '--list'], capture_output=True, check=True).stdout.decode().split()
    refnames = subprocess.run([ref, '--list'], capture_output=True, check=True).stdout.decode().split()
    files = sorted(f[:-3] for f in os.listdir(CASES) if f.endswith('.sh'))
    applets = args.applets or files
    root = tempfile.mkdtemp(prefix='bbdl.')
    try:
        refl, portl = os.path.join(root, 'r', 'links'), os.path.join(root, 'p', 'links')
        # same path length, so outputs that print it line up after normalising
        make_links(ref, refnames, refl)
        make_links(port, names, portl)
        jobs = []
        with cf.ThreadPoolExecutor(args.j) as ex:
            for a in applets:
                path = os.path.join(CASES, a + '.sh')
                if not os.path.exists(path):
                    print('no cases for %s' % a)
                    continue
                for c in parse(path):
                    if args.k and args.k not in c['title']:
                        continue
                    jobs.append(ex.submit(run_case, args, a, c, refl, portl))
            res = [j.result() for j in jobs]
    finally:
        sweep(root + "/")
        shutil.rmtree(root, ignore_errors=True)
    counts = {'pass': 0, 'FAIL': 0, 'skip': 0}
    for st, a, t, d in res:
        counts[st] += 1
        if st == 'FAIL' or (args.v and st != 'FAIL'):
            print('%s %s: %s' % (st, a, t))
            if d:
                print(d)
    print('%d passed, %d failed, %d skipped' % (counts['pass'], counts['FAIL'], counts['skip']))
    sys.exit(1 if counts['FAIL'] else 0)

if __name__ == '__main__':
    main()
