'use strict';
const log = (x) => console.log(x);

log('platform=' + process.platform + ' arch=' + process.arch);
log('hasPid=' + (typeof process.pid === 'number' && process.pid > 0));
log('hasPpid=' + (typeof process.ppid === 'number' && process.ppid > 0));
log('uidType=' + (typeof process.getuid() === 'number' && typeof process.getgid() === 'number' && typeof process.geteuid() === 'number' && typeof process.getegid() === 'number'));
log('argvSlice=' + process.argv.slice(2).join(','));

// process.env Proxy
process.env.LEXNODE_TEST_KEY = 12345;
log('envGet=' + process.env.LEXNODE_TEST_KEY + ' has=' + ('LEXNODE_TEST_KEY' in process.env));
log('envKeysHas=' + Object.keys(process.env).includes('LEXNODE_TEST_KEY'));
delete process.env.LEXNODE_TEST_KEY;
log('envDeleted=' + (process.env.LEXNODE_TEST_KEY === undefined) + ' has=' + ('LEXNODE_TEST_KEY' in process.env));

// cwd / chdir
const origCwd = process.cwd();
process.chdir('/tmp');
log('chdirTmp=' + (process.cwd() === '/tmp'));
process.chdir(origCwd);
log('chdirBack=' + (process.cwd() === origCwd));

// hrtime / hrtime.bigint
const h0 = process.hrtime();
const h1 = process.hrtime(h0);
log('hrtime=' + (Array.isArray(h0) && h0.length === 2 && h1[0] >= 0 && h1[1] >= 0));
const hb = process.hrtime.bigint();
log('hrtimeBigint=' + (typeof hb === 'bigint' && hb > 0n));

// uptime / memoryUsage / cpuUsage
log('uptime=' + (process.uptime() >= 0));
const mem = process.memoryUsage();
log('mem=' + (mem.rss > 0 && mem.heapTotal > 0 && mem.heapUsed > 0));
const cpu = process.cpuUsage();
log('cpu=' + (typeof cpu.user === 'number' && typeof cpu.system === 'number'));

// EventEmitter inheritance on process
let procEv = '';
process.on('custom-test', (v) => { procEv = v; });
process.emit('custom-test', 'ok');
log('procEmit=' + procEv + ' count=' + process.listenerCount('custom-test'));

// exitCode getter/setter
process.exitCode = 0;
log('exitCode=' + process.exitCode);

// stdout / stderr
process.stdout.write('stdout-direct\n');
process.stderr.write('stderr-direct\n');
