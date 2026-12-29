import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import com.sun.net.httpserver.HttpsConfigurator;
import com.sun.net.httpserver.HttpsParameters;
import com.sun.net.httpserver.HttpsServer;

import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLParameters;
import javax.net.ssl.SSLSession;
import javax.net.ssl.TrustManagerFactory;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.lang.management.GarbageCollectorMXBean;
import java.lang.management.ManagementFactory;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.security.SecureRandom;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Semaphore;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;

public class App {
    private static final String HTTP_HOST = "127.0.0.1";
    private static final int HTTP_PORT = 8083;
    private static final int HTTPS_PORT = 8446;
    private static final String LEXDB_HOST = "127.0.0.1";
    private static final int LEXDB_PORT = 5432;

    private static final String KEYSTORE_PATH = "/etc/ssl/private/keystore.p12";
    private static final String TRUSTSTORE_PATH = "/etc/ssl/certs/truststore.p12";
    private static final char[] STORE_PASS = "lexell".toCharArray();

    private static final Object NPE_WITNESS = new Object();
    private static final AtomicLong healthCount = new AtomicLong(0);
    private static final AtomicLong npeCaughtCount = new AtomicLong(0);
    private static final AtomicLong npeOkCount = new AtomicLong(0);
    private static final AtomicLong gcReqCount = new AtomicLong(0);
    private static final AtomicLong dbSeq = new AtomicLong(0);
    private static final AtomicLong virtualReqCount = new AtomicLong(0);
    private static final AtomicLong nonVirtualReqCount = new AtomicLong(0);
    private static volatile byte[] gcRetainSink = new byte[1024];

    // Hot method targeted for C1/C2 compilation with implicit null check (SIGSEGV -> NullPointerException)
    private static int npeProbe(Object obj) {
        return obj.hashCode();
    }

    private static void warmUpJit() {
        long acc = 0;
        for (int i = 0; i < 30000; i++) {
            acc += npeProbe(NPE_WITNESS);
        }
        if (acc == 0) {
            System.out.println("[openjdk21_srv] warmup acc=0");
        }
    }

    private static long readCgroupMemMax() {
        try {
            String raw = Files.readString(Path.of("/sys/fs/cgroup/memory.max")).trim();
            if ("max".equals(raw)) {
                return -1L;
            }
            return Long.parseLong(raw);
        } catch (Exception e) {
            System.err.println("[openjdk21_srv] readCgroupMemMax error: " + e);
            return -2L;
        }
    }

    private static SSLContext buildServerSslContext() throws Exception {
        KeyStore ks = KeyStore.getInstance("PKCS12");
        try (FileInputStream fis = new FileInputStream(KEYSTORE_PATH)) {
            ks.load(fis, STORE_PASS);
        }
        KeyManagerFactory kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm());
        kmf.init(ks, STORE_PASS);

        SSLContext ctx = SSLContext.getInstance("TLSv1.3");
        ctx.init(kmf.getKeyManagers(), null, new SecureRandom());
        return ctx;
    }

    private static SSLContext buildClientSslContext() throws Exception {
        KeyStore ts = KeyStore.getInstance("PKCS12");
        try (FileInputStream fis = new FileInputStream(TRUSTSTORE_PATH)) {
            ts.load(fis, STORE_PASS);
        }
        TrustManagerFactory tmf = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
        tmf.init(ts);

        SSLContext ctx = SSLContext.getInstance("TLSv1.3");
        ctx.init(null, tmf.getTrustManagers(), new SecureRandom());
        return ctx;
    }

    private static void sendJson(HttpExchange ex, int status, String json) throws IOException {
        byte[] body = json.getBytes(StandardCharsets.UTF_8);
        ex.getResponseHeaders().set("Content-Type", "application/json");
        ex.sendResponseHeaders(status, body.length);
        try (OutputStream os = ex.getResponseBody()) {
            os.write(body);
        }
    }

    private static void recordThreadKind() {
        if (Thread.currentThread().isVirtual()) {
            virtualReqCount.incrementAndGet();
        } else {
            nonVirtualReqCount.incrementAndGet();
        }
    }

    private static String queryParam(String query, String key, String defVal) {
        if (query == null || query.isEmpty()) return defVal;
        for (String part : query.split("&")) {
            int eq = part.indexOf('=');
            if (eq > 0 && part.substring(0, eq).equals(key)) {
                return part.substring(eq + 1);
            }
        }
        return defVal;
    }

    // ---- Lightweight PostgreSQL pgwire v3 client ----
    private static class PgMsg {
        final byte type;
        final byte[] body;
        PgMsg(byte type, byte[] body) {
            this.type = type;
            this.body = body;
        }
    }

    private static PgMsg pgReadMsg(DataInputStream in) throws IOException {
        byte type = in.readByte();
        int len = in.readInt();
        if (len < 4 || len > 16 * 1024 * 1024) {
            throw new IOException("invalid pgwire msg len: " + len);
        }
        byte[] body = new byte[len - 4];
        if (body.length > 0) {
            in.readFully(body);
        }
        return new PgMsg(type, body);
    }

    private static void pgStartup(OutputStream out, DataInputStream in) throws IOException {
        byte[] params = "user\0postgres\0database\0lexdb\0\0".getBytes(StandardCharsets.US_ASCII);
        int totalLen = 4 + 4 + params.length;
        ByteBuffer buf = ByteBuffer.allocate(totalLen);
        buf.putInt(totalLen);
        buf.putInt(196608);
        buf.put(params);
        out.write(buf.array());
        out.flush();
        while (true) {
            PgMsg m = pgReadMsg(in);
            if (m.type == 'E') {
                throw new IOException("pg startup error: " + new String(m.body, StandardCharsets.UTF_8));
            }
            if (m.type == 'Z') {
                return;
            }
        }
    }

    private static List<List<String>> pgQuery(OutputStream out, DataInputStream in, String sql) throws IOException {
        byte[] sqlBytes = (sql + "\0").getBytes(StandardCharsets.UTF_8);
        int len = 4 + sqlBytes.length;
        ByteBuffer buf = ByteBuffer.allocate(1 + len);
        buf.put((byte) 'Q');
        buf.putInt(len);
        buf.put(sqlBytes);
        out.write(buf.array());
        out.flush();

        List<List<String>> rows = new ArrayList<>();
        while (true) {
            PgMsg m = pgReadMsg(in);
            if (m.type == 'D') {
                ByteBuffer bb = ByteBuffer.wrap(m.body);
                int ncols = bb.getShort() & 0xffff;
                List<String> row = new ArrayList<>(ncols);
                for (int c = 0; c < ncols; c++) {
                    int clen = bb.getInt();
                    if (clen < 0) {
                        row.add(null);
                    } else {
                        byte[] col = new byte[clen];
                        bb.get(col);
                        row.add(new String(col, StandardCharsets.UTF_8));
                    }
                }
                rows.add(row);
            } else if (m.type == 'E') {
                throw new IOException("pg query error on `" + sql + "`: " + new String(m.body, StandardCharsets.UTF_8));
            } else if (m.type == 'Z') {
                return rows;
            }
        }
    }

    private static void pgTerminate(OutputStream out) {
        try {
            out.write(new byte[]{'X', 0, 0, 0, 4});
            out.flush();
        } catch (IOException ignored) {
        }
    }

    private static void initDbSchema() throws Exception {
        Exception lastErr = null;
        for (int attempt = 0; attempt < 40; attempt++) {
            try (Socket sock = new Socket()) {
                sock.connect(new InetSocketAddress(LEXDB_HOST, LEXDB_PORT), 2000);
                sock.setSoTimeout(3000);
                OutputStream out = sock.getOutputStream();
                DataInputStream in = new DataInputStream(sock.getInputStream());
                pgStartup(out, in);
                pgQuery(out, in, "DROP TABLE IF EXISTS g66_items;");
                pgQuery(out, in, "CREATE TABLE g66_items (id INT, tag TEXT, val INT);");
                pgTerminate(out);
                return;
            } catch (Exception e) {
                lastErr = e;
                Thread.sleep(100);
            }
        }
        throw new IllegalStateException("Failed to initialize g66_items on lexdb", lastErr);
    }

    private static String[] executeDbRoundtrip(long seq) throws IOException {
        try (Socket sock = new Socket()) {
            sock.connect(new InetSocketAddress(LEXDB_HOST, LEXDB_PORT), 3000);
            sock.setSoTimeout(3000);
            OutputStream out = sock.getOutputStream();
            DataInputStream in = new DataInputStream(sock.getInputStream());
            pgStartup(out, in);
            pgQuery(out, in, "INSERT INTO g66_items VALUES (" + seq + ", 'java21', 10);");
            List<List<String>> rows = pgQuery(out, in, "SELECT COUNT(*), SUM(val) FROM g66_items;");
            pgTerminate(out);
            if (rows.isEmpty() || rows.get(0).size() < 2) {
                throw new IOException("empty SELECT result");
            }
            return new String[]{rows.get(0).get(0), rows.get(0).get(1)};
        }
    }

    private static long[] getGcTotals(StringBuilder beanNamesOut) {
        long count = 0;
        long timeMs = 0;
        List<GarbageCollectorMXBean> beans = ManagementFactory.getGarbageCollectorMXBeans();
        for (int i = 0; i < beans.size(); i++) {
            GarbageCollectorMXBean b = beans.get(i);
            long c = b.getCollectionCount();
            long t = b.getCollectionTime();
            if (c > 0) count += c;
            if (t > 0) timeMs += t;
            if (beanNamesOut != null) {
                if (i > 0) beanNamesOut.append(",");
                beanNamesOut.append("\"").append(b.getName()).append("\"");
            }
        }
        return new long[]{count, timeMs};
    }

    private static void registerRoutes(HttpServer srv, CountDownLatch shutdownLatch) {
        srv.createContext("/health", ex -> {
            recordThreadKind();
            long cnt = healthCount.incrementAndGet();
            StringBuilder beanNames = new StringBuilder();
            long[] gc = getGcTotals(beanNames);
            long cgMax = readCgroupMemMax();
            Runtime rt = Runtime.getRuntime();
            String json = String.format(
                    "{\"status\":\"ok\",\"java_version\":\"%s\",\"available_processors\":%d," +
                    "\"max_memory\":%d,\"total_memory\":%d,\"cgroup_memory_max\":%d," +
                    "\"is_virtual\":%s,\"gc_count\":%d,\"gc_time_ms\":%d," +
                    "\"gc_beans\":[%s],\"count\":%d}",
                    System.getProperty("java.version"),
                    rt.availableProcessors(),
                    rt.maxMemory(),
                    rt.totalMemory(),
                    cgMax,
                    Thread.currentThread().isVirtual(),
                    gc[0],
                    gc[1],
                    beanNames.toString(),
                    cnt
            );
            sendJson(ex, 200, json);
        });

        srv.createContext("/npe", ex -> {
            recordThreadKind();
            String xStr = queryParam(ex.getRequestURI().getRawQuery(), "x", "0");
            int x = "1".equals(xStr) ? 1 : 0;
            Object target = (x == 0) ? null : NPE_WITNESS;
            boolean caught = false;
            int hash = 0;
            try {
                hash = npeProbe(target);
                npeOkCount.incrementAndGet();
            } catch (NullPointerException npe) {
                caught = true;
                npeCaughtCount.incrementAndGet();
            }
            String json = String.format(
                    "{\"status\":\"ok\",\"x\":%d,\"caught_npe\":%s,\"hash\":%d,\"is_virtual\":%s,\"npe_caught_total\":%d}",
                    x, caught, hash, Thread.currentThread().isVirtual(), npeCaughtCount.get()
            );
            sendJson(ex, 200, json);
        });

        srv.createContext("/gc", ex -> {
            recordThreadKind();
            long seq = gcReqCount.incrementAndGet();
            // Multi-thread allocation churn to exercise G1GC regions and safepoints
            byte[][] churn = new byte[64][];
            for (int i = 0; i < churn.length; i++) {
                churn[i] = new byte[32768];
                churn[i][0] = (byte) (seq + i);
            }
            gcRetainSink = churn[0];
            if ((seq % 2) == 1) {
                System.gc();
            }
            StringBuilder beanNames = new StringBuilder();
            long[] gc = getGcTotals(beanNames);
            String json = String.format(
                    "{\"status\":\"ok\",\"seq\":%d,\"gc_count\":%d,\"gc_time_ms\":%d,\"gc_beans\":[%s],\"is_virtual\":%s}",
                    seq, gc[0], gc[1], beanNames.toString(), Thread.currentThread().isVirtual()
            );
            sendJson(ex, 200, json);
        });

        srv.createContext("/db", ex -> {
            recordThreadKind();
            long seq = dbSeq.incrementAndGet();
            try {
                String[] res = executeDbRoundtrip(seq);
                String json = String.format(
                        "{\"status\":\"ok\",\"seq\":%d,\"count\":\"%s\",\"sum\":\"%s\",\"is_virtual\":%s}",
                        seq, res[0], res[1], Thread.currentThread().isVirtual()
                );
                sendJson(ex, 200, json);
            } catch (Exception e) {
                sendJson(ex, 502, "{\"status\":\"err\",\"msg\":\"" + e.getMessage().replace("\"", "'") + "\"}");
            }
        });

        srv.createContext("/stats", ex -> {
            recordThreadKind();
            StringBuilder beanNames = new StringBuilder();
            long[] gc = getGcTotals(beanNames);
            Runtime rt = Runtime.getRuntime();
            String json = String.format(
                    "{\"status\":\"ok\",\"health_count\":%d,\"npe_caught\":%d,\"npe_ok\":%d," +
                    "\"gc_reqs\":%d,\"gc_count\":%d,\"db_ops\":%d,\"virtual_reqs\":%d,\"non_virtual_reqs\":%d," +
                    "\"available_processors\":%d,\"max_memory\":%d,\"cgroup_memory_max\":%d,\"gc_beans\":[%s]}",
                    healthCount.get(), npeCaughtCount.get(), npeOkCount.get(),
                    gcReqCount.get(), gc[0], dbSeq.get(),
                    virtualReqCount.get(), nonVirtualReqCount.get(),
                    rt.availableProcessors(), rt.maxMemory(), readCgroupMemMax(),
                    beanNames.toString()
            );
            sendJson(ex, 200, json);
        });

        srv.createContext("/shutdown", ex -> {
            recordThreadKind();
            sendJson(ex, 200, "{\"status\":\"shutting_down\"}");
            shutdownLatch.countDown();
        });
    }

    private static void runServer() throws Exception {
        warmUpJit();
        initDbSchema();

        SSLContext sslCtx = buildServerSslContext();
        CountDownLatch shutdownLatch = new CountDownLatch(1);
        ExecutorService vtExec = Executors.newVirtualThreadPerTaskExecutor();

        HttpServer httpServer = HttpServer.create(new InetSocketAddress(HTTP_HOST, HTTP_PORT), 128);
        registerRoutes(httpServer, shutdownLatch);
        httpServer.setExecutor(vtExec);

        HttpsServer httpsServer = HttpsServer.create(new InetSocketAddress(HTTP_HOST, HTTPS_PORT), 128);
        httpsServer.setHttpsConfigurator(new HttpsConfigurator(sslCtx) {
            @Override
            public void configure(HttpsParameters params) {
                SSLParameters sp = getSSLContext().getDefaultSSLParameters();
                sp.setProtocols(new String[]{"TLSv1.3"});
                params.setSSLParameters(sp);
            }
        });
        registerRoutes(httpsServer, shutdownLatch);
        httpsServer.setExecutor(vtExec);

        httpServer.start();
        httpsServer.start();

        Runtime rt = Runtime.getRuntime();
        // One write: the client prints to the same console, and printf writes piece by piece.
        System.out.println(String.format(
                "[openjdk21_srv] listening http=%s:%d https=%s:%d java=%s cpus=%d max_mem=%d cgroup_mem_max=%d",
                HTTP_HOST, HTTP_PORT, HTTP_HOST, HTTPS_PORT,
                System.getProperty("java.version"),
                rt.availableProcessors(), rt.maxMemory(), readCgroupMemMax())
        );

        shutdownLatch.await();
        Thread.sleep(50);
        httpServer.stop(0);
        httpsServer.stop(0);
        vtExec.close();
        System.out.println("[openjdk21_srv] clean shutdown");
    }

    // ---- Tiny JSON field extractors (no external deps) ----
    private static String extractJsonStr(String json, String key) {
        String pat = "\"" + key + "\":\"";
        int idx = json.indexOf(pat);
        if (idx < 0) return "";
        int start = idx + pat.length();
        int end = json.indexOf('"', start);
        return end > start ? json.substring(start, end) : "";
    }

    private static String extractJsonRaw(String json, String key) {
        String pat = "\"" + key + "\":";
        int idx = json.indexOf(pat);
        if (idx < 0) return "";
        int start = idx + pat.length();
        int end = start;
        while (end < json.length()) {
            char c = json.charAt(end);
            if (c == ',' || c == '}' || c == ']') break;
            end++;
        }
        return json.substring(start, end).trim();
    }

    private static void waitForServer(HttpClient client) throws Exception {
        HttpRequest reqHttp = HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + HTTP_PORT + "/health"))
                .timeout(Duration.ofSeconds(2)).GET().build();
        HttpRequest reqHttps = HttpRequest.newBuilder(URI.create("https://127.0.0.1:" + HTTPS_PORT + "/health"))
                .timeout(Duration.ofSeconds(2)).GET().build();
        for (int i = 0; i < 150; i++) {
            try {
                HttpResponse<String> r1 = client.send(reqHttp, HttpResponse.BodyHandlers.ofString());
                HttpResponse<String> r2 = client.send(reqHttps, HttpResponse.BodyHandlers.ofString());
                if (r1.statusCode() == 200 && r2.statusCode() == 200) {
                    return;
                }
            } catch (Exception e) {
                if (i == 0 || i == 20) {
                    System.err.println("[openjdk21_client] waitForServer attempt " + i + ": " + e);
                }
            }
            Thread.sleep(100);
        }
        throw new IllegalStateException("timeout waiting for openjdk21_srv HTTP + TLS 1.3");
    }

    private static void runClient() throws Exception {
        System.out.println("[openjdk21_client] building SSLContext...");
        SSLContext sslCtx = buildClientSslContext();
        SSLParameters sslParams = new SSLParameters();
        sslParams.setProtocols(new String[]{"TLSv1.3"});

        try (ExecutorService clientExec = Executors.newVirtualThreadPerTaskExecutor()) {
            System.out.println("[openjdk21_client] building HttpClient...");
            HttpClient client = HttpClient.newBuilder()
                    .version(HttpClient.Version.HTTP_1_1)
                    .sslContext(sslCtx)
                    .sslParameters(sslParams)
                    .connectTimeout(Duration.ofSeconds(3))
                    .executor(clientExec)
                    .build();

            System.out.println("[openjdk21_client] waiting for server...");
            waitForServer(client);
            System.out.println("[openjdk21_client] server ready, launching 1000 concurrent HTTP + TLS 1.3 requests...");

            final int TOTAL = 1000;
            // Distribution across 1000 requests (500 HTTP + 500 TLS 1.3):
            //   240 /npe?x=0 (120 HTTP + 120 HTTPS) + 20 /npe?x=1 (10 HTTP + 10 HTTPS)
            //   40  /gc      (20 HTTP + 20 HTTPS)
            //   60  /db      (30 HTTP + 30 HTTPS)
            //   640 /health  (320 HTTP + 320 HTTPS)
            // Total = 500 HTTP + 500 HTTPS TLS 1.3 = 1000 requests
            Semaphore sem = new Semaphore(16);
            AtomicInteger okCount = new AtomicInteger(0);
            AtomicInteger httpOk = new AtomicInteger(0);
            AtomicInteger httpsOk = new AtomicInteger(0);
            AtomicInteger npeCaughtOk = new AtomicInteger(0);
            AtomicInteger gcOk = new AtomicInteger(0);
            AtomicInteger dbOk = new AtomicInteger(0);
            List<String> errors = new ArrayList<>();

            List<Thread> vts = new ArrayList<>(TOTAL);
            for (int i = 0; i < TOTAL; i++) {
                final int idx = i;
                final boolean useTls = (idx % 2) == 1;
                final String path;
                final int kind;
                if (idx < 240) {
                    path = "/npe?x=0";
                    kind = 1;
                } else if (idx < 260) {
                    path = "/npe?x=1";
                    kind = 2;
                } else if (idx < 300) {
                    path = "/gc";
                    kind = 3;
                } else if (idx < 360) {
                    path = "/db";
                    kind = 4;
                } else {
                    path = "/health";
                    kind = 0;
                }

                Thread vt = Thread.ofVirtual().start(() -> {
                    boolean acquired = false;
                    try {
                        sem.acquire();
                        acquired = true;
                        String scheme = useTls ? "https" : "http";
                        int port = useTls ? HTTPS_PORT : HTTP_PORT;
                        HttpRequest req = HttpRequest.newBuilder(URI.create(scheme + "://localhost:" + port + path))
                                .timeout(Duration.ofSeconds(10))
                                .GET()
                                .build();
                        HttpResponse<String> resp = client.send(req, HttpResponse.BodyHandlers.ofString());
                        if (resp.statusCode() != 200) {
                            synchronized (errors) {
                                errors.add("req " + idx + " " + path + " status=" + resp.statusCode() + " body=" + resp.body());
                            }
                            return;
                        }
                        if (useTls) {
                            String proto = resp.sslSession().map(SSLSession::getProtocol).orElse("");
                            if (!"TLSv1.3".equals(proto)) {
                                synchronized (errors) {
                                    errors.add("req " + idx + " expected TLSv1.3, got " + proto);
                                }
                                return;
                            }
                        }
                        String body = resp.body();
                        if (!"true".equals(extractJsonRaw(body, "is_virtual"))) {
                            synchronized (errors) {
                                errors.add("req " + idx + " expected is_virtual=true, got " + body);
                            }
                            return;
                        }
                        if (kind == 1) {
                            if (!"true".equals(extractJsonRaw(body, "caught_npe"))) {
                                synchronized (errors) {
                                    errors.add("req " + idx + " expected caught_npe=true, got " + body);
                                }
                                return;
                            }
                            npeCaughtOk.incrementAndGet();
                        } else if (kind == 2) {
                            if (!"false".equals(extractJsonRaw(body, "caught_npe"))) {
                                synchronized (errors) {
                                    errors.add("req " + idx + " expected caught_npe=false, got " + body);
                                }
                                return;
                            }
                        } else if (kind == 3) {
                            long gcCnt = Long.parseLong(extractJsonRaw(body, "gc_count"));
                            if (gcCnt <= 0) {
                                synchronized (errors) {
                                    errors.add("req " + idx + " expected gc_count>0, got " + body);
                                }
                                return;
                            }
                            gcOk.incrementAndGet();
                        } else if (kind == 4) {
                            long cnt = Long.parseLong(extractJsonStr(body, "count"));
                            long sum = Long.parseLong(extractJsonStr(body, "sum"));
                            if (cnt <= 0 || sum != cnt * 10) {
                                synchronized (errors) {
                                    errors.add("req " + idx + " bad db count/sum: " + body);
                                }
                                return;
                            }
                            dbOk.incrementAndGet();
                        }

                        if (useTls) httpsOk.incrementAndGet();
                        else httpOk.incrementAndGet();
                        int done = okCount.incrementAndGet();
                        if (done % 250 == 0) {
                            System.out.printf("[openjdk21_client] progress ok=%d/%d%n", done, TOTAL);
                        }
                    } catch (Exception e) {
                        synchronized (errors) {
                            errors.add("req " + idx + " " + path + " tls=" + useTls + " exc=" + e);
                        }
                    } finally {
                        if (acquired) sem.release();
                    }
                });
                vts.add(vt);
            }

            for (Thread vt : vts) {
                vt.join();
            }

            if (!errors.isEmpty() || okCount.get() != TOTAL) {
                throw new IllegalStateException("Client failures ok=" + okCount.get() + "/" + TOTAL +
                        " errs=" + errors.subList(0, Math.min(5, errors.size())));
            }

            // Final deterministic /db check
            HttpRequest finalDbReq = HttpRequest.newBuilder(URI.create("https://localhost:" + HTTPS_PORT + "/db"))
                    .timeout(Duration.ofSeconds(5)).GET().build();
            HttpResponse<String> finalDbResp = client.send(finalDbReq, HttpResponse.BodyHandlers.ofString());
            if (finalDbResp.statusCode() != 200) {
                throw new IllegalStateException("final /db status=" + finalDbResp.statusCode());
            }
            String dbCount = extractJsonStr(finalDbResp.body(), "count");
            String dbSum = extractJsonStr(finalDbResp.body(), "sum");
            if (!"61".equals(dbCount) || !"610".equals(dbSum)) {
                throw new IllegalStateException("expected final db count=61 sum=610, got " + finalDbResp.body());
            }

            // Verify /stats and cgroup v2 heap sizing
            HttpRequest statsReq = HttpRequest.newBuilder(URI.create("https://localhost:" + HTTPS_PORT + "/stats"))
                    .timeout(Duration.ofSeconds(5)).GET().build();
            HttpResponse<String> statsResp = client.send(statsReq, HttpResponse.BodyHandlers.ofString());
            if (statsResp.statusCode() != 200) {
                throw new IllegalStateException("GET /stats status=" + statsResp.statusCode());
            }
            String stBody = statsResp.body();
            int cpus = Integer.parseInt(extractJsonRaw(stBody, "available_processors"));
            long maxMem = Long.parseLong(extractJsonRaw(stBody, "max_memory"));
            long cgMax = Long.parseLong(extractJsonRaw(stBody, "cgroup_memory_max"));
            long gcCount = Long.parseLong(extractJsonRaw(stBody, "gc_count"));
            long npeCaught = Long.parseLong(extractJsonRaw(stBody, "npe_caught"));
            long virtualReqs = Long.parseLong(extractJsonRaw(stBody, "virtual_reqs"));
            long nonVirtualReqs = Long.parseLong(extractJsonRaw(stBody, "non_virtual_reqs"));

            if (cpus < 4) {
                throw new IllegalStateException("expected availableProcessors >= 4, got " + cpus);
            }
            if (cgMax <= 0 || maxMem <= 0 || maxMem > cgMax) {
                throw new IllegalStateException("cgroup heap sizing violated: max_memory=" + maxMem + " cgroup_memory_max=" + cgMax);
            }
            if (gcCount <= 0 || !stBody.contains("G1")) {
                throw new IllegalStateException("expected G1GC collection count > 0, got " + stBody);
            }
            if (npeCaught < 240 || virtualReqs < 1000 || nonVirtualReqs != 0) {
                throw new IllegalStateException("unexpected stats: " + stBody);
            }

            // Graceful shutdown
            HttpRequest sdReq = HttpRequest.newBuilder(URI.create("https://localhost:" + HTTPS_PORT + "/shutdown"))
                    .timeout(Duration.ofSeconds(5))
                    .POST(HttpRequest.BodyPublishers.noBody())
                    .build();
            HttpResponse<String> sdResp = client.send(sdReq, HttpResponse.BodyHandlers.ofString());
            if (sdResp.statusCode() != 200) {
                throw new IllegalStateException("POST /shutdown status=" + sdResp.statusCode());
            }

            System.out.printf(
                    "[openjdk21_client] GATE66_JAVA21_CLIENT_PASS total=%d ok=%d http=%d https_tls13=%d " +
                    "npe_caught=%d gc_count=%d db_ops=61 db_final=%s/%s cpus=%d max_mem=%d cgroup_mem_max=%d virtual_reqs=%d%n",
                    TOTAL, okCount.get(), httpOk.get(), httpsOk.get(),
                    npeCaught, gcCount, dbCount, dbSum, cpus, maxMem, cgMax, virtualReqs
            );
        }
    }

    public static void main(String[] args) throws Exception {
        for (String a : args) {
            if ("--client".equals(a)) {
                runClient();
                return;
            }
        }
        runServer();
    }
}
