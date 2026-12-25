# Go handler

Tested with Go 1.27 and a SvelteKit 3 static build. Uses `net/http` only.

## Embed file

`web/embed.go` sits beside `web/build`. An embed pattern cannot reach above its own directory.

```go
package web

import (
	"embed"
	"io/fs"
)

//go:embed all:build
var dist embed.FS

func FS() fs.FS {
	sub, err := fs.Sub(dist, "build")
	if err != nil {
		panic(err)
	}
	return sub
}
```

`all:` is required. Without it Go drops every file and directory whose name starts with `_` or `.`, which removes `_app/`, and the page loads no scripts. The build raises no error. Go does not follow symlinks, so `web/build` must be a real directory.

## Handler

The `web` import path is the module path from `go.mod` plus `/web`.

```go
package main

import (
	"encoding/json"
	"io"
	"io/fs"
	"log"
	"net/http"
	"os"
	"path"
	"strings"

	"example.com/app/web"
)

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-cache")
	w.WriteHeader(status)
	json.NewEncoder(w).Encode(v)
}

func spa(fsys fs.FS) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet && r.Method != http.MethodHead {
			w.Header().Set("Allow", "GET, HEAD")
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		name := strings.TrimPrefix(path.Clean(r.URL.Path), "/")
		if name == "" {
			name = "."
		}
		if info, err := fs.Stat(fsys, name); err == nil && !info.IsDir() {
			if strings.HasPrefix(name, "_app/immutable/") {
				w.Header().Set("Cache-Control", "public, max-age=31536000, immutable")
			} else {
				w.Header().Set("Cache-Control", "no-cache")
			}
			http.ServeFileFS(w, r, fsys, name)
			return
		}
		if strings.HasPrefix(name, "_app/") {
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Cache-Control", "no-cache")
		f, err := fsys.Open("200.html")
		if err != nil {
			http.NotFound(w, r)
			return
		}
		defer f.Close()
		info, _ := f.Stat()
		http.ServeContent(w, r, "200.html", info.ModTime(), f.(io.ReadSeeker))
	})
}

func main() {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/ping", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
	})
	notFound := func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, http.StatusNotFound, map[string]string{"error": "not found"})
	}
	mux.HandleFunc("/api", notFound)
	mux.HandleFunc("/api/", notFound)
	mux.Handle("/", spa(web.FS()))
	addr := os.Getenv("ADDR")
	if addr == "" {
		addr = "127.0.0.1:8080"
	}
	log.Fatal(http.ListenAndServe(addr, mux))
}
```

## Behaviour

- `http.ServeFileFS` answers `GET /index.html` and `GET /x/index.html` with a 301 to `./`, before it looks for the file. The fallback therefore opens `200.html` and serves it with `http.ServeContent`, which also gives Range support.
- `FileServerFS` has no SPA fallback and sends no cache headers for embedded files. The handler adds both.
- A known route with the wrong method (`POST /api/ping`) falls through to the `/api/` catch-all and returns the JSON 404.
- Go adds `; charset=utf-8` to text types.
