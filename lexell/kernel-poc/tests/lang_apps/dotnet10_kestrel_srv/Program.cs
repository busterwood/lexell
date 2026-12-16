using System.Net;
using System.Net.Security;
using System.Runtime;
using System.Runtime.InteropServices;
using System.Security.Authentication;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using System.Text.Json;
using Microsoft.AspNetCore.Server.Kestrel.Core;

internal static class Program
{
    [DllImport("libc", EntryPoint = "sched_getcpu")]
    private static extern int SchedGetCpu();

    private static int GetCurrentCpu()
    {
        try
        {
            return SchedGetCpu();
        }
        catch
        {
            return -1;
        }
    }

    private static long ComputeHotLoop(int n)
    {
        int iters = Math.Clamp(n, 1, 200_000);
        long acc = 0x123456789ABCDEF0L;
        for (int i = 1; i <= iters; i++)
        {
            acc = unchecked((acc * 6364136223846793005L) + (i * 1442695040888963407L));
            acc ^= (acc >> 17) ^ (acc << 7);
        }
        return acc;
    }

    public static async Task<int> Main(string[] args)
    {
        bool clientMode = args.Any(a => a == "--client");
        if (clientMode)
        {
            return await RunClientAsync();
        }
        return await RunServerAsync(args);
    }

    private static async Task<int> RunServerAsync(string[] args)
    {
        string certPath = Environment.GetEnvironmentVariable("DOTNET_TLS_CERT") ?? "/etc/ssl/certs/server.crt";
        string keyPath = Environment.GetEnvironmentVariable("DOTNET_TLS_KEY") ?? "/etc/ssl/private/server.key";
        string dataDir = Environment.GetEnvironmentVariable("DOTNET_DATA_DIR") ?? "/mnt/data";
        Directory.CreateDirectory(dataDir);

        X509Certificate2 rawCert = X509Certificate2.CreateFromPemFile(certPath, keyPath);
        X509Certificate2 serverCert = X509CertificateLoader.LoadPkcs12(rawCert.Export(X509ContentType.Pkcs12), null);
        rawCert.Dispose();

        var builder = WebApplication.CreateBuilder(args);
        builder.Logging.ClearProviders();
        builder.Logging.SetMinimumLevel(LogLevel.Warning);

        builder.WebHost.ConfigureKestrel(options =>
        {
            options.Listen(IPAddress.Loopback, 8084, listenOptions =>
            {
                listenOptions.Protocols = HttpProtocols.Http1;
            });
            options.Listen(IPAddress.Loopback, 8447, listenOptions =>
            {
                listenOptions.Protocols = HttpProtocols.Http1;
                listenOptions.UseHttps(httpsOptions =>
                {
                    httpsOptions.ServerCertificate = serverCert;
                    httpsOptions.SslProtocols = SslProtocols.Tls13;
                });
            });
        });

        var app = builder.Build();
        var lifetime = app.Lifetime;

        app.MapGet("/health", () =>
        {
            return Results.Json(new
            {
                ok = true,
                runtime = RuntimeInformation.FrameworkDescription,
                is_server_gc = GCSettings.IsServerGC,
                cpus = Environment.ProcessorCount,
                gc0 = GC.CollectionCount(0),
                gc1 = GC.CollectionCount(1),
                gc2 = GC.CollectionCount(2),
                pid = Environment.ProcessId,
            });
        });

        app.MapGet("/compute", (HttpContext ctx) =>
        {
            int n = 4000;
            if (ctx.Request.Query.TryGetValue("n", out var nVal) && int.TryParse(nVal, out int parsed))
            {
                n = parsed;
            }
            long result = ComputeHotLoop(n);
            return Results.Json(new
            {
                result,
                thread_id = Environment.CurrentManagedThreadId,
                cpu = GetCurrentCpu(),
            });
        });

        app.MapPost("/ext4", async (HttpContext ctx) =>
        {
            string id = ctx.Request.Query.TryGetValue("id", out var idVal) ? idVal.ToString() : "0";
            foreach (char c in id)
            {
                if (!char.IsLetterOrDigit(c) && c != '_' && c != '-')
                {
                    return Results.BadRequest(new { ok = false, error = "invalid id" });
                }
            }
            string filePath = Path.Combine(dataDir, $"dotnet_{id}.txt");
            string payload = $"dotnet10_ext4_id={id};pid={Environment.ProcessId};tid={Environment.CurrentManagedThreadId};ok=1\n";
            await File.WriteAllTextAsync(filePath, payload, Encoding.UTF8);
            string readBack = await File.ReadAllTextAsync(filePath, Encoding.UTF8);
            bool matched = string.Equals(payload, readBack, StringComparison.Ordinal);
            if (!matched)
            {
                return Results.StatusCode(500);
            }
            return Results.Json(new
            {
                ok = true,
                id,
                bytes = Encoding.UTF8.GetByteCount(readBack),
            });
        });

        app.MapPost("/gc", () =>
        {
            const int chunks = 32;
            const int chunkSize = 384 * 1024; // ~12 MiB churn
            var churn = new byte[chunks][];
            long checksum = 0;
            for (int i = 0; i < chunks; i++)
            {
                var buf = new byte[chunkSize];
                buf[0] = (byte)(i + 1);
                buf[chunkSize - 1] = (byte)(i ^ 0x5A);
                checksum += buf[0] + buf[chunkSize - 1];
                churn[i] = buf;
            }
            GC.KeepAlive(churn);
            churn = null;

            GC.Collect(2, GCCollectionMode.Forced, blocking: true, compacting: true);
            GC.WaitForPendingFinalizers();
            GC.Collect(2, GCCollectionMode.Forced, blocking: true, compacting: true);

            return Results.Json(new
            {
                is_server_gc = GCSettings.IsServerGC,
                gen0 = GC.CollectionCount(0),
                gen1 = GC.CollectionCount(1),
                gen2 = GC.CollectionCount(2),
                total_memory = GC.GetTotalMemory(forceFullCollection: false),
                checksum,
            });
        });

        app.MapPost("/shutdown", () =>
        {
            _ = Task.Run(async () =>
            {
                await Task.Delay(50);
                lifetime.StopApplication();
            });
            return Results.Json(new { ok = true, shutting_down = true });
        });

        lifetime.ApplicationStarted.Register(() =>
        {
            Console.WriteLine(
                $"[dotnet10_srv] listening http=127.0.0.1:8084 https=127.0.0.1:8447 " +
                $"runtime={RuntimeInformation.FrameworkDescription} " +
                $"server_gc={(GCSettings.IsServerGC ? "true" : "false")} " +
                $"cpus={Environment.ProcessorCount}");
            Console.Out.Flush();
        });

        await app.RunAsync();
        serverCert.Dispose();
        Console.WriteLine("[dotnet10_srv] clean shutdown");
        Console.Out.Flush();
        return 0;
    }

    private static async Task<int> RunClientAsync()
    {
        string caCertPath = Environment.GetEnvironmentVariable("SSL_CERT_FILE") ?? "/etc/ssl/certs/ca-certificates.crt";
        using var httpHandler = new SocketsHttpHandler
        {
            MaxConnectionsPerServer = 32,
            PooledConnectionLifetime = TimeSpan.FromMinutes(2),
        };
        using var httpClient = new HttpClient(httpHandler)
        {
            Timeout = TimeSpan.FromSeconds(30),
        };

        var customRoots = new X509Certificate2Collection();
        if (File.Exists(caCertPath))
        {
            customRoots.ImportFromPemFile(caCertPath);
        }
        else
        {
            Console.Error.WriteLine($"[dotnet10_client] missing CA bundle at {caCertPath}");
            return 2;
        }

        using var httpsHandler = new SocketsHttpHandler
        {
            MaxConnectionsPerServer = 32,
            PooledConnectionLifetime = TimeSpan.FromMinutes(2),
            SslOptions = new SslClientAuthenticationOptions
            {
                EnabledSslProtocols = SslProtocols.Tls13,
                RemoteCertificateValidationCallback = (_, cert, _, sslErrors) =>
                {
                    if (sslErrors == SslPolicyErrors.None)
                    {
                        return true;
                    }
                    if (cert is null)
                    {
                        return false;
                    }
                    using var x509 = cert as X509Certificate2 ?? new X509Certificate2(cert);
                    using var chain = new X509Chain();
                    chain.ChainPolicy.RevocationMode = X509RevocationMode.NoCheck;
                    chain.ChainPolicy.TrustMode = X509ChainTrustMode.CustomRootTrust;
                    chain.ChainPolicy.CustomTrustStore.AddRange(customRoots);
                    return chain.Build(x509);
                },
            },
        };
        using var httpsClient = new HttpClient(httpsHandler)
        {
            Timeout = TimeSpan.FromSeconds(30),
        };

        // 1. Wait for /health
        bool isServerGc = false;
        int cpus = 0;
        string runtime = "";
        bool ready = false;
        for (int attempt = 0; attempt < 150; attempt++)
        {
            try
            {
                using var resp = await httpClient.GetAsync("http://127.0.0.1:8084/health");
                if (resp.IsSuccessStatusCode)
                {
                    string body = await resp.Content.ReadAsStringAsync();
                    using var doc = JsonDocument.Parse(body);
                    var root = doc.RootElement;
                    if (root.GetProperty("ok").GetBoolean())
                    {
                        isServerGc = root.GetProperty("is_server_gc").GetBoolean();
                        cpus = root.GetProperty("cpus").GetInt32();
                        runtime = root.GetProperty("runtime").GetString() ?? "";
                        ready = true;
                        break;
                    }
                }
            }
            catch
            {
                // Server still starting
            }
            await Task.Delay(100);
        }

        if (!ready)
        {
            Console.Error.WriteLine("[dotnet10_client] timeout waiting for http://127.0.0.1:8084/health");
            return 3;
        }
        if (!isServerGc)
        {
            Console.Error.WriteLine("[dotnet10_client] expected is_server_gc=true on server");
            return 4;
        }
        if (cpus < 4)
        {
            Console.Error.WriteLine($"[dotnet10_client] expected cpus>=4, got {cpus}");
            return 5;
        }
        Console.WriteLine($"[dotnet10_client] health ok runtime={runtime} server_gc={isServerGc} cpus={cpus}");
        Console.Out.Flush();

        // 2. Run 1,000 concurrent requests (500 HTTP + 500 HTTPS TLS 1.3)
        const int httpTotal = 500;
        const int httpsTotal = 500;
        int httpOk = 0;
        int httpsOk = 0;
        int errors = 0;
        using var sem = new SemaphoreSlim(24);
        var tasks = new List<Task>(httpTotal + httpsTotal);

        for (int i = 0; i < httpTotal; i++)
        {
            int idx = i;
            tasks.Add(Task.Run(async () =>
            {
                await sem.WaitAsync();
                try
                {
                    int n = 3000 + (idx % 500);
                    using var resp = await httpClient.GetAsync($"http://127.0.0.1:8084/compute?n={n}");
                    resp.EnsureSuccessStatusCode();
                    string body = await resp.Content.ReadAsStringAsync();
                    using var doc = JsonDocument.Parse(body);
                    long expected = ComputeHotLoop(n);
                    long got = doc.RootElement.GetProperty("result").GetInt64();
                    if (got != expected)
                    {
                        throw new InvalidOperationException($"HTTP compute mismatch n={n}: got={got} expected={expected}");
                    }
                    Interlocked.Increment(ref httpOk);
                }
                catch (Exception ex)
                {
                    int errNum = Interlocked.Increment(ref errors);
                    if (errNum <= 5)
                    {
                        Console.Error.WriteLine($"[dotnet10_client] HTTP req {idx} failed: {ex.GetType().Name}: {ex.Message}");
                    }
                }
                finally
                {
                    sem.Release();
                }
            }));
        }

        for (int i = 0; i < httpsTotal; i++)
        {
            int idx = i;
            tasks.Add(Task.Run(async () =>
            {
                await sem.WaitAsync();
                try
                {
                    int n = 3500 + (idx % 500);
                    using var resp = await httpsClient.GetAsync($"https://127.0.0.1:8447/compute?n={n}");
                    resp.EnsureSuccessStatusCode();
                    string body = await resp.Content.ReadAsStringAsync();
                    using var doc = JsonDocument.Parse(body);
                    long expected = ComputeHotLoop(n);
                    long got = doc.RootElement.GetProperty("result").GetInt64();
                    if (got != expected)
                    {
                        throw new InvalidOperationException($"HTTPS compute mismatch n={n}: got={got} expected={expected}");
                    }
                    Interlocked.Increment(ref httpsOk);
                }
                catch (Exception ex)
                {
                    int errNum = Interlocked.Increment(ref errors);
                    if (errNum <= 5)
                    {
                        Console.Error.WriteLine($"[dotnet10_client] HTTPS req {idx} failed: {ex.GetType().Name}: {ex.Message}");
                    }
                }
                finally
                {
                    sem.Release();
                }
            }));
        }

        await Task.WhenAll(tasks);

        if (httpOk != httpTotal || httpsOk != httpsTotal || errors != 0)
        {
            Console.Error.WriteLine($"[dotnet10_client] compute phase failed: http={httpOk}/{httpTotal} https={httpsOk}/{httpsTotal} errors={errors}");
            return 6;
        }

        // 3. 50 async /ext4 ops
        const int ext4Total = 50;
        int ext4Ok = 0;
        var ext4Tasks = new List<Task>(ext4Total);
        for (int i = 0; i < ext4Total; i++)
        {
            int idx = i;
            ext4Tasks.Add(Task.Run(async () =>
            {
                await sem.WaitAsync();
                try
                {
                    using var resp = await httpClient.PostAsync($"http://127.0.0.1:8084/ext4?id={idx}", null);
                    resp.EnsureSuccessStatusCode();
                    string body = await resp.Content.ReadAsStringAsync();
                    using var doc = JsonDocument.Parse(body);
                    if (!doc.RootElement.GetProperty("ok").GetBoolean())
                    {
                        throw new InvalidOperationException($"ext4 op {idx} returned ok=false");
                    }
                    Interlocked.Increment(ref ext4Ok);
                }
                catch (Exception ex)
                {
                    int errNum = Interlocked.Increment(ref errors);
                    if (errNum <= 5)
                    {
                        Console.Error.WriteLine($"[dotnet10_client] ext4 op {idx} failed: {ex.GetType().Name}: {ex.Message}");
                    }
                }
                finally
                {
                    sem.Release();
                }
            }));
        }
        await Task.WhenAll(ext4Tasks);
        if (ext4Ok != ext4Total || errors != 0)
        {
            Console.Error.WriteLine($"[dotnet10_client] ext4 phase failed: ok={ext4Ok}/{ext4Total} errors={errors}");
            return 7;
        }

        // 4. POST /gc
        int gen2 = 0;
        bool gcServerFlag = false;
        using (var gcResp = await httpClient.PostAsync("http://127.0.0.1:8084/gc", null))
        {
            gcResp.EnsureSuccessStatusCode();
            string gcBody = await gcResp.Content.ReadAsStringAsync();
            using var gcDoc = JsonDocument.Parse(gcBody);
            gcServerFlag = gcDoc.RootElement.GetProperty("is_server_gc").GetBoolean();
            gen2 = gcDoc.RootElement.GetProperty("gen2").GetInt32();
        }
        if (!gcServerFlag || gen2 < 1)
        {
            Console.Error.WriteLine($"[dotnet10_client] gc check failed: server_gc={gcServerFlag} gen2={gen2}");
            return 8;
        }

        // 5. POST /shutdown
        using (var shutResp = await httpClient.PostAsync("http://127.0.0.1:8084/shutdown", null))
        {
            shutResp.EnsureSuccessStatusCode();
        }

        int totalOk = httpOk + httpsOk;
        Console.WriteLine(
            $"[dotnet10_client] GATE67_DOTNET10_CLIENT_PASS total=1000 ok={totalOk} " +
            $"http={httpOk} https_tls13={httpsOk} ext4_ops={ext4Ok} " +
            $"server_gc={(gcServerFlag ? 1 : 0)} gen2={gen2} cpus={cpus}");
        Console.Out.Flush();
        return 0;
    }
}
