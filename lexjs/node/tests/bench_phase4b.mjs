import net from 'node:net';
import http from 'node:http';

// 1. TCP loopback echo: 1000 x 4 KB packets
await new Promise((resolve, reject) => {
  const srv = net.createServer((s) => s.on('data', (d) => s.write(d)));
  srv.listen(0, '127.0.0.1', () => {
    const port = srv.address().port;
    const pkt = Buffer.alloc(4096, 0x42);
    const total = 1000;
    const targetBytes = total * 4096;
    let gotBytes = 0;
    const t0 = performance.now();
    const cli = net.connect(port, '127.0.0.1', () => {
      for (let i = 0; i < total; i++) cli.write(pkt);
    });
    cli.on('data', (d) => {
      gotBytes += d.length;
      if (gotBytes >= targetBytes) {
        const dt = performance.now() - t0;
        console.log(`tcp_echo_1000x4kb_ms=${dt.toFixed(2)}`);
        cli.destroy();
        srv.close(() => resolve());
      }
    });
    cli.on('error', reject);
  });
});

// 2. HTTP/1.1 loopback sequential (500 requests)
await new Promise((resolve, reject) => {
  const srv = http.createServer((req, res) => {
    res.writeHead(200, { 'Content-Type': 'text/plain' });
    res.end('ok');
  });
  srv.listen(0, '127.0.0.1', async () => {
    const port = srv.address().port;
    const n = 500;
    const t0 = performance.now();
    for (let i = 0; i < n; i++) {
      await new Promise((res, rej) => {
        http.get({ hostname: '127.0.0.1', port, path: '/' }, (r) => {
          r.on('data', () => {});
          r.on('end', res);
        }).on('error', rej);
      });
    }
    const dt = performance.now() - t0;
    console.log(`http_seq_500_ms=${dt.toFixed(2)} rps=${Math.round(n / (dt / 1000))}`);

    // 3. HTTP/1.1 loopback concurrent batches (500 requests, 25 at a time)
    const t1 = performance.now();
    for (let b = 0; b < 20; b++) {
      await Promise.all(Array.from({ length: 25 }, () => new Promise((res, rej) => {
        http.get({ hostname: '127.0.0.1', port, path: '/' }, (r) => {
          r.on('data', () => {});
          r.on('end', res);
        }).on('error', rej);
      })));
    }
    const dt1 = performance.now() - t1;
    console.log(`http_conc_500_ms=${dt1.toFixed(2)} rps=${Math.round(n / (dt1 / 1000))}`);
    srv.close(() => resolve());
  });
});
