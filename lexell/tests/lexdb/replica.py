"""The replica test: a master and a read-only replica (lexdb --replica), two
real processes on one data directory (design/lexdb.md 9.72).

    python3 lexell/tests/lexdb/replica.py [--rounds N] [--seed S] [--keep]

The master runs with a 4 MB cache, 1 MB log segments and a checkpoint every
512 KB of log, so that the replica's holds (pages and segments) are tested
by many checkpoints. Through psql:

- each round writes on the master (inserts, updates, deletes, large values,
  a table added now and then, and range deletes of table r, which has no
  index: one write that drops subtrees, design/lexdb-bulkdelete.md); the replica must then give the master's
  answers to a set of queries (it follows: it is waited for, up to 10 s);
- the replica refuses writes (25006) and goes on; it serves the SQL Server and Oracle
  doors too (--tds, --tns; design/lexdb.md 9.137), where every round a write is refused
  with 3906 and ORA-16000 and t's rows are the master's (through doorsql.lxl, Lexell's
  own clients), and a #temporary table of t's rows joins back to all of them;
- the replica is killed (SIGKILL) during a round's writes every third round
  and started again: the master goes on, and the new replica catches up;
- the master is killed (SIGKILL) at round R/2: the replica must stop by
  itself (exit 1) within 10 s; both start again, the master recovering;
- at the end the master stops (SIGTERM) and the replica must stop too.
- Oracle's annotations (design/lexdb-new-features.md 8.5), made through the master's own TNS
  door: one is added each round and the replica's USER_ANNOTATIONS_USAGE must be the
  master's; the one added just before the master is killed must be there after its log is
  replayed, and all of them after the clean close at the end and a start again.
- Oracle's property graphs (design/lexdb-new-features.md O22), the same way: a graph made each
  round and an edge added, the replica's USER_PROPERTY_GRAPHS and a GRAPH_TABLE count the
  master's; the graph made just before the master is killed is there after its log is
  replayed, and all of them after the clean close.
- Oracle's assertions (design/lexdb-new-features.md O23), the same way: one made each round,
  the replica's USER_ASSERTIONS the master's, CREATE ASSERTION there ORA-16000, a row that
  breaks one refused on the master (ORA-08601); the one made just before the master is
  killed is there after its log is replayed and still checked, and so are all after the
  clean close (an assertion's name taken for a table's again: ORA-00955). One made in the
  PostgreSQL door and one in the T-SQL door (deferred) are the replica's too (its
  information_schema.ASSERTIONS the master's), checked on the master in their doors every round
  and after the restarts; rows that break av_pos written while it is disabled (Oracle's ALTER
  ASSERTION ... DISABLE, then ENABLE NOVALIDATE) reach the replica: a replica applies the log and
  never checks an assertion.

Then the supervised form, lexdb DATADIR ADDR --replicas 2 --tds ... --tns ...: both replicas
answer on the replicas' port, and on the TDS and TNS ports one above the master's
(3906, ORA-16000, v$database's role), #temporary tables, SELECT INTO #y and table
variables work there and CREATE GLOBAL TEMPORARY TABLE is ORA-16000; libpq with a host list picks the master or a
replica by target_session_attrs; the master routes ApplicationIntent=ReadOnly logins
and CONNECTs to the read-only service (lexdb_ro, freepdb1_ro) to a replica; the
master (a worker) killed with SIGKILL is
started again by the supervisor, and the replicas with it, the data
intact; a replica killed is started again on its own; SIGTERM to the
supervisor stops them all (exit 0).

Exit 0 when all of that holds; 77 when psql is not installed.
"""
import argparse
import os
import random
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
LXLC = os.environ.get('LXLC', os.path.join(ROOT, 'compiler', 'out', 'lxlc'))

QUERIES = [
    "select count(*), sum(v), sum(length(s)), min(id), max(id) from t",
    "select id, v from t order by id desc limit 5",
    "select g, count(*), sum(v) from t group by g order by g",
    "select count(*) from t where g = 3 and v > 50",
    "select id from t where id between 100 and 140 order by id",
    "select count(*), min(id), max(id) from u",
    "select count(*), sum(id), min(id), max(id) from r",
    "select id from r order by id desc limit 5",
    "select id from r where id between 7000 and 7010 order by id",
]


def free_port():
    s = socket.socket()
    s.bind(('127.0.0.1', 0))
    p = s.getsockname()[1]
    s.close()
    return p


def free_port_pair(taken):
    """A free port whose next is free too, neither in taken: the master's door whose replicas take the port
    one up (--replica-tds and --replica-tns by default, 9.137). Both are bound to check, then let go."""
    while True:
        a = socket.socket()
        a.bind(('127.0.0.1', 0))
        p = a.getsockname()[1]
        b = socket.socket()
        try:
            b.bind(('127.0.0.1', p + 1))
        except OSError:
            a.close()
            b.close()
            continue
        a.close()
        b.close()
        if p not in taken and p + 1 not in taken:
            return p


class Proc:
    def __init__(self, args, port, log, env):
        self.args, self.port, self.log, self.env = args, port, log, env
        self.p = None

    def start(self):
        out = open(self.log, 'a')
        out.write('--- start\n')
        out.flush()
        self.p = subprocess.Popen(self.args, stdout=out, stderr=out, env=self.env)
        out.close()

    def ready(self, timeout=60):
        # every port it serves (pgwire's, and a replica's other doors, 9.137)
        end = time.time() + timeout
        ports = self.port if isinstance(self.port, list) else [self.port]
        while time.time() < end:
            if self.p.poll() is not None:
                return False
            try:
                for p in ports:
                    socket.create_connection(('127.0.0.1', p), 0.2).close()
                return True
            except OSError:
                time.sleep(0.02)
        return False

    def kill(self):
        if self.p and self.p.poll() is None:
            self.p.send_signal(signal.SIGKILL)
            self.p.wait()

    def stop(self, timeout=60):
        if self.p.poll() is not None:
            return self.p.returncode
        self.p.send_signal(signal.SIGTERM)
        try:
            return self.p.wait(timeout)
        except subprocess.TimeoutExpired:
            self.kill()
            return 'hung'


def psql(port, sql, check=True):
    r = subprocess.run(['psql', '-h', '127.0.0.1', '-p', str(port), '-U', 'test', '-d', 'test', '-X', '-At',
                        '-v', 'ON_ERROR_STOP=1', '-c', sql], capture_output=True, text=True, timeout=120)
    if check and r.returncode != 0:
        raise RuntimeError('psql on %d: %s: %s' % (port, sql[:80], r.stderr.strip()))
    return r


DOORSQL = None      # the SQL Server and Oracle client (doorsql.lxl), built in main
ANQ = 'select object_name, column_name, annotation_name, annotation_value from user_annotations_usage order by 2 nulls first, 3, 4'
GRQ = 'select graph_name from user_property_graphs order by 1'
GTQ = 'select count(*) from graph_table (gsoc match (a is gv) -[e is ge]->{1,2} (b) columns (a.id as x))'
ASQ = 'select assertion_name, status, validated from user_assertions order by 1'


def door(kind, port, sql, extra=''):
    """One statement through the TDS or TNS door on port (doorsql): its rows,
    'ok N', or 'error N: message'."""
    if kind == 'tds':
        cs = 'Server=127.0.0.1,%d;UID=sa;PWD=sa;Encrypt=no;%s' % (port, extra)
    else:
        cs = 'User Id=sa;Password=sa;Data Source=127.0.0.1:%d/%s' % (port, extra or 'lexdb')
    r = subprocess.run([DOORSQL, kind, cs, sql], capture_output=True, text=True, timeout=60)
    return r.stdout.strip()


def libpq(ports, attrs, sql):
    """psql with a host list of ports and target_session_attrs: the answer, or the error."""
    hosts = ','.join('127.0.0.1' for _ in ports)
    r = subprocess.run(['psql', '-X', '-At', 'host=%s port=%s user=test dbname=test target_session_attrs=%s'
                        % (hosts, ','.join(str(p) for p in ports), attrs), '-c', sql], capture_output=True, text=True, timeout=60)
    return r.stdout.strip() if r.returncode == 0 else 'error: ' + r.stderr.strip()


def answers(port):
    out = []
    for q in QUERIES:
        r = psql(port, q, check=False)
        out.append(r.stdout if r.returncode == 0 else 'error: ' + r.stderr.strip())
    return out


def writes(rng, rnd):
    """One round's statements for the master."""
    sql = []
    for _ in range(rng.randrange(3, 8)):
        k = rng.randrange(8)
        a = rng.randrange(1, 3000)
        if k == 0:
            sql.append("insert into t select i, i %% 97, i %% 5, 'r%d-' || i from generate_series(%d, %d) i "
                       "where i not in (select id from t)" % (rnd, a, a + rng.randrange(1, 200)))
        elif k == 1:
            sql.append("update t set v = v + %d where id between %d and %d" % (rng.randrange(1, 9), a, a + 300))
        elif k == 2:
            sql.append("delete from t where id between %d and %d" % (a, a + rng.randrange(1, 40)))
        elif k == 3:
            sql.append("update t set s = '%s' where id = %d" % ('L' * rng.randrange(1500, 9000), a))
        elif k == 4:
            k = rnd * 100 + rng.randrange(100)
            sql.append("insert into u select i, 'u%d' from generate_series(%d, %d) i where i not in (select id from u)" % (rnd, k, k))
        elif k == 5:
            sql.append("update t set g = (g + 1) %% 5 where id %% 13 = %d" % rng.randrange(13))
        elif k == 6:
            # a range delete of r, whose key is its whole index
            # (half of them in a block, after an insert into the range: the block's own writes count, stage 5)
            lo, hi = a * 10, a * 10 + rng.randrange(100, 5000)
            if rng.randrange(2):
                sql.append("begin; insert into r select i, repeat('b', 60) from generate_series(%d, %d) i where i not in (select id from r); "
                           "delete from r where id >= %d and id < %d; commit" % (lo, lo + 50, lo + 20, hi))
            else:
                sql.append("delete from r where id >= %d and id < %d" % (lo, hi))
        else:
            sql.append("insert into r select i, repeat('r', 60) from generate_series(%d, %d) i where i not in (select id from r)"
                       % (a * 10, a * 10 + rng.randrange(100, 3000)))
    return sql


def children(pid):
    try:
        return [int(x) for x in open('/proc/%d/task/%d/children' % (pid, pid)).read().split()]
    except OSError:
        return []


def holds_lock(pid, data):
    lock = os.path.join(data, 'lock')
    try:
        for fd in os.listdir('/proc/%d/fd' % pid):
            try:
                if os.readlink('/proc/%d/fd/%s' % (pid, fd)) == lock:
                    return True
            except OSError:
                pass
    except OSError:
        pass
    return False


def ports_open(ports):
    try:
        for p in ports:
            socket.create_connection(('127.0.0.1', p), 0.2).close()
        return True
    except OSError:
        return False


def wait_for(cond, timeout):
    end = time.time() + timeout
    while time.time() < end:
        if cond():
            return True
        time.sleep(0.05)
    return False


def doors_checked(mport, rport, tport, oport, want, fail):
    """Every door of the replicas answers as its product's read-only secondary (9.137), and libpq's host lists pick by
    target_session_attrs. want: the master's count(*), sum(v) of s."""
    count = want.split('|')[0].strip()
    for attrs, rec in (('read-write', 'f'), ('primary', 'f'), ('standby', 't'), ('read-only', 't'), ('prefer-standby', 't')):
        for ports in ([mport, rport], [rport, mport]):
            got = libpq(ports, attrs, 'select pg_is_in_recovery()')
            if got != rec:
                fail('supervised: libpq target_session_attrs=%s over %s picked %s, not %s' % (attrs, ports, got, rec))
    got = door('tds', tport + 1, 'select count(*) from s')
    if got != count:
        fail('supervised: the replicas\' TDS door gives %s, not %s' % (got, count))
    got = door('tds', tport + 1, 'insert into s values (-1, -1)')
    if not got.startswith('error 3906: Failed to update database "lexdb" because the database is read-only.'):
        fail('supervised: a write through a replica\'s TDS door: %s' % got)
    # temporary tables and table variables on a replica, as a readable secondary's tempdb (9.137 phase 5)
    got = door('tds', tport + 1, 'create table #x (id int primary key, v int); create index xv on #x (v); '
               'insert into #x select id, v from s where id <= 100; select count(*), sum(x.v) from #x x join s on s.id = x.id where x.v > 0')
    if got != '100|5050':
        fail('supervised: a #temporary table on a replica: %s' % got)
    got = door('tds', tport + 1, 'declare @t table (a int primary key); insert into @t select id from s where id <= 10; '
               'select id into #y from s where id > 4990; select (select count(*) from @t), (select count(*) from #y)')
    if got != '10|%d' % (int(count) - 4990):
        fail('supervised: a table variable and SELECT INTO #y on a replica: %s' % got)
    got = door('tns', oport + 1, 'select count(*) from s')
    if got != count:
        fail('supervised: the replicas\' TNS door gives %s, not %s' % (got, count))
    got = door('tns', oport + 1, 'create global temporary table g (a number) on commit delete rows')
    if not got.startswith('error 16000: ORA-16000'):
        fail('supervised: CREATE GLOBAL TEMPORARY TABLE on a replica: %s' % got)
    got = door('tns', oport + 1, 'insert into s values (-1, -1)')
    if not got.startswith('error 16000: ORA-16000'):
        fail('supervised: a write through a replica\'s TNS door: %s' % got)
    got = door('tns', oport + 1, 'select open_mode, database_role from v$database')
    if got != "'READ ONLY WITH APPLY'|'PHYSICAL STANDBY'":
        fail('supervised: v$database on a replica: %s' % got)
    got = door('tns', oport, 'select open_mode, database_role from v$database')
    if got != "'READ WRITE'|'PRIMARY'":
        fail('supervised: v$database on the master: %s' % got)
    # routing: the master sends read-only clients to a replica (ENVCHANGE 20, REDIRECT), which announced its doors
    ro = 'select cast(is_read_only as int) from sys.databases where name = db_name()'
    for intent, want_ro in (('ReadOnly', '1'), ('ReadWrite', '0')):
        got = door('tds', tport, ro, 'ApplicationIntent=' + intent)
        if got != want_ro:
            fail('supervised: ApplicationIntent=%s on the master reached is_read_only %s' % (intent, got))
    for svc, role in (('lexdb_ro', "'PHYSICAL STANDBY'"), ('freepdb1_ro', "'PHYSICAL STANDBY'"), ('lexdb', "'PRIMARY'")):
        got = door('tns', oport, 'select database_role from v$database', svc)
        if got != role:
            fail('supervised: service %s on the master reached %s' % (svc, got))


def supervised(exe, work, env, fail):
    data = os.path.join(work, 'sdata')
    mport = free_port()
    rport = free_port()
    # the other doors (9.137): the replicas' on the master's ports + 1 (the default), so a port whose next is free
    # (another process on it made the replicas fail, "Address already in use", and the supervisor stop)
    tport = free_port_pair({mport, rport})
    oport = free_port_pair({mport, rport, tport, tport + 1})
    log = os.path.join(work, 'supervised.log')
    sup = Proc([exe, data, '127.0.0.1:%d' % mport, '--replicas', '2', '--replica-addr', '127.0.0.1:%d' % rport,
                '--tds', '127.0.0.1:%d' % tport, '--tns', '127.0.0.1:%d' % oport],
               mport, log, env)
    sup.start()
    if not sup.ready():
        fail('supervised: the master did not start')
    replica_up = lambda: psql(rport, 'select 1', check=False).returncode == 0
    if not wait_for(replica_up, 60):
        fail('supervised: the replicas did not start')
    if not wait_for(lambda: ports_open([tport, oport, tport + 1, oport + 1]), 30):
        fail('supervised: the TDS and TNS doors did not open')
    psql(mport, 'create table s (id int primary key, v int not null)')
    psql(mport, 'insert into s select i, i from generate_series(1, 5000) i')
    want = psql(mport, 'select count(*), sum(v) from s').stdout
    same = lambda: psql(rport, 'select count(*), sum(v) from s', check=False).stdout == want
    # every replica: enough connections that both answer
    if not wait_for(lambda: all(same() for _ in range(8)), 10):
        fail('supervised: the replicas did not catch up')
    doors_checked(mport, rport, tport, oport, want, fail)
    kids = children(sup.p.pid)
    if len(kids) != 3:
        fail('supervised: %d workers, not 3' % len(kids))
    masters = [k for k in kids if holds_lock(k, data)]
    if len(masters) != 1:
        fail('supervised: %d workers hold the lock' % len(masters))
    os.kill(masters[0], signal.SIGKILL)
    if not wait_for(lambda: len(children(sup.p.pid)) == 3 and masters[0] not in children(sup.p.pid), 10):
        fail('supervised: the master was not started again')
    if not wait_for(lambda: psql(mport, 'select count(*), sum(v) from s', check=False).stdout == want, 60):
        fail('supervised: the master did not come back with the data')
    psql(mport, 'insert into s values (5001, 5001)')
    want = psql(mport, 'select count(*), sum(v) from s').stdout
    if not wait_for(lambda: all(same() for _ in range(8)), 60):
        fail('supervised: the replicas did not come back after the master')
    reps = [k for k in children(sup.p.pid) if not holds_lock(k, data)]
    os.kill(reps[0], signal.SIGKILL)
    if not wait_for(lambda: len(children(sup.p.pid)) == 3 and reps[0] not in children(sup.p.pid), 10):
        fail('supervised: the replica was not started again')
    if not wait_for(lambda: all(same() for _ in range(8)), 60):
        fail('supervised: the replica did not come back')
    if not wait_for(lambda: ports_open([tport + 1, oport + 1]), 30):
        fail('supervised: the replicas\' TDS and TNS doors did not come back')
    doors_checked(mport, rport, tport, oport, want, fail)
    w = psql(rport, 'delete from s', check=False)
    if '25006' not in w.stderr and 'read-only' not in w.stderr:
        fail('supervised: a write on a replica was not refused')
    code = sup.stop()
    if code != 0:
        fail('supervised: the supervisor stopped with %s' % code)
    print('replica test: supervised, a master and 2 replicas: the master killed and started again with the replicas, '
          'a replica killed and started again, stopped by SIGTERM: passed', flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--rounds', type=int, default=12)
    ap.add_argument('--seed', type=int, default=None)
    ap.add_argument('--keep', action='store_true')
    a = ap.parse_args()
    if shutil.which('psql') is None:
        print('replica test: psql is not installed: skipped')
        sys.exit(77)
    seed = a.seed if a.seed is not None else random.randrange(1 << 30)
    rng = random.Random(seed)
    work = tempfile.mkdtemp(prefix='lexdb-replica-')
    exe = os.path.join(work, 'lexdb')
    r = subprocess.run([LXLC, os.path.join(ROOT, 'cmd', 'lexdb.lxl'), '-o', exe], capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit('replica.py: building lexdb failed:\n' + r.stdout + r.stderr)
    global DOORSQL
    DOORSQL = os.path.join(work, 'doorsql')
    r = subprocess.run([LXLC, os.path.join(HERE, 'doorsql.lxl'), '-o', DOORSQL], capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit('replica.py: building doorsql failed:\n' + r.stdout + r.stderr)
    data = os.path.join(work, 'data')
    mport, rport, rtds, rtns, mtns, mtds = free_port(), free_port(), free_port(), free_port(), free_port(), free_port()
    env = dict(os.environ, LEXDB_CACHE_MB='4', LEXDB_SEG_KB='1024', LEXDB_CKPT_KB='512')
    # (the master's Oracle door: the annotations, design/lexdb-new-features.md 8.5, made there)
    master = Proc([exe, data, '127.0.0.1:%d' % mport, '--tns', '127.0.0.1:%d' % mtns, '--tds', '127.0.0.1:%d' % mtds], [mport, mtns, mtds],
                  os.path.join(work, 'master.log'), env)
    # the replica serves the SQL Server and Oracle doors too (9.137)
    replica = Proc([exe, '--replica', data, '127.0.0.1:%d' % rport, '--tds', '127.0.0.1:%d' % rtds, '--tns', '127.0.0.1:%d' % rtns],
                   [rport, rtds, rtns], os.path.join(work, 'replica.log'), env)
    print('replica test: seed %d, %d rounds, work %s' % (seed, a.rounds, work), flush=True)

    def fail(why):
        replica.kill()
        master.kill()
        print('FAIL: ' + why)
        for name in ('master.log', 'replica.log'):
            p = os.path.join(work, name)
            if os.path.exists(p):
                print('--- ' + name)
                print(''.join(open(p).readlines()[-15:]))
        print('work kept: ' + work)
        sys.exit(1)

    def caught_up(rnd):
        want = answers(mport)
        end = time.time() + 10
        got = None
        while time.time() < end:
            got = answers(rport)
            if got == want:
                return
            time.sleep(0.05)
        for q, w, g in zip(QUERIES, want, got):
            if w != g:
                fail('round %d: the replica did not catch up: %s\n  master  %s\n  replica %s' % (rnd, q, w[:300], g[:300]))

    # Oracle's annotations (catalog entries, no rows): the replica's USER_ANNOTATIONS_USAGE is the master's
    def annots_same(rnd, want_name=None):
        want = door('tns', mtns, ANQ)
        if want_name is not None and want_name not in want:
            fail('round %d: the master lost annotation %s: %s' % (rnd, want_name, want))
        end = time.time() + 10
        got = None
        while time.time() < end:
            got = door('tns', rtns, ANQ)
            if got == want:
                return want
            time.sleep(0.05)
        fail('round %d: the replica\'s annotations are not the master\'s:\n  master  %s\n  replica %s' % (rnd, want, got))

    # Oracle's property graphs (a catalog row each): the replica's are the master's, and so is a GRAPH_TABLE over them
    def graphs_same(rnd, want_name=None):
        want = (door('tns', mtns, GRQ), door('tns', mtns, GTQ))
        if want_name is not None and want_name not in want[0]:
            fail('round %d: the master lost graph %s: %s' % (rnd, want_name, want))
        end = time.time() + 10
        got = None
        while time.time() < end:
            got = (door('tns', rtns, GRQ), door('tns', rtns, GTQ))
            if got == want:
                return want
            time.sleep(0.05)
        fail('round %d: the replica\'s graphs are not the master\'s:\n  master  %s\n  replica %s' % (rnd, want, got))

    # Oracle's assertions (a catalog row each, and their tables' refBy): the replica's are the master's
    def asserts_same(rnd, want_name=None):
        want = door('tns', mtns, ASQ)
        if want_name is not None and want_name not in want:
            fail('round %d: the master lost assertion %s: %s' % (rnd, want_name, want))
        end = time.time() + 10
        got = None
        while time.time() < end:
            got = door('tns', rtns, ASQ)
            if got == want:
                return want
            time.sleep(0.05)
        fail('round %d: the replica\'s assertions are not the master\'s:\n  master  %s\n  replica %s' % (rnd, want, got))

    # a row that breaks assertion av_pos (or the one named) refused on the master
    def asserted(rnd, v=-1):
        w = door('tns', mtns, 'insert into av values (%d, %d)' % (100000 + rnd, v))
        if not w.startswith('error 8601:'):
            fail('round %d: a row breaking an assertion on the master: %s' % (rnd, w))

    # the assertions made in the PostgreSQL door (pg_av) and the T-SQL door (ts_av, deferred: checked at a statement's end on its
    # own) checked on the master in their doors, and the replica's information_schema.ASSERTIONS the master's
    ISQ = 'select constraint_schema, constraint_name, is_deferrable, initially_deferred from information_schema.assertions order by 2'
    def doors_asserted(rnd):
        w = psql(mport, 'insert into sa.av values (%d, 555)' % (200000 + rnd), check=False)
        if 'assertion "pg_av" is violated' not in w.stderr:
            fail('round %d: a row breaking pg_av on the master: %s %s' % (rnd, w.stdout, w.stderr))
        w = door('tds', mtds, 'insert into sa.av values (%d, 666)' % (200000 + rnd))
        if not w.startswith('error 547:') or 'ts_av' not in w:
            fail('round %d: a row breaking ts_av on the master: %s' % (rnd, w))
        want = psql(mport, ISQ).stdout
        if 'pg_av' not in want or 'ts_av' not in want:
            fail('round %d: the master lost pg_av or ts_av: %s' % (rnd, want))
        end = time.time() + 10
        got = None
        while time.time() < end:
            got = psql(rport, ISQ, check=False).stdout
            if got == want:
                return
            time.sleep(0.05)
        fail('round %d: the replica\'s information_schema.assertions is not the master\'s:\n  master  %s\n  replica %s' % (rnd, want, got))

    master.start()
    if not master.ready():
        fail('the master did not start')
    for q in ['create table av (id number primary key, v number)', 'create assertion av_pos check (not exists (select 1 from av where v < 0))']:
        w = door('tns', mtns, q)
        if not w.startswith('ok'):
            fail('the assertion was not made: %s: %s' % (q, w))
    w = psql(mport, 'create assertion pg_av check (not exists (select 1 from sa.av where v = 555))', check=False)
    if w.returncode != 0:
        fail('pg_av was not made: ' + w.stderr)
    w = door('tds', mtds, 'create assertion ts_av check (not exists (select 1 from sa.av where v = 666)) deferrable initially deferred')
    if not w.startswith('ok'):
        fail('ts_av was not made: ' + w)
    w = door('tns', mtns, "create table an (id number primary key annotations (Display 'Id'), v number annotations (Hidden)) annotations (Note 'n')")
    if not w.startswith('ok'):
        fail('the annotated table was not made: ' + w)
    for q in ['create table gv (id number primary key)', 'create table ge (id number primary key, s number, d number)',
              'insert into gv values (1)', 'insert into gv values (2)', 'insert into ge values (1, 1, 2)',
              'create property graph gsoc vertex tables (gv) edge tables (ge source key (s) references gv (id) destination key (d) references gv (id))']:
        w = door('tns', mtns, q)
        if not w.startswith('ok'):
            fail('the graph was not made: %s: %s' % (q, w))
    psql(mport, "create table t (id int primary key, v int not null, g int not null, s text) using compressed")   # (compressed leaves on a replica: 9.152)
    psql(mport, "create index t_g on t (g)")
    psql(mport, "create table u (id int primary key, name text)")
    psql(mport, "create table r (id int primary key, s text) using compressed")
    # (one load of 25,000 rows: a dictionary is trained for r at its commit, which the replica reads from the catalog and the log: 9.153)
    psql(mport, "insert into r select g, 'row ' || g || ' of the load, ' || (g % 97) || ' things noted' from generate_series(2000000, 2024999) g")
    psql(mport, "insert into r select i, repeat('r', 60) from generate_series(1, 30000) i")
    psql(mport, "insert into t select i, i % 97, i % 5, 'row ' || i from generate_series(1, 20000) i")
    replica.start()
    if not replica.ready():
        fail('the replica did not start')
    caught_up(0)
    # rows that break av_pos, written while it is disabled: in the log, applied by the replica (no assertion is checked there)
    for q in ['alter assertion av_pos disable', 'insert into av values (300000, -5)', 'alter assertion av_pos enable novalidate']:
        w = door('tns', mtns, q)
        if not w.startswith('ok'):
            fail('%s: %s' % (q, w))
    end = time.time() + 10
    got = None
    while time.time() < end:
        got = door('tns', rtns, 'select count(*) from av where v = -5')
        if got == '1':
            break
        time.sleep(0.05)
    if got != '1':
        fail('the replica did not apply a row breaking a disabled assertion: ' + str(got))
    refused = 0
    for rnd in range(1, a.rounds + 1):
        sql = writes(rng, rnd)
        if rnd % 4 == 0:
            sql.append('create table t%d (a int primary key, b text)' % rnd)
            sql.append("insert into t%d values (1, 'x'), (2, 'y')" % rnd)
            QUERIES.append('select a, b from t%d order by a' % rnd)        # a table made since
        kill_replica = rnd % 3 == 0
        bg = None
        if kill_replica:
            # the writes go on while the replica is killed
            bg = subprocess.Popen(['psql', '-h', '127.0.0.1', '-p', str(mport), '-U', 'test', '-d', 'test', '-X', '-q',
                                   '-v', 'ON_ERROR_STOP=1', '-c', '; '.join(sql)],
                                  stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
            time.sleep(rng.uniform(0.0, 0.3))
            replica.kill()
            if bg.wait(120) != 0:
                fail('round %d: the master failed while the replica was killed: %s' % (rnd, bg.stderr.read()))
            replica.start()
            if not replica.ready():
                fail('round %d: the replica did not start again' % rnd)
        else:
            for q in sql:
                psql(mport, q)
        caught_up(rnd)
        w = door('tns', mtns, "alter table an annotations (add if not exists r%d 'round')" % rnd)
        if not w.startswith('ok'):
            fail('round %d: an annotation was not added: %s' % (rnd, w))
        annots_same(rnd)
        for q in ['create property graph gr%d vertex tables (gv)' % rnd, 'insert into ge values (%d, %d, %d)' % (rnd + 1, 1 + rnd % 2, 2 - rnd % 2)]:
            w = door('tns', mtns, q)
            if not w.startswith('ok'):
                fail('round %d: %s: %s' % (rnd, q, w))
        graphs_same(rnd)
        for q in ['create assertion ar%d check (not exists (select 1 from av where v = %d))' % (rnd, 1000 + rnd), 'insert into av values (%d, %d)' % (rnd, rnd)]:
            w = door('tns', mtns, q)
            if not w.startswith('ok'):
                fail('round %d: %s: %s' % (rnd, q, w))
        asserts_same(rnd)
        asserted(rnd)
        asserted(rnd, 1000 + rnd)
        doors_asserted(rnd)
        w = door('tns', rtns, 'create assertion on_replica check (not exists (select 1 from av where v = 0))')
        if not w.startswith('error 16000:'):
            fail('round %d: CREATE ASSERTION on the replica: %s' % (rnd, w))
        w = door('tns', rtns, 'create property graph on_replica vertex tables (gv)')
        if not w.startswith('error 16000:'):
            fail('round %d: CREATE PROPERTY GRAPH on the replica: %s' % (rnd, w))
        w = psql(rport, "insert into u values (999999, 'no')", check=False)
        if '25006' in w.stderr or 'read-only' in w.stderr:
            refused += 1
        else:
            fail('round %d: a write on the replica was not refused: %s %s' % (rnd, w.stdout, w.stderr))
        for kind, p, num in (('tds', rtds, 'error 3906:'), ('tns', rtns, 'error 16000:')):
            w = door(kind, p, "insert into u values (999999, 'no')")
            if not w.startswith(num):
                fail('round %d: a write through the replica\'s %s door: %s' % (rnd, kind, w))
            got = door(kind, p, 'select count(*) from t')
            want = psql(mport, 'select count(*) from t').stdout.strip()
            if got != want:
                fail('round %d: the replica\'s %s door gives %s rows of t, the master %s' % (rnd, kind, got, want))
            if kind == 'tds':
                # a #temporary table of t's rows, joined back (9.137 phase 5)
                got = door(kind, p, 'select id into #r from t; select count(*) from #r r join t on t.id = r.id')
                if got != want:
                    fail('round %d: a #temporary table on the replica gives %s rows, t has %s' % (rnd, got, want))
        if rnd == a.rounds // 2:
            # the last DDL before the master is killed: in its log only, replayed when it starts again
            w = door('tns', mtns, "alter table an modify (v annotations (add before_kill 'k'))")
            if not w.startswith('ok'):
                fail('an annotation was not added before the kill: ' + w)
            w = door('tns', mtns, 'create property graph before_kill vertex tables (gv)')
            if not w.startswith('ok'):
                fail('a graph was not made before the kill: ' + w)
            w = door('tns', mtns, 'create assertion before_kill_a check (not exists (select 1 from av where v = 77777))')
            if not w.startswith('ok'):
                fail('an assertion was not made before the kill: ' + w)
            master.kill()
            try:
                code = replica.p.wait(10)
            except subprocess.TimeoutExpired:
                fail('the replica did not stop after the master was killed')
            if code != 1:
                fail('the replica stopped with %s after the master was killed, not 1' % code)
            master.start()
            if not master.ready():
                fail('the master did not recover')
            replica.start()
            if not replica.ready():
                fail('the replica did not start after the master recovered')
            caught_up(rnd)
            annots_same(rnd, 'BEFORE_KILL')
            graphs_same(rnd, 'BEFORE_KILL')
            asserts_same(rnd, 'BEFORE_KILL_A')
            asserted(rnd, 77777)
            doors_asserted(rnd)
    gt_before = door('tns', mtns, GTQ)
    code = master.stop()
    if code != 0:
        fail('the master stopped with %s' % code)
    try:
        rc = replica.p.wait(10)
    except subprocess.TimeoutExpired:
        fail('the replica did not stop after the master did')
    # a clean close: the annotations are there when it starts again
    master.start()
    if not master.ready():
        fail('the master did not start again after a clean close')
    got = door('tns', mtns, ANQ)
    if 'BEFORE_KILL' not in got or ('R%d' % a.rounds) not in got:
        fail('the annotations after a clean close: ' + got)
    got = door('tns', mtns, GRQ)
    if 'BEFORE_KILL' not in got or ('GR%d' % a.rounds) not in got:
        fail('the graphs after a clean close: ' + got)
    got = door('tns', mtns, GTQ)
    if got != gt_before:
        fail('GRAPH_TABLE after a clean close: %s, before it %s' % (got, gt_before))
    got = door('tns', mtns, ASQ)
    if 'BEFORE_KILL_A' not in got or ('AR%d' % a.rounds) not in got or 'AV_POS' not in got:
        fail('the assertions after a clean close: ' + got)
    asserted(a.rounds + 1)
    asserted(a.rounds + 1, 77777)
    w = psql(mport, 'insert into sa.av values (400001, 555)', check=False)
    if 'assertion "pg_av" is violated' not in w.stderr:
        fail('pg_av after a clean close: %s %s' % (w.stdout, w.stderr))
    w = door('tds', mtds, 'insert into sa.av values (400002, 666)')
    if not w.startswith('error 547:'):
        fail('ts_av after a clean close: ' + w)
    w = door('tns', mtns, 'create table av_pos (x number)')
    if not w.startswith('error 955:'):
        fail('a table of an assertion\'s name after a clean close: ' + w)
    if master.stop() != 0:
        fail('the master did not stop again')
    print('replica test: %d rounds, the replica caught up every round, %d writes refused, killed and started again %d times, '
          'the master killed once: passed' % (a.rounds, refused, a.rounds // 3), flush=True)
    supervised(exe, work, env, fail)
    if not a.keep:
        shutil.rmtree(work)


if __name__ == '__main__':
    main()
