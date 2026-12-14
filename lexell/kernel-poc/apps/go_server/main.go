package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"runtime"
	"strconv"
	"sync"
	"time"
)

type healthResp struct {
	Status     string `json:"status"`
	GoVersion  string `json:"go_version"`
	Gomaxprocs int    `json:"gomaxprocs"`
	Goroutines int    `json:"goroutines"`
}

type computeResp struct {
	N       int `json:"n"`
	Sum     int `json:"sum"`
	Workers int `json:"workers"`
}

type echoResp struct {
	Len    int    `json:"len"`
	Sha256 string `json:"sha256"`
	Body   string `json:"body"`
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func main() {
	defaultAddr := os.Getenv("LISTEN_ADDR")
	if defaultAddr == "" {
		defaultAddr = "0.0.0.0:8080"
	}
	addr := flag.String("addr", defaultAddr, "listen address")
	flag.Parse()

	mux := http.NewServeMux()

	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, http.StatusOK, healthResp{
			Status:     "ok",
			GoVersion:  runtime.Version(),
			Gomaxprocs: runtime.GOMAXPROCS(0),
			Goroutines: runtime.NumGoroutine(),
		})
	})

	mux.HandleFunc("GET /compute", func(w http.ResponseWriter, r *http.Request) {
		n := 20
		if q := r.URL.Query().Get("n"); q != "" {
			if parsed, err := strconv.Atoi(q); err == nil && parsed >= 0 && parsed <= 10000 {
				n = parsed
			} else {
				http.Error(w, "invalid n", http.StatusBadRequest)
				return
			}
		}

		const workers = 4
		jobs := make(chan int, n)
		results := make(chan int, n)
		var wg sync.WaitGroup
		wg.Add(workers)
		for wID := 0; wID < workers; wID++ {
			go func() {
				defer wg.Done()
				for x := range jobs {
					results <- x * x
				}
			}()
		}
		for i := 1; i <= n; i++ {
			jobs <- i
		}
		close(jobs)
		wg.Wait()
		close(results)

		sum := 0
		for v := range results {
			sum += v
		}
		writeJSON(w, http.StatusOK, computeResp{
			N:       n,
			Sum:     sum,
			Workers: workers,
		})
	})

	mux.HandleFunc("POST /echo", func(w http.ResponseWriter, r *http.Request) {
		body, err := io.ReadAll(io.LimitReader(r.Body, 1<<20))
		if err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		sum := sha256.Sum256(body)
		writeJSON(w, http.StatusOK, echoResp{
			Len:    len(body),
			Sha256: hex.EncodeToString(sum[:]),
			Body:   string(body),
		})
	})

	var srv *http.Server
	var shutdownOnce sync.Once
	shutdownDone := make(chan struct{})

	mux.HandleFunc("POST /shutdown", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, http.StatusOK, map[string]string{"status": "shutting_down"})
		if f, ok := w.(http.Flusher); ok {
			f.Flush()
		}
		shutdownOnce.Do(func() {
			go func() {
				ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
				defer cancel()
				_ = srv.Shutdown(ctx)
				close(shutdownDone)
			}()
		})
	})

	srv = &http.Server{
		Addr:              *addr,
		Handler:           mux,
		ReadHeaderTimeout: 10 * time.Second,
	}

	ln, err := net.Listen("tcp4", *addr)
	if err != nil {
		fmt.Fprintf(os.Stderr, "[go_server] listen failed: %v\n", err)
		os.Exit(1)
	}
	fmt.Printf("[go_server] listening on %s (%s, GOMAXPROCS=%d)\n",
		ln.Addr().String(), runtime.Version(), runtime.GOMAXPROCS(0))

	err = srv.Serve(ln)
	if err != nil && err != http.ErrServerClosed {
		fmt.Fprintf(os.Stderr, "[go_server] serve error: %v\n", err)
		os.Exit(1)
	}
	<-shutdownDone
	fmt.Printf("[go_server] shutdown complete\n")
}
