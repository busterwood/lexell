#!/usr/bin/env python3
"""HTTP/3 server benchmark: Lexell httpserver (native -O, pure-Lexell QUIC/H3) vs Go quic-go/http3 vs Rust h3/quinn.

    python3 lexell/cmd/http3_bench.py [--servers lexell,go,rust]
                                      [--cases 1x1,1x10,1x100,10x10]
                                      [--seconds 5]

Each server answers GET / with "hello, world\\n" (text/plain) over HTTP/3 (QUIC v1 + TLS 1.3)
on one core (CPU 0; GOMAXPROCS=1 for Go, single process for Lexell).
A shared neutral Go quic-go/http3 load client runs on CPUs 4-7,12-15 (separate physical
cores from CPU 0 / SMT sibling CPU 8) with C independent HTTP/3 connections and S concurrent
streams per connection (CxS), verifying ProtoMajor == 3, StatusCode == 200, and body length 13
on every reply.
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
LEXELL = os.path.dirname(HERE)
DEFAULT_LXLC = os.path.join(LEXELL, 'compiler', 'out', 'lxlc')

LXL_SRV_SRC = r'''import "httpserver" as http
import "net"
import "os"
import "tls"

type App = value record {}

fn hello(app: &App, rq: mut &http.Request, w: mut &http.Response): Result[Unit, http.Error] {
    return w.text("hello, world\n")
}

fn main() {
    var r = http.router[App]()
    r.handle("GET /{$}", hello)
    var cfg = http.defaults()
    cfg.logFd = -1
    cfg.h2 = true
    cfg.h3 = true
    cfg.maxConcurrentStreams = 256
    let ln = net.listen("127.0.0.1:0").unwrap()
    eprintln("listening on " + ln.localAddr())
    var to = tls.defaults()
    to.certFile = os.envOr("H3_CERT", "")
    to.keyFile = os.envOr("H3_KEY", "")
    to.alpn = "h2,http/1.1"
    let ctx = tls.server(to).unwrap()
    let _s = http.serveTls(ln, ctx, App{}, r, cfg).unwrap()
}
'''

GO_SRV_SRC = r'''package main

import (
	"crypto/tls"
	"fmt"
	"net"
	"net/http"
	"os"

	"github.com/quic-go/quic-go"
	"github.com/quic-go/quic-go/http3"
)

func main() {
	mux := http.NewServeMux()
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "text/plain")
		w.Write([]byte("hello, world\n"))
	})
	cert, err := tls.LoadX509KeyPair(os.Getenv("H3_CERT"), os.Getenv("H3_KEY"))
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	pc, err := net.ListenPacket("udp4", "127.0.0.1:0")
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	srv := &http3.Server{
		Handler: mux,
		TLSConfig: &tls.Config{
			Certificates: []tls.Certificate{cert},
			NextProtos:   []string{http3.NextProtoH3},
		},
		QUICConfig: &quic.Config{
			MaxIncomingStreams: 256,
		},
	}
	fmt.Fprintln(os.Stderr, "listening on", pc.LocalAddr().String())
	if err := srv.Serve(pc); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
'''

GO_LOAD_SRC = r'''package main

import (
	"crypto/tls"
	"fmt"
	"io"
	"net/http"
	"os"
	"sort"
	"strconv"
	"sync"
	"time"

	"github.com/quic-go/quic-go/http3"
)

func main() {
	addr := os.Args[1]
	conns, _ := strconv.Atoi(os.Args[2])
	streams, _ := strconv.Atoi(os.Args[3])
	secs, _ := strconv.Atoi(os.Args[4])

	url := "https://" + addr + "/"

	clients := make([]*http.Client, conns)
	transports := make([]*http3.Transport, conns)
	for i := 0; i < conns; i++ {
		tr := &http3.Transport{
			TLSClientConfig: &tls.Config{InsecureSkipVerify: true},
		}
		transports[i] = tr
		clients[i] = &http.Client{Transport: tr}
		// Warm up connection so QUIC/TLS handshake completes before timed window
		resp, err := clients[i].Get(url)
		if err != nil {
			fmt.Fprintf(os.Stderr, "warmup failed: %v\n", err)
			os.Exit(1)
		}
		io.Copy(io.Discard, resp.Body)
		resp.Body.Close()
		if resp.ProtoMajor != 3 {
			fmt.Fprintf(os.Stderr, "expected HTTP/3, got %s\n", resp.Proto)
			os.Exit(1)
		}
	}

	totalWorkers := conns * streams
	lats := make([][]int64, totalWorkers)
	errs := make([]int64, totalWorkers)
	var wg sync.WaitGroup
	start := time.Now()
	end := start.Add(time.Duration(secs) * time.Second)

	for c := 0; c < conns; c++ {
		for s := 0; s < streams; s++ {
			idx := c*streams + s
			cl := clients[c]
			wg.Add(1)
			go func(w int, client *http.Client) {
				defer wg.Done()
				buf := make([]byte, 64)
				local := make([]int64, 0, 8192)
				var e int64
				for time.Now().Before(end) {
					t0 := time.Now()
					resp, err := client.Get(url)
					if err != nil {
						e++
						continue
					}
					n := 0
					for {
						k, rerr := resp.Body.Read(buf)
						n += k
						if rerr != nil {
							break
						}
					}
					resp.Body.Close()
					if resp.StatusCode != 200 || resp.ProtoMajor != 3 || n != 13 {
						e++
						continue
					}
					local = append(local, time.Since(t0).Nanoseconds())
				}
				lats[w] = local
				errs[w] = e
			}(idx, cl)
		}
	}
	wg.Wait()
	elapsed := time.Since(start).Seconds()

	var all []int64
	var totalErr int64
	for i := 0; i < totalWorkers; i++ {
		all = append(all, lats[i]...)
		totalErr += errs[i]
	}
	sort.Slice(all, func(i, j int) bool { return all[i] < all[j] })
	n := len(all)
	rps := int64(float64(n) / elapsed)
	var p50, p99 int64
	if n > 0 {
		p50 = all[n*50/100] / 1000
		p99 = all[n*99/100] / 1000
	}
	fmt.Printf("requests %d rps %d p50 %d p99 %d errors %d\n", n, rps, p50, p99, totalErr)
	for _, tr := range transports {
		tr.Close()
	}
}
'''


def rss_kb(pid):
    try:
        with open(f'/proc/{pid}/status') as f:
            for line in f:
                if line.startswith('VmRSS:'):
                    return int(line.split()[1])
    except OSError:
        pass
    return 0


def make_cert(tmp):
    cert = os.path.join(tmp, 'cert.pem')
    key = os.path.join(tmp, 'key.pem')
    subprocess.run([
        'openssl', 'req', '-x509', '-newkey', 'ec', '-pkeyopt', 'ec_paramgen_curve:prime256v1',
        '-keyout', key, '-out', cert, '-days', '1', '-nodes', '-subj', '/CN=localhost',
        '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'
    ], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return cert, key


def run_one(srv_name, srv_cmd, srv_env, load_bin, cases, secs):
    proc = subprocess.Popen(['taskset', '-c', '0'] + srv_cmd, env=srv_env,
                            stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
    try:
        line = proc.stderr.readline().strip()
        if not line.startswith('listening on '):
            rest = proc.stderr.read()
            raise RuntimeError(f'{srv_name} failed to start: {line}\n{rest}')
        addr = line.split('listening on ', 1)[1].strip()
        results = {}
        load_env = dict(os.environ, GOMAXPROCS='8')
        for conns, streams in cases:
            r = subprocess.run(['taskset', '-c', '4-7,12-15', load_bin, addr, str(conns), str(streams), str(secs)],
                               capture_output=True, text=True, env=load_env)
            if r.returncode != 0:
                raise RuntimeError(f'load failed on {srv_name} {conns}x{streams}: {r.stderr}')
            parts = r.stdout.strip().split()
            d = {parts[i]: int(parts[i + 1]) for i in range(0, len(parts), 2)}
            d['rss_mb'] = round(rss_kb(proc.pid) / 1024.0, 1)
            results[(conns, streams)] = d
        return results
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=3)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()


def build_go_tools(tmp, want_srv):
    gomod_dir = os.path.join(tmp, 'gomod')
    os.makedirs(os.path.join(gomod_dir, 'load'), exist_ok=True)
    open(os.path.join(gomod_dir, 'load', 'main.go'), 'w').write(GO_LOAD_SRC)
    if want_srv:
        os.makedirs(os.path.join(gomod_dir, 'srv'), exist_ok=True)
        open(os.path.join(gomod_dir, 'srv', 'main.go'), 'w').write(GO_SRV_SRC)
    subprocess.run(['go', 'mod', 'init', 'h3bench'], cwd=gomod_dir, check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    subprocess.run(['go', 'get', 'github.com/quic-go/quic-go@latest'], cwd=gomod_dir, check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    subprocess.run(['go', 'mod', 'tidy'], cwd=gomod_dir, check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    load_bin = os.path.join(tmp, 'h3load')
    subprocess.run(['go', 'build', '-o', load_bin, './load'], cwd=gomod_dir, check=True)
    srv_bin = None
    if want_srv:
        srv_bin = os.path.join(tmp, 'srv-go')
        subprocess.run(['go', 'build', '-o', srv_bin, './srv'], cwd=gomod_dir, check=True)
    return load_bin, srv_bin


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--servers', default='lexell,go,rust')
    ap.add_argument('--cases', default='1x1,1x10,1x100,10x10')
    ap.add_argument('--seconds', type=int, default=5)
    ap.add_argument('--compiler', default=DEFAULT_LXLC)
    args = ap.parse_args()

    servers = [s.strip() for s in args.servers.split(',') if s.strip()]
    cases = []
    for c in args.cases.split(','):
        a, b = c.strip().split('x')
        cases.append((int(a), int(b)))

    if not shutil.which('go'):
        sys.exit('http3_bench.py requires go (for the neutral quic-go/http3 load client)')

    with tempfile.TemporaryDirectory(prefix='lxl_h3bench_') as tmp:
        cert, key = make_cert(tmp)
        env_lxl = dict(os.environ, LXL_LIB=os.path.join(LEXELL, 'lib'))

        lxl_bin = None
        if 'lexell' in servers:
            lxl_src = os.path.join(tmp, 'srv.lxl')
            lxl_bin = os.path.join(tmp, 'srv-lxl')
            open(lxl_src, 'w').write(LXL_SRV_SRC)
            subprocess.run([args.compiler, lxl_src, '--native', '-O', '-o', lxl_bin], check=True, env=env_lxl)

        go_load_bin, go_srv_bin = build_go_tools(tmp, 'go' in servers)

        cmds = {}
        if 'lexell' in servers:
            cmds['lexell'] = ([lxl_bin], dict(env_lxl))
        if 'go' in servers and go_srv_bin:
            cmds['go'] = ([go_srv_bin], dict(os.environ, GOMAXPROCS='1'))
        cargo = shutil.which('cargo')
        rust_dir = os.path.join(LEXELL, 'bench', 'http', 'rust')
        if 'rust' in servers and cargo and os.path.isdir(rust_dir):
            r = subprocess.run([cargo, 'build', '--release', '--offline'], cwd=rust_dir,
                               capture_output=True, text=True)
            if r.returncode != 0:
                r = subprocess.run([cargo, 'build', '--release'], cwd=rust_dir,
                                   capture_output=True, text=True)
            rust_bin = os.path.join(rust_dir, 'target', 'release', 'http_bench')
            if r.returncode == 0 and os.path.exists(rust_bin):
                cmds['rust'] = ([rust_bin, '--mode', 'h3'], dict(os.environ))
            else:
                print('rust build failed; skipping\n' + r.stderr, flush=True)

        print('\n=== HTTP/3 (QUIC v1 + TLS 1.3) ===', flush=True)
        all_res = {}
        for name in servers:
            if name not in cmds:
                print(f'skipping {name} (not installed)', flush=True)
                continue
            cmd, base_e = cmds[name]
            e = dict(base_e, H3_CERT=cert, H3_KEY=key)
            all_res[name] = run_one(name, cmd, e, go_load_bin, cases, args.seconds)
        for conns, streams in cases:
            row = f'{conns}x{streams:3d}:'
            for name in servers:
                if name in all_res:
                    d = all_res[name][(conns, streams)]
                    row += f'  {name}={d["rps"]:7d} rps (p50={d["p50"]:4d}us p99={d["p99"]:5d}us err={d["errors"]} rss={d["rss_mb"]}MB)'
            print(row, flush=True)


if __name__ == '__main__':
    main()
