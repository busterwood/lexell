#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "openssl"
require "socket"
require "thread"

$stdout.sync = true
$stderr.sync = true

HTTP_HOST = "127.0.0.1"
HTTP_PORT = 8081
HTTPS_HOST = "127.0.0.1"
HTTPS_PORT = 8444

CA_BUNDLE_PATH = ENV.fetch("SSL_CERT_FILE", "/etc/ssl/certs/ca-certificates.crt")
SERVER_CERT_PATH = ENV.fetch("RUBY_SERVER_CERT", "/etc/ssl/certs/server.crt")
SERVER_KEY_PATH = ENV.fetch("RUBY_SERVER_KEY", "/etc/ssl/private/server.key")
FLOCK_FILE_PATH = ENV.fetch("RUBY_FLOCK_FILE", "/mnt/data/flock_counter.txt")
SERVER_WORKERS = Integer(ENV.fetch("RUBY_WORKERS", "8"))
CLIENT_CONCURRENCY = Integer(ENV.fetch("RUBY_CLIENT_CONCURRENCY", "10"))

def current_tid
  if Thread.current.respond_to?(:native_thread_id)
    Thread.current.native_thread_id || Thread.current.object_id
  else
    Thread.current.object_id
  end
end

# Hot compute methods exercised repeatedly to trigger YJIT compilation & native execution.
def hot_mix(x, y)
  ((x * 1_103_515_245 + 12_345) ^ (y << 3)) & 0x7fff_ffff
end

def hot_compute(iterations, seed)
  acc = seed & 0x7fff_ffff
  i = 0
  while i < iterations
    acc = hot_mix(acc, i)
    i += 1
  end
  acc
end

class ServerState
  def initialize
    @lock = Mutex.new
    @req_count = 0
    @tids = {}
    @running = true
    @shutdown_r, @shutdown_w = IO.pipe
  end

  attr_reader :shutdown_r

  def running?
    @lock.synchronize { @running }
  end

  def request_shutdown
    @lock.synchronize do
      return unless @running

      @running = false
      begin
        @shutdown_w.write_nonblock("x")
      rescue StandardError
        nil
      end
    end
  end

  def record_hit
    tid = current_tid
    @lock.synchronize do
      @req_count += 1
      @tids[tid] = true
      [@req_count, tid]
    end
  end

  def distinct_tid_count
    @lock.synchronize { @tids.size }
  end
end

def read_http_request(io)
  req_line = io.gets("\n")
  return nil if req_line.nil?

  req_line = req_line.strip
  parts = req_line.split(" ", 3)
  return nil if parts.length < 2

  method = parts[0]
  raw_target = parts[1]
  path, query = raw_target.split("?", 2)

  content_length = 0
  while (line = io.gets("\n"))
    line = line.chomp
    break if line.empty?

    if (idx = line.index(":"))
      k = line[0...idx].strip.downcase
      v = line[(idx + 1)..].strip
      content_length = v.to_i if k == "content-length"
    end
  end

  body = content_length > 0 ? io.read(content_length).to_s : +""
  [method, path, query.to_s, body]
end

def write_http_response(io, status_code, status_text, payload_hash)
  body = JSON.generate(payload_hash)
  resp = +"HTTP/1.1 #{status_code} #{status_text}\r\n"
  resp << "Content-Type: application/json\r\n"
  resp << "Content-Length: #{body.bytesize}\r\n"
  resp << "Connection: close\r\n"
  resp << "\r\n"
  resp << body
  io.write(resp)
  io.flush
end

def parse_query(query)
  out = {}
  return out if query.empty?

  query.split("&").each do |pair|
    k, v = pair.split("=", 2)
    out[k] = v unless k.nil?
  end
  out
end

def flock_counter_op(increment:)
  File.open(FLOCK_FILE_PATH, File::RDWR | File::CREAT, 0o644) do |f|
    f.flock(File::LOCK_EX)
    begin
      content = f.read.to_s.strip
      cur = content.empty? ? 0 : Integer(content)
      if increment
        nxt = cur + 1
        f.rewind
        f.truncate(0)
        f.write("#{nxt}\n")
        f.flush
        cur = nxt
      end
      cur
    ensure
      f.flock(File::LOCK_UN)
    end
  end
end

def handle_connection(sock, is_tls, state)
  io = sock
  begin
    sock.accept if is_tls
    req = read_http_request(io)
    return if req.nil?

    method, path, query, _body = req
    case [method, path]
    when ["GET", "/health"]
      cnt, tid = state.record_hit
      write_http_response(io, 200, "OK", {
        "status" => "ok",
        "tid" => tid,
        "yjit" => RubyVM::YJIT.enabled?,
        "count" => cnt,
      })
    when ["GET", "/compute"]
      q = parse_query(query)
      iters = Integer(q.fetch("n", "200"))
      seed = Integer(q.fetch("seed", "42"))
      res = hot_compute(iters, seed)
      write_http_response(io, 200, "OK", {
        "status" => "ok",
        "result" => res,
        "yjit" => RubyVM::YJIT.enabled?,
      })
    when ["POST", "/flock"]
      val = flock_counter_op(increment: true)
      write_http_response(io, 200, "OK", {
        "status" => "ok",
        "counter" => val,
      })
    when ["GET", "/flock"]
      val = flock_counter_op(increment: false)
      write_http_response(io, 200, "OK", {
        "status" => "ok",
        "counter" => val,
      })
    when ["GET", "/yjit"]
      st = RubyVM::YJIT.runtime_stats
      write_http_response(io, 200, "OK", {
        "enabled" => RubyVM::YJIT.enabled?,
        "compiled_iseq_count" => st[:compiled_iseq_count] || 0,
        "compiled_block_count" => st[:compiled_block_count] || 0,
        "inline_code_size" => st[:inline_code_size] || 0,
        "outlined_code_size" => st[:outlined_code_size] || 0,
        "yjit_insns_count" => st[:yjit_insns_count] || 0,
        "vm_insns_count" => st[:vm_insns_count] || 0,
        "live_page_count" => st[:live_page_count] || 0,
        "ratio_in_yjit" => st[:ratio_in_yjit] || 0.0,
        "distinct_tids" => state.distinct_tid_count,
      })
    when ["POST", "/shutdown"]
      write_http_response(io, 200, "OK", { "status" => "shutting_down" })
      state.request_shutdown
    else
      write_http_response(io, 404, "Not Found", { "error" => "not_found", "path" => path })
    end
  rescue StandardError => e
    begin
      write_http_response(io, 500, "Internal Server Error", { "error" => e.message })
    rescue StandardError
      nil
    end
  ensure
    begin
      io.close unless io.closed?
    rescue StandardError
      nil
    end
  end
end

def run_server
  raise "YJIT is not enabled!" unless RubyVM::YJIT.enabled?

  File.delete(FLOCK_FILE_PATH) if File.exist?(FLOCK_FILE_PATH)

  ssl_ctx = OpenSSL::SSL::SSLContext.new
  ssl_ctx.min_version = :TLS1_3
  ssl_ctx.cert = OpenSSL::X509::Certificate.new(File.read(SERVER_CERT_PATH))
  ssl_ctx.key = OpenSSL::PKey.read(File.read(SERVER_KEY_PATH))

  http_srv = TCPServer.new(HTTP_HOST, HTTP_PORT)
  https_tcp = TCPServer.new(HTTPS_HOST, HTTPS_PORT)
  https_srv = OpenSSL::SSL::SSLServer.new(https_tcp, ssl_ctx)
  https_srv.start_immediately = false

  state = ServerState.new
  queue = Queue.new

  workers = Array.new(SERVER_WORKERS) do
    Thread.new do
      while (item = queue.pop)
        sock, is_tls = item
        handle_connection(sock, is_tls, state)
      end
    end
  end

  puts "[ruby_yjit_srv] listening http=#{HTTP_HOST}:#{HTTP_PORT} https=#{HTTPS_HOST}:#{HTTPS_PORT} yjit=#{RubyVM::YJIT.enabled?} workers=#{SERVER_WORKERS}"

  accept_loop = lambda do |srv, is_tls|
    sel_io = srv.respond_to?(:to_io) ? srv.to_io : srv
    while state.running?
      ready = IO.select([sel_io, state.shutdown_r], nil, nil, 0.25)
      next if ready.nil?
      break unless state.running?

      if ready[0].include?(sel_io)
        begin
          client = srv.accept
          queue.push([client, is_tls])
        rescue IOError, Errno::EBADF, Errno::EAGAIN, Errno::EWOULDBLOCK
          next
        end
      end
    end
  end

  t_http = Thread.new { accept_loop.call(http_srv, false) }
  t_https = Thread.new { accept_loop.call(https_srv, true) }

  t_http.join
  t_https.join

  SERVER_WORKERS.times { queue.push(nil) }
  workers.each(&:join)

  http_srv.close unless http_srv.closed?
  https_srv.close unless https_srv.closed?
  puts "[ruby_yjit_srv] clean shutdown"
end

def send_request(method, path, use_tls:, tls_ctx: nil)
  port = use_tls ? HTTPS_PORT : HTTP_PORT
  host = use_tls ? HTTPS_HOST : HTTP_HOST
  tcp = TCPSocket.new(host, port)
  io = tcp
  ssl_ver = nil
  if use_tls
    ssl = OpenSSL::SSL::SSLSocket.new(tcp, tls_ctx)
    ssl.sync_close = true
    ssl.hostname = "localhost"
    ssl.connect
    ssl.post_connection_check("localhost")
    ssl_ver = ssl.ssl_version
    raise "expected TLSv1.3, got #{ssl_ver.inspect}" unless ssl_ver == "TLSv1.3"

    io = ssl
  end

  req = +"#{method} #{path} HTTP/1.1\r\n"
  req << "Host: localhost:#{port}\r\n"
  req << "Content-Length: 0\r\n"
  req << "Connection: close\r\n"
  req << "\r\n"
  io.write(req)
  io.flush

  status_line = io.gets("\n")
  raise "empty HTTP response for #{method} #{path}" if status_line.nil?

  status = status_line.split(" ", 3)[1].to_i
  content_length = nil
  while (line = io.gets("\n"))
    line = line.chomp
    break if line.empty?

    if (idx = line.index(":"))
      k = line[0...idx].strip.downcase
      v = line[(idx + 1)..].strip
      content_length = v.to_i if k == "content-length"
    end
  end
  body = content_length ? io.read(content_length).to_s : io.read.to_s
  [status, JSON.parse(body), ssl_ver]
ensure
  begin
    io.close if io && !io.closed?
  rescue StandardError
    nil
  end
end

def wait_for_servers(tls_ctx)
  deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 15.0
  last_err = nil
  loop do
    begin
      st_http, _b1, _v1 = send_request("GET", "/health", use_tls: false)
      st_https, _b2, v2 = send_request("GET", "/health", use_tls: true, tls_ctx: tls_ctx)
      return if st_http == 200 && st_https == 200 && v2 == "TLSv1.3"

      last_err = "unexpected status http=#{st_http} https=#{st_https} ver=#{v2}"
    rescue StandardError => e
      last_err = "#{e.class}: #{e.message}"
    end
    if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
      raise "Timeout waiting for ruby_yjit_srv on #{HTTP_PORT}/#{HTTPS_PORT}: last_err=#{last_err}"
    end

    sleep 0.05
  end
end

def run_client
  raise "Client YJIT is not enabled!" unless RubyVM::YJIT.enabled?

  tls_ctx = OpenSSL::SSL::SSLContext.new
  tls_ctx.min_version = :TLS1_3
  tls_ctx.verify_mode = OpenSSL::SSL::VERIFY_PEER
  tls_ctx.ca_file = CA_BUNDLE_PATH

  wait_for_servers(tls_ctx)

  req_env = ENV["RUBY_BENCH_REQS"].to_i
  total_reqs = (req_env >= 4 && (req_env % 4) == 0) ? req_env : 200
  half_reqs = total_reqs / 2
  flock_exp = total_reqs / 4

  # total_reqs concurrent requests: half HTTP + half TLS 1.3 HTTPS
  # Mix: 50% /health, 25% /compute, 25% POST /flock
  jobs = Queue.new
  total_reqs.times do |i|
    use_tls = (i % 2) == 1
    kind = i % 4
    case kind
    when 0, 1
      jobs.push([i, :health, use_tls])
    when 2
      jobs.push([i, :compute, use_tls])
    when 3
      jobs.push([i, :flock, use_tls])
    end
  end
  CLIENT_CONCURRENCY.times { jobs.push(nil) }

  ok_lock = Mutex.new
  ok_count = 0
  http_ok = 0
  https_ok = 0
  errors = []

  threads = Array.new(CLIENT_CONCURRENCY) do
    Thread.new do
      while (job = jobs.pop)
        i, op, use_tls = job
        begin
          case op
          when :health
            st, data, _ver = send_request("GET", "/health", use_tls: use_tls, tls_ctx: tls_ctx)
            raise "health bad status=#{st}" unless st == 200 && data["status"] == "ok" && data["yjit"] == true
          when :compute
            seed = 100 + i
            iters = 200
            exp = hot_compute(iters, seed)
            st, data, _ver = send_request("GET", "/compute?n=#{iters}&seed=#{seed}", use_tls: use_tls, tls_ctx: tls_ctx)
            raise "compute mismatch status=#{st} got=#{data['result']} exp=#{exp}" unless st == 200 && data["result"] == exp
          when :flock
            st, data, _ver = send_request("POST", "/flock", use_tls: use_tls, tls_ctx: tls_ctx)
            raise "flock bad status=#{st} counter=#{data['counter'].inspect}" unless st == 200 && data["counter"].is_a?(Integer) && data["counter"] >= 1
          end

          ok_lock.synchronize do
            ok_count += 1
            if use_tls
              https_ok += 1
            else
              http_ok += 1
            end
          end
        rescue StandardError => e
          ok_lock.synchronize { errors << "req #{i} (#{op}, tls=#{use_tls}): #{e.class}: #{e.message}" }
        end
      end
    end
  end

  threads.each(&:join)

  raise "Load test errors (ok=#{ok_count}/#{total_reqs}): #{errors.first(5).join('; ')}" unless errors.empty? && ok_count == total_reqs && http_ok == half_reqs && https_ok == half_reqs

  # Verify exact flock counter == flock_exp
  st_fl, fl_data, _ = send_request("GET", "/flock", use_tls: true, tls_ctx: tls_ctx)
  raise "GET /flock failed status=#{st_fl} data=#{fl_data.inspect}" unless st_fl == 200 && fl_data["counter"] == flock_exp

  # Verify YJIT stats on server
  st_yj, yj, _ = send_request("GET", "/yjit", use_tls: true, tls_ctx: tls_ctx)
  raise "GET /yjit failed status=#{st_yj}" unless st_yj == 200
  raise "Server YJIT not enabled: #{yj.inspect}" unless yj["enabled"] == true
  raise "Server compiled_iseq_count == 0: #{yj.inspect}" unless yj["compiled_iseq_count"].to_i > 0
  raise "Server compiled_block_count == 0: #{yj.inspect}" unless yj["compiled_block_count"].to_i > 0
  raise "Server inline_code_size == 0: #{yj.inspect}" unless yj["inline_code_size"].to_i > 0
  raise "Server yjit_insns_count == 0: #{yj.inspect}" unless yj["yjit_insns_count"].to_i > 0

  # Trigger clean server shutdown
  st_sd, _, _ = send_request("POST", "/shutdown", use_tls: true, tls_ctx: tls_ctx)
  raise "POST /shutdown failed status=#{st_sd}" unless st_sd == 200

  puts(
    "[ruby_yjit_client] GATE65A_RUBY_CLIENT_PASS total=#{total_reqs} ok=#{ok_count} http=#{http_ok} https_tls13=#{https_ok} " \
    "flock=#{fl_data['counter']} yjit_enabled=#{yj['enabled']} compiled_iseq=#{yj['compiled_iseq_count']} " \
    "compiled_block=#{yj['compiled_block_count']} inline_code_size=#{yj['inline_code_size']} " \
    "yjit_insns=#{yj['yjit_insns_count']} distinct_tids=#{yj['distinct_tids']}"
  )
end

if ARGV.include?("--client")
  run_client
else
  run_server
end
