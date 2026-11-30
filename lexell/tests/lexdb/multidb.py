#!/usr/bin/env python3
"""Databases through the PostgreSQL door (design/lexdb-multidb.md D3, design/lexdb-forks.md F3).

    python3 lexell/tests/lexdb/multidb.py --record     # answers from a throwaway PostgreSQL 18 (initdb in a temp dir)
    python3 lexell/tests/lexdb/multidb.py [--lexdb BIN] # lexdb's answers against them (BIN built when not given)

Scripted psql steps over several connections: CREATE DATABASE and its errors,
connecting to a database by name (and to one that does not exist, template0, one
not accepting connections, one at its connection limit), DROP while another
session is in it, DROP ... WITH (FORCE) ending that session, ALTER DATABASE
RENAME, psql -l and \\c. lexdb runs with --strict-databases (PostgreSQL's
answer for a missing database); without the flag, a missing name joins the
default database (checked last, lexdb only). The answers are kept in
multidb_expect.json; databases and roles made are named lexdb_gen_*.
"""
import json
import re
import os
import random
import shutil
import socket
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
LXLC = os.environ.get('LXLC', os.path.join(ROOT, 'compiler', 'out', 'lxlc'))
EXPECT = os.path.join(HERE, 'multidb_expect.json')
USER = 'test'


def free_port():
    while True:
        p = random.randrange(20000, 30000)
        s = socket.socket()
        try:
            s.bind(('127.0.0.1', p))
            return p
        except OSError:
            pass
        finally:
            s.close()


def wait_port(port, proc):
    end = time.time() + 60
    while time.time() < end:
        if proc.poll() is not None:
            return False
        try:
            socket.create_connection(('127.0.0.1', port), 0.2).close()
            return True
        except OSError:
            time.sleep(0.05)
    return False


def norm(text):
    """psql's output and errors, without what differs between servers (the host and port in a connection error)."""
    out = []
    for line in text.strip().splitlines():
        line = re.sub(r'^psql:<stdin>:\d+: ', '', line.strip())
        if line.startswith('LINE ') or line == '^':
            continue
        if 'FATAL:' in line:
            line = 'FATAL: ' + line.split('FATAL:', 1)[1].strip()
        elif line.startswith('psql:') and 'ERROR:' in line:
            line = 'ERROR: ' + line.split('ERROR:', 1)[1].strip()
        elif line.startswith('psql: error:') or line.startswith('connection to server'):
            continue
        if line:
            out.append(line)
    return ' | '.join(out)


class Target:
    def __init__(self, port):
        self.port = port

    def psql(self, sql, db='postgres', user=USER, meta=False):
        args = ['psql', '-h', '127.0.0.1', '-p', str(self.port), '-U', user, '-d', db, '-X', '-At', '-v', 'VERBOSITY=default']
        r = subprocess.run(args + ['-f', '-'], input=sql, capture_output=True, text=True, timeout=60)
        return norm(r.stdout + '\n' + r.stderr)

    def hold(self, db, user=USER):
        """A connection kept open: statements written to it one at a time."""
        args = ['psql', '-h', '127.0.0.1', '-p', str(self.port), '-U', user, '-d', db, '-X', '-At', '-f', '-']
        p = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1)
        return Held(p)


class Held:
    def __init__(self, p):
        self.p = p

    def run(self, sql):
        mark = 'lexdb_gen_mark_%d' % random.randrange(1 << 30)
        try:
            self.p.stdin.write(sql + '\n\\echo ' + mark + '\n')
            self.p.stdin.flush()
        except (BrokenPipeError, OSError):
            return 'gone'
        lines = []
        while True:
            line = self.p.stdout.readline()
            if not line:
                break
            if line.strip() == mark:
                break
            lines.append(line)
        return norm(''.join(lines))

    def close(self):
        try:
            self.p.stdin.close()
        except OSError:
            pass
        try:
            self.p.wait(10)
        except subprocess.TimeoutExpired:
            self.p.kill()


def steps(t, lexdb):
    r = []

    def step(name, v):
        r.append([name, v])
        print('%-24s %s' % (name, v), flush=True)

    step('create', t.psql('create database lexdb_gen_a;'))
    step('create again', t.psql('create database lexdb_gen_a;'))
    step('create in block', t.psql('begin;\ncreate database lexdb_gen_x;\nrollback;'))
    step('connect by name', t.psql('select current_database(), current_catalog;', db='lexdb_gen_a'))
    step('tables per database', t.psql('create table lexdb_gen_t (v int); insert into lexdb_gen_t values (1);', db='lexdb_gen_a') + ' / ' +
         t.psql('select count(*) from lexdb_gen_t;', db='postgres'))
    step('connect missing', t.psql('select 1;', db='lexdb_gen_nope'))
    step('connect template0', t.psql('select 1;', db='template0'))
    step('not accepting', t.psql('alter database lexdb_gen_a allow_connections false;') + ' / ' + t.psql('select 1;', db='lexdb_gen_a') + ' / ' +
         t.psql('alter database lexdb_gen_a allow_connections true;'))
    step('role', t.psql('create role lexdb_gen_r login;'))
    step('limit', t.psql('alter database lexdb_gen_a connection limit 1;'))
    h1 = t.hold('lexdb_gen_a', user='lexdb_gen_r')
    step('first under limit', h1.run('select current_user, current_database();'))
    step('second over limit', t.psql('select 1;', db='lexdb_gen_a', user='lexdb_gen_r'))
    step('drop in use', t.psql('drop database lexdb_gen_a;'))
    step('drop force', t.psql('drop database lexdb_gen_a with (force);'))
    step('dropped session', h1.run('select 1;'))
    h1.close()
    step('after drop', t.psql("select count(*) from pg_database where datname = 'lexdb_gen_a';"))
    step('list', t.psql('create database lexdb_gen_b;') + ' / ' +
         ' '.join(sorted(l.split('|')[0] for l in subprocess.run(['psql', '-h', '127.0.0.1', '-p', str(t.port), '-U', USER, '-d', 'postgres', '-X', '-At', '-l'],
                                                                   capture_output=True, text=True).stdout.splitlines() if l.startswith('lexdb_gen_'))))
    step('\\c', t.psql('\\c lexdb_gen_b\nselect current_database();'))
    step('rename', t.psql('alter database lexdb_gen_b rename to lexdb_gen_c;') + ' / ' +
         t.psql("select datname from pg_database where datname like 'lexdb_gen_%' order by 1;"))
    step('drop if exists', t.psql('drop database if exists lexdb_gen_nope;'))
    # a copy made with TEMPLATE (lexdb's is a fork: design/lexdb-forks.md F5)
    step('template source', t.psql('create database lexdb_gen_src;') + ' / ' +
         t.psql("create table lexdb_gen_t (id int primary key, v text); insert into lexdb_gen_t select g, 'v' || g from generate_series(1, 500) g;", db='lexdb_gen_src'))
    step('template copy', t.psql('create database lexdb_gen_copy template lexdb_gen_src;') + ' / ' +
         t.psql('select count(*), sum(id) from lexdb_gen_t;', db='lexdb_gen_copy'))
    step('copy apart', t.psql('delete from lexdb_gen_t where id <= 100;', db='lexdb_gen_copy') + ' / ' +
         t.psql('select count(*) from lexdb_gen_t;', db='lexdb_gen_src') + ' ' + t.psql('select count(*) from lexdb_gen_t;', db='lexdb_gen_copy'))
    step('template cleanup', t.psql('drop database lexdb_gen_copy;\ndrop database lexdb_gen_src;'))
    step('cleanup', t.psql('drop database lexdb_gen_c;\ndrop role lexdb_gen_r;'))
    return r


def start_pg(tmp):
    data = os.path.join(tmp, 'pg')
    subprocess.run(['initdb', '-U', USER, '-A', 'trust', '-D', data], check=True, capture_output=True)
    port = free_port()
    sock = os.path.join(tmp, 'sock')
    os.mkdir(sock)
    p = subprocess.Popen(['postgres', '-D', data, '-p', str(port), '-k', sock, '-c', 'listen_addresses=127.0.0.1'],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if not wait_port(port, p):
        sys.exit('postgres did not start')
    return p, port


def start_lexdb(tmp, exe, strict=True):
    port = free_port()
    data = os.path.join(tmp, 'lexdb-%d' % port)
    flags = ['--unsafe-no-sync'] + (['--strict-databases'] if strict else [])
    p = subprocess.Popen([exe, data, '127.0.0.1:%d' % port] + flags, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if not wait_port(port, p):
        sys.exit('lexdb did not start')
    return p, port


def main():
    args = sys.argv[1:]
    tmp = tempfile.mkdtemp(prefix='lexdb-multidb-')
    procs = []
    try:
        if '--record' in args:
            p, port = start_pg(tmp)
            procs.append(p)
            r = steps(Target(port), False)
            with open(EXPECT, 'w') as f:
                json.dump(r, f, indent=1)
            print('recorded', EXPECT)
            return
        if '--lexdb' in args:
            exe = args[args.index('--lexdb') + 1]
        else:
            exe = os.path.join(tmp, 'lexdb')
            b = subprocess.run([LXLC, os.path.join(ROOT, 'cmd', 'lexdb.lxl'), '-o', exe], capture_output=True, text=True)
            if b.returncode != 0:
                sys.exit('building lexdb failed:\n' + b.stdout + b.stderr)
        p, port = start_lexdb(tmp, exe)
        procs.append(p)
        got = steps(Target(port), True)
        want = json.load(open(EXPECT))
        bad = 0
        for (n, w), (_, g) in zip(want, got):
            # a dropped database's session: PostgreSQL ends it at once (the client then finds the connection gone);
            # lexdb ends it at its next statement with the same FATAL (design/lexdb-multidb.md 5.8)
            if n == 'dropped session':
                w, g = w.split(' | ')[0], g.split(' | ')[0]
            if w != g:
                bad += 1
                print('FAIL %s\n  want: %s\n  got:  %s' % (n, w, g))
        # lexdb's own: a fork of a database in use, RESET, a temporary database ended with its connection, lexdb_fork
        lt = Target(port)
        extra = []
        extra.append(('fork in use', lt.psql('create database lexdb_gen_s2;') and lt.psql(
            "create table lexdb_gen_t (id int primary key); insert into lexdb_gen_t select g from generate_series(1, 300) g;", db='lexdb_gen_s2'), None))
        hs = lt.hold('lexdb_gen_s2')
        extra.append(('fork in use', hs.run('select count(*) from lexdb_gen_t;') + ' / ' + lt.psql('create database lexdb_gen_f2 template lexdb_gen_s2;'),
                      '300 / CREATE DATABASE'))
        extra.append(('reset', lt.psql('delete from lexdb_gen_t;', db='lexdb_gen_f2') + ' / ' + lt.psql('alter database lexdb_gen_f2 reset;') + ' / ' +
                      lt.psql('select count(*) from lexdb_gen_t;', db='lexdb_gen_f2'), 'DELETE 300 / ALTER DATABASE / 300'))
        hs.run('insert into lexdb_gen_t values (301);')
        extra.append(('reset from source', lt.psql('alter database lexdb_gen_f2 reset from source;') + ' / ' +
                      lt.psql('select count(*) from lexdb_gen_t;', db='lexdb_gen_f2'), 'ALTER DATABASE / 301'))
        ho = lt.hold('postgres')
        extra.append(('temporary', ho.run('create temporary database lexdb_gen_tmp template lexdb_gen_s2;') + ' / ' +
                      lt.psql('select count(*) from lexdb_gen_t;', db='lexdb_gen_tmp'), 'CREATE DATABASE / 301'))
        ho.close()
        time.sleep(0.5)
        extra.append(('temporary gone', lt.psql("select count(*) from pg_database where datname = 'lexdb_gen_tmp';"), '0'))
        name = lt.psql("select lexdb_fork('lexdb_gen_s2');")
        extra.append(('lexdb_fork', name.startswith('lexdb_gen_s2_fork_') and lt.psql('select count(*) from lexdb_gen_t;', db=name), '301'))
        hs.close()
        lt.psql('drop database lexdb_gen_f2;\ndrop database %s;\ndrop database lexdb_gen_s2;' % name)
        for n, g, w in extra:
            if w is not None and g != w:
                bad += 1
                print('FAIL %s\n  want: %s\n  got:  %s' % (n, w, g))
        # without --strict-databases a missing name joins the default database (O1)
        p2, port2 = start_lexdb(tmp, exe, strict=False)
        procs.append(p2)
        lax = Target(port2).psql('select current_database();', db='lexdb_gen_nope')
        if lax != 'lexdb':
            bad += 1
            print('FAIL lax missing\n  want: lexdb\n  got:  %s' % lax)
        print('%d of %d steps differ' % (bad, len(want) + 1 + len([x for x in extra if x[2] is not None])))
        sys.exit(1 if bad else 0)
    finally:
        for p in procs:
            p.terminate()
            try:
                p.wait(20)
            except subprocess.TimeoutExpired:
                p.kill()
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == '__main__':
    main()
