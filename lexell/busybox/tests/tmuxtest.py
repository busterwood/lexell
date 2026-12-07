#!/usr/bin/env python3
"""Screen tests for interactive applets: each case drives the reference BusyBox
and the Lexell port in an 80x24 tmux pane with the same keys, and the screens
must match at every snapshot.

    python3 busybox/tests/tmuxtest.py --bin PORT [-k PATTERN] [-v] [APPLET...]

Cases live in busybox/tests/tmux/APPLET.tmux. Each block starts with
`## TITLE` (options in brackets: [size=COLSxROWS], [skip]); its lines are
directives, run in order:

    $ printf 'x\\n' > f      a bash line run in the case directory before `run`
    run bb less f            the command started in the pane (bash, `bb` defined)
    keys j j C-d             tmux send-keys arguments (key names, shell-split)
    type hello world         literal text (send-keys -l)
    sleep 0.3                wait (seconds)
    snap                     capture the screen; compared between the sides
    wait                     wait (up to 5 s) for the command to end
    signal TERM top          send SIGTERM to the side's running applet (argv[0] is its link)
    resize 60x20             resize the pane (the terminal sends SIGWINCH)

After the block the exit code, the final screen and the directory tree are
compared too. Every `keys`/`type` is followed by a short settle (0.15 s), and
a snap waits until the screen has stopped changing.
"""
import argparse, os, re, shlex, shutil, signal, subprocess, sys, tempfile, time

HERE = os.path.dirname(os.path.abspath(__file__))
CASES = os.path.join(HERE, 'tmux')
REF = os.environ.get('BB_REF', os.path.expanduser('~/Work/ref/busybox-dl/busybox'))
sys.path.insert(0, HERE)
from difftest import make_links, tree, limit_case, CASE_AS_LIMIT, memcap_scope, sweep  # noqa: E402

BANNER = re.compile(r'BusyBox v[^\n]* multi-call binary\.|(?<=: )BusyBox v[^\n]*\)$', re.M)  # also fsck.minix's "NAME: BANNER" line

def parse(path):
    cases, cur = [], None
    for line in open(path):
        line = line.rstrip('\n')
        if line.startswith('## '):
            title, opts = line[3:], {}
            m = re.search(r'\s*\[([^\]]*)\]\s*$', title)
            if m:
                for o in m.group(1).split(','):
                    k, _, v = o.strip().partition('=')
                    opts[k] = v or True
                title = title[:m.start()]
            cur = {'title': title.strip(), 'opts': opts, 'lines': []}
            cases.append(cur)
        elif cur is not None and line.strip() and not line.lstrip().startswith('#'):
            cur['lines'].append(line)
    return cases

class Pane:
    def __init__(self, sock, cols, rows):
        self.sock, self.cols, self.rows = sock, cols, rows
    def tmux(self, *a, check=True):
        return subprocess.run(['tmux', '-L', self.sock, '-f', '/dev/null'] + list(a),
                              capture_output=True, check=check)
    def capture(self):
        return self.tmux('capture-pane', '-p', '-t', 'bb', check=False).stdout.decode('utf-8', 'replace')
    def stable(self, timeout=3.0):
        last, t0 = None, time.time()
        while time.time() - t0 < timeout:
            s = self.capture()
            if s == last:
                return s
            last = s
            time.sleep(0.12)
        return last

def signal_applet(links, applet, sig):
    """Sends signal sig (a name such as TERM) to the processes running links/applet."""
    want = os.path.join(links, applet).encode()
    num = getattr(signal, 'SIG' + sig)
    for d in os.listdir('/proc'):
        if not d.isdigit():
            continue
        try:
            with open('/proc/%s/cmdline' % d, 'rb') as f:
                argv0 = f.read().split(b'\0', 1)[0]
        except OSError:
            continue
        if argv0 == want:
            try:
                os.kill(int(d), num)
            except OSError:
                pass

def run_side(case, links, work, side):
    d = os.path.join(work, side)
    os.makedirs(d)
    sock = 'bbtt%d%s' % (os.getpid(), side)
    cols, rows = 80, 24
    if 'size' in case['opts']:
        cols, rows = (int(x) for x in case['opts']['size'].split('x'))
    env = dict(os.environ, BB_LINKS=links, BB_TMUX_DIR=CASES, LC_ALL='C', TZ='UTC', HOME=d, TERM='xterm')
    setup = [l[2:] for l in case['lines'] if l.startswith('$ ')]
    if setup:
        subprocess.run(['bash', '-c', '\n'.join(setup)], cwd=d, env=env, capture_output=True,
                       preexec_fn=limit_case)
    runl = [l[4:] for l in case['lines'] if l.startswith('run ')]
    rcfile = os.path.join(work, side + '.rc')
    script = os.path.join(work, side + '.sh')
    with open(script, 'w') as f:
        f.write('ulimit -v %d\n' % (CASE_AS_LIMIT >> 10))
        f.write('bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }\ncd %s\n' % shlex.quote(d))
        f.write((runl[0] if runl else 'true') + '\necho $? > %s\n' % shlex.quote(rcfile))
    p = Pane(sock, cols, rows)
    snaps = []
    p.tmux('new-session', '-d', '-s', 'bb', '-x', str(cols), '-y', str(rows),
           'env ' + ' '.join('%s=%s' % (k, shlex.quote(env[k])) for k in ('BB_LINKS', 'BB_TMUX_DIR', 'LC_ALL', 'TZ', 'HOME', 'TERM')) +
           ' bash --norc --noprofile ' + shlex.quote(script) + '; sleep 30')
    try:
        time.sleep(0.3)
        for l in case['lines']:
            if l.startswith('$ ') or l.startswith('run '):
                continue
            cmd, _, arg = l.partition(' ')
            if cmd == 'keys':
                p.tmux('send-keys', '-t', 'bb', *shlex.split(arg))
                time.sleep(0.15)
            elif cmd == 'type':
                p.tmux('send-keys', '-t', 'bb', '-l', arg)
                time.sleep(0.15)
            elif cmd == 'sleep':
                time.sleep(float(arg))
            elif cmd == 'snap':
                snaps.append(p.stable())
            elif cmd == 'signal':
                sig, _, applet = arg.partition(' ')
                signal_applet(links, applet.strip(), sig)
                time.sleep(0.15)
            elif cmd == 'resize':
                c, r = arg.strip().split('x')
                p.tmux('resize-window', '-t', 'bb', '-x', c, '-y', r)
                time.sleep(0.15)
            elif cmd == 'wait':
                t0 = time.time()
                while not os.path.exists(rcfile) and time.time() - t0 < 5:
                    time.sleep(0.1)
            else:
                raise SystemExit('unknown directive: ' + l)
        t0 = time.time()
        while not os.path.exists(rcfile) and time.time() - t0 < 2:
            time.sleep(0.1)
        final = p.stable(1.5)
    finally:
        p.tmux('kill-server', check=False)
    rc = open(rcfile).read().strip() if os.path.exists(rcfile) else 'still running'
    def norm(s):
        return BANNER.sub('BusyBox BANNER multi-call binary.', s).replace(links, 'LINKS').replace(d, 'CASE')
    return {'snaps': [norm(s) for s in snaps], 'final': norm(final or ''), 'rc': rc, 'tree': tree(d, False)}

TMUX_DIR = os.path.join(os.environ.get('TMUX_TMPDIR', '/tmp'), 'tmux-%d' % os.getuid())

def sweep_stale():
    """Leftovers of runs that were killed: tmux keeps a server's socket file after kill-server,
    and a killed run keeps its work directory. Sockets of runs whose process is gone go, and work
    directories older than 6 hours."""
    try:
        for f in os.listdir(TMUX_DIR):
            m = re.match(r'bbtt(\d+)(ref|port)$', f)
            if m and not os.path.exists('/proc/' + m.group(1)):
                try:
                    os.unlink(os.path.join(TMUX_DIR, f))
                except OSError:
                    pass
    except OSError:
        pass
    tmp = tempfile.gettempdir()
    for f in os.listdir(tmp):
        q = os.path.join(tmp, f)
        if f.startswith('bbtt.') and os.path.isdir(q):
            try:
                if time.time() - os.stat(q).st_mtime > 6 * 3600:
                    shutil.rmtree(q, ignore_errors=True)
            except OSError:
                pass

def main():
    memcap_scope()
    ap = argparse.ArgumentParser()
    ap.add_argument('--bin', required=True)
    ap.add_argument('-k')
    ap.add_argument('-v', action='store_true')
    ap.add_argument('applets', nargs='*')
    args = ap.parse_args()
    if not shutil.which('tmux'):
        sys.exit('tmux is not installed')
    port = os.path.abspath(args.bin)
    ref = os.path.join(REF, 'busybox')
    names = subprocess.run([port, '--list'], capture_output=True, check=True).stdout.decode().split()
    refnames = subprocess.run([ref, '--list'], capture_output=True, check=True).stdout.decode().split()
    files = sorted(f[:-5] for f in os.listdir(CASES) if f.endswith('.tmux')) if os.path.isdir(CASES) else []
    sweep_stale()
    root = tempfile.mkdtemp(prefix='bbtt.')
    npass = nfail = nskip = 0
    try:
        refl, portl = os.path.join(root, 'r', 'links'), os.path.join(root, 'p', 'links')
        make_links(ref, refnames, refl)
        make_links(port, names, portl)
        for a in args.applets or files:
            path = os.path.join(CASES, a + '.tmux')
            if not os.path.exists(path):
                print('no tmux cases for %s' % a)
                continue
            for c in parse(path):
                if args.k and args.k not in c['title']:
                    continue
                if c['opts'].get('skip'):
                    nskip += 1
                    continue
                w = tempfile.mkdtemp(dir=root)
                x = run_side(c, refl, w, 'ref')
                y = run_side(c, portl, w, 'port')
                bad = []
                for i, (s1, s2) in enumerate(zip(x['snaps'], y['snaps'])):
                    if s1 != s2:
                        bad.append('  snap %d differs:\n    reference:\n%s\n    port:\n%s' % (i + 1, s1, s2))
                for k in ('final', 'rc', 'tree'):
                    if x[k] != y[k]:
                        bad.append('  %s differs:\n    reference: %r\n    port:      %r' % (k, x[k], y[k]))
                if bad:
                    nfail += 1
                    print('FAIL %s: %s' % (a, c['title']))
                    print('\n'.join(bad))
                else:
                    npass += 1
                    if args.v:
                        print('pass %s: %s' % (a, c['title']))
    finally:
        sweep(root + "/")
        shutil.rmtree(root, ignore_errors=True)
        for side in ('ref', 'port'):
            try:
                os.unlink(os.path.join(TMUX_DIR, 'bbtt%d%s' % (os.getpid(), side)))
            except OSError:
                pass
    print('%d passed, %d failed, %d skipped' % (npass, nfail, nskip))
    sys.exit(1 if nfail else 0)

if __name__ == '__main__':
    main()
