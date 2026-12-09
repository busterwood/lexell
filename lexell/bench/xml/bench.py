#!/usr/bin/env python3
"""XML benchmark harness: Lexell (native -O and C) vs Go (encoding/xml) vs Rust (quick-xml + roxmltree).

    python3 lexell/bench/xml/bench.py [-n RUNS] [--reps R] [--data FILE ...] [--no-rust] [--no-c]
"""
import argparse, os, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..', '..'))
LXLC = os.environ.get('LXLC') or os.path.join(ROOT, 'lexell', 'compiler', 'out', 'lxlc')
STEPS = ['stream', 'dom', 'query', 'write']


def parse_out(out):
    res = {}
    for line in out.strip().split('\n'):
        step, check, ms = line.split()
        res[step] = (int(check), float(ms))
    return res


def run_driver(cmd, runs, env):
    best = None
    for _ in range(runs):
        r = subprocess.run(cmd, capture_output=True, text=True, env=env)
        if r.returncode != 0:
            return None
        res = parse_out(r.stdout)
        if best is None:
            best = res
        else:
            best = {k: (v[0], min(v[1], best[k][1])) for k, v in res.items()}
    return best


def build_rust(tmp):
    if shutil.which('cargo') is None:
        print('note: cargo not found; skipping Rust')
        return None
    env = dict(os.environ, CARGO_TARGET_DIR=os.path.join(tmp, 'rust-target'))
    r = subprocess.run(['cargo', 'build', '--release', '--offline', '--quiet'],
                       cwd=os.path.join(HERE, 'rust'), capture_output=True, text=True, env=env)
    if r.returncode != 0:
        print('note: Rust driver did not build offline:\n  ' + r.stderr.strip().split('\n')[-1])
        return None
    return os.path.join(tmp, 'rust-target', 'release', 'xml_bench')


def build_peak(tmp):
    if shutil.which('gcc') is None:
        return None
    peak_c = os.path.normpath(os.path.join(HERE, '..', 'peak.c'))
    if not os.path.exists(peak_c):
        return None
    out = os.path.join(tmp, 'peak')
    r = subprocess.run(['gcc', '-O2', '-static', '-o', out, peak_c], capture_output=True)
    return out if r.returncode == 0 else None


def peak_rss_mb(peak_bin, cmd, env):
    if peak_bin is None:
        return None
    r = subprocess.run([peak_bin] + cmd, capture_output=True, text=True, env=env)
    if r.returncode != 0:
        return None
    for line in r.stderr.splitlines():
        if line.startswith('peak '):
            return int(line.split()[1]) / 1024.0
    return None


def main():
    os.environ.setdefault('LXL_HASH_SEED', '42')
    ap = argparse.ArgumentParser()
    ap.add_argument('-n', '--runs', type=int, default=3)
    ap.add_argument('--reps', type=int, default=5)
    ap.add_argument('--data', nargs='+', help='XML files to benchmark')
    ap.add_argument('--no-rust', action='store_true')
    ap.add_argument('--no-c', action='store_true')
    a = ap.parse_args()

    tmp = tempfile.mkdtemp(prefix='xmlbench_')
    try:
        files = a.data
        if not files:
            med = os.path.join(tmp, 'catalog_3k.xml')
            big = os.path.join(tmp, 'catalog_25k.xml')
            xl = os.path.join(tmp, 'catalog_100k.xml')
            subprocess.run([sys.executable, os.path.join(HERE, 'gen_corpus.py'), med, '3000'], check=True)
            subprocess.run([sys.executable, os.path.join(HERE, 'gen_corpus.py'), big, '25000'], check=True)
            subprocess.run([sys.executable, os.path.join(HERE, 'gen_corpus.py'), xl, '100000'], check=True)
            files = [med, big, xl]

        peak_bin = build_peak(tmp)
        drivers = []
        src = os.path.join(HERE, 'xml_bench.lxl')
        for label, flags in (('lxl native -O', ['--native', '-O']),) + (() if a.no_c else (('lxl C', ['--c']),)):
            exe = os.path.join(tmp, label.replace(' ', '_'))
            subprocess.run([LXLC, src, '-o', exe] + flags, check=True)
            r = subprocess.run([exe, files[0], '1'], capture_output=True, text=True, env=dict(os.environ, LXL_CHECK='1'))
            if r.returncode != 0:
                sys.exit('%s leak check failed: %s' % (label, r.stderr[-400:]))
            drivers.append((label, exe))

        if shutil.which('go'):
            exe = os.path.join(tmp, 'go_bench')
            subprocess.run(['go', 'build', '-o', exe, os.path.join(HERE, 'go', 'main.go')], check=True,
                           env=dict(os.environ, GO111MODULE='off', GOTOOLCHAIN='local'))
            drivers.append(('Go xml', exe))

        if not a.no_rust:
            exe = build_rust(tmp)
            if exe:
                drivers.append(('Rust', exe))

        env = dict(os.environ)
        env.pop('LXL_CHECK', None)

        for path in files:
            sz = os.path.getsize(path)
            print('\n### %s (%.2f MB), best of %d runs x %d reps (ms)' % (
                os.path.basename(path), sz / 1048576.0, a.runs, a.reps))
            results = [(label, run_driver(['taskset', '-c', '4-7', exe, path, str(a.reps)], a.runs, env))
                       for label, exe in drivers]
            cols = [l for l, _ in results]
            print('| step | ' + ' | '.join(cols) + ' |')
            print('|---|' + '---:|' * len(cols))
            for s in STEPS:
                vals = [('%.2f' % res[s][1]) if res is not None else 'err' for _, res in results]
                print('| %s | %s |' % (s, ' | '.join(vals)))
            if peak_bin is not None:
                for m in ('stream', 'dom'):
                    mvals = []
                    for _, exe in drivers:
                        mb = peak_rss_mb(peak_bin, ['taskset', '-c', '4-7', exe, path, '1', m], env)
                        mvals.append(('%.1f MB' % mb) if mb is not None else 'err')
                    print('| peak RSS (%s) | %s |' % (m, ' | '.join(mvals)))
            # Verify stream element+attr count matches across passing engines
            scounts = {res['stream'][0] for _, res in results if res is not None}
            if len(scounts) > 1:
                print('WARNING: stream counts differ:', {l: (res['stream'][0] if res else None) for l, res in results})
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == '__main__':
    main()
