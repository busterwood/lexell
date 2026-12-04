#!/usr/bin/env python3
r"""Golden output for the TUI tests: their `// expect:` lines are the golden frames.

    python3 -I lexell/tools/tuigolden.py TEST.lxl...            # show what differs
    LXA_UPDATE_GOLDEN=1 python3 -I lexell/tools/tuigolden.py TEST.lxl...   # rewrite

Each test is built with lexell/compiler/out/lxlc and run (LXL_CHECK=1, in a
temporary directory, as the library runner does). Its stdout is compared with
its `// expect:` lines; with LXA_UPDATE_GOLDEN=1 the expect lines are replaced
by the output, so a change to a screen shows in `git diff` as text, before and
after. The other lines of the file are kept.
"""
import difflib
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
LXLC = os.environ.get('LXLC') or os.path.join(HERE, '..', 'compiler', 'out', 'lxlc')


def run(path):
    with tempfile.TemporaryDirectory(prefix='tuigolden_') as tmp:
        exe = os.path.join(tmp, 'out')
        c = subprocess.run([LXLC, os.path.abspath(path), '-o', exe], capture_output=True, text=True, cwd=tmp)
        if c.returncode != 0:
            raise SystemExit('%s: compile failed:\n%s%s' % (path, c.stdout, c.stderr))
        r = subprocess.run([exe], capture_output=True, text=True, cwd=tmp, timeout=60,
                           env=dict(os.environ, LXL_CHECK='1'))
        if r.returncode != 0:
            raise SystemExit('%s: exit %d\n%s' % (path, r.returncode, r.stderr))
        return r.stdout


def main():
    update = os.environ.get('LXA_UPDATE_GOLDEN') == '1'
    bad = 0
    for path in sys.argv[1:]:
        with open(path, encoding='utf-8') as f:
            lines = f.read().split('\n')
        want = [l[len('// expect:'):] for l in lines if l.startswith('// expect:')]
        want = [w[1:] if w.startswith(' ') else w for w in want]
        got = run(path).split('\n')
        if got and got[-1] == '':
            got.pop()
        if got == want:
            continue
        bad += 1
        if not update:
            sys.stdout.writelines(difflib.unified_diff([w + '\n' for w in want], [g + '\n' for g in got],
                                                       path + ' (golden)', path + ' (now)'))
            continue
        # Replace the run of expect lines (wherever the first one is) with the output.
        first = next((i for i, l in enumerate(lines) if l.startswith('// expect:')), None)
        kept = [l for l in lines if not l.startswith('// expect:')]
        new = [('// expect: ' + g) if g else '// expect:' for g in got]
        if first is None:
            first = len(kept)
        out = kept[:first] + new + kept[first:]
        with open(path, 'w', encoding='utf-8') as f:
            f.write('\n'.join(out))
        print('updated', path)
    if bad and not update:
        print('%d file(s) differ; LXA_UPDATE_GOLDEN=1 rewrites them' % bad)
        sys.exit(1)


if __name__ == '__main__':
    main()
