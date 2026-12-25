# Connect contract

Tested with Go 1.27.0, `connectrpc.com/connect/v2` v2.2.0, `buf` 1.76.0, `protoc-gen-go` v1.36.12, `@connectrpc/connect` and `@connectrpc/connect-web` 2.4.2, `@bufbuild/protobuf` and `@bufbuild/protoc-gen-es` 2.17.0. The wire protocol is Connect over plain `net/http`; no gRPC.

## Source and generation

`proto/<pkg>/v1/<name>.proto` is the only description of the API. Mark a read-only method `option idempotency_level = NO_SIDE_EFFECTS;`: only those methods accept GET, and every other method is POST only.

`buf.yaml`:

```yaml
version: v2
modules:
  - path: proto
lint:
  use:
    - STANDARD
breaking:
  use:
    - FILE
```

`buf.gen.yaml` uses local plugins, so generation needs no network access to the Buf registry:

```yaml
version: v2
plugins:
  - local: [go, tool, protoc-gen-go]
    out: gen
    opt: paths=source_relative
  - local: [go, tool, protoc-gen-connect-go]
    out: gen
    opt: paths=source_relative
  - local: web/node_modules/.bin/protoc-gen-es
    out: web/src/gen
    opt: target=ts
```

Install the Go plugins as tool dependencies, so `go.mod` pins them:

```
go get -tool google.golang.org/protobuf/cmd/protoc-gen-go
go get -tool connectrpc.com/connect/v2/cmd/protoc-gen-connect-go
```

`buf` runs from `mise.toml`, and `buf generate` needs `node` on `PATH` for the `protoc-gen-es` plugin. CI runs `buf lint`, `buf breaking --against '.git#branch=<default-branch>'`, and `buf generate` followed by `git diff --exit-code`, so stale generated code fails the build. Committed generated code keeps `go build` independent of `buf`.

This shape uses connect-go v2 (`connectrpc.com/connect/v2`, not the v1 path) and Connect-ES v2, where `protoc-gen-es` alone emits the TypeScript service descriptors and `protoc-gen-connect-es` is not used ([Connect-ES migration notes](https://github.com/connectrpc/connect-es/blob/main/MIGRATING.md), read from source, not the rendered docs).

## Mounting under `/api/`

`connecthttp.Mount` registers `/<package>.<Service>/<Method>` plus a per-service `/<package>.<Service>/` catch-all, and has no prefix option. Mount on an inner mux and strip `/api`. The pattern comes from the generated service name constant, one line per service. A longer pattern beats `/api/`, so Connect paths win and the JSON 404 catch-all keeps every other `/api/` path.

```go
func newHandler(spa http.Handler) http.Handler {
	server := connect.NewServer(requireAuth)
	pingv1connect.RegisterPingServiceHandler(server, pingService{})
	inner := http.NewServeMux()
	connecthttp.Mount(inner, server)

	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/health", health)
	mux.HandleFunc("/api", notFound)
	mux.HandleFunc("/api/", notFound)
	mux.Handle("/api/"+pingv1connect.PingServiceName+"/", http.StripPrefix("/api", inner))
	mux.Handle("/", spa)
	return http.NewCrossOriginProtection().Handler(mux)
}
```

`spa` is `spa(web.FS())` from `references/go.md`. `notFound` and `health` are the JSON helpers beside it: a handler that calls `writeJSON` with a 404 and with `{"status":"ok"}`. Register `/` without a method: `GET /` beside `/api/` panics at startup, because `/api/` matches more methods but has the more specific path (`/` with `/api/` is fine).

Results against this handler:

| Request | Response |
| --- | --- |
| `POST /api/ping.v1.PingService/Ping`, JSON body | 200, JSON message. `Connect-Protocol-Version: 1` is not required |
| unknown method of a known service | 501, `{"code":"unimplemented",...}` |
| unknown service, or any other `/api/` path | 404, the JSON catch-all body |
| `GET` on a POST-only method | 405, `Allow: POST`, empty body |
| error from `connect.NewError(connect.CodeNotFound, "...")` | 404, `{"code":"not_found","message":"..."}` |

Clients treat the Connect `code`, not the HTTP status, as the error kind.

## Server rules

1. Return errors built with `connect.NewError(code, message)`. Any other error reaches the client as `CodeUnknown` with no message, so an internal error never leaks its text. Map domain errors to codes in one function.
2. Authentication is a `connect.ServerInterceptor` passed to `connect.NewServer`; it applies to every service. It reads headers through `connect.CallInfoForServerContext(ctx)`.
3. Wrap the outer handler in `http.NewCrossOriginProtection().Handler(...)`. It rejects a cross-origin state-changing request, as judged by `Sec-Fetch-Site` and `Origin`, with 403, and passes safe methods through. That is the `Origin` half of `web-app/SKILL.md`, Security rules, rule 3. The custom-header half is a separate check: `connecthttp.WithRequireConnectProtocolHeader()` exists in v2.2.0 and makes a handler require `Connect-Protocol-Version`, but it was not tested here. Never put a side effect behind `NO_SIDE_EFFECTS`: `CrossOriginProtection` passes safe methods through, so a cross-site GET reaches the handler.
4. Leave `ReadTimeout` and `WriteTimeout` unset on a server with streaming RPCs: they bound the whole stream. Set `ReadHeaderTimeout`, and use per-handler `context.WithTimeout` for deadlines.
5. A middleware that wraps `http.ResponseWriter` must implement `http.Flusher` itself. Connect asserts the writer directly: `Unwrap() http.ResponseWriter` is not consulted, and a wrapper with only `Unwrap` makes every server stream fail with `internal: ... does not implement http.Flusher`. Unary calls work either way, so a missing `Flush` shows up late.
6. `connecthttp.WithReadMaxBytes` limits each message; the v2.2.0 default is 4 MiB (from the option's doc comment, not tested). Lower it for endpoints that take small messages, and add `http.MaxBytesHandler` for the whole request body.
7. Compare messages with `proto.Equal`. After a marshal round trip `reflect.DeepEqual` is false and `proto.Equal` is true, and `==` compares pointers.

Bidirectional streaming needs HTTP/2, and an HTTP/1 request gets 505. Prefer unary and server-streaming RPCs for a browser client.

## The client wrapper

`web/src/lib/api/client.ts` is the only file that builds a transport. The base URL is `/api`: the generated service paths append to it. The interceptor handles 401 once and rethrows, so a caller still sees the error.

```ts
import { Code, ConnectError, createClient } from "@connectrpc/connect";
import type { Interceptor } from "@connectrpc/connect";
import { createConnectTransport } from "@connectrpc/connect-web";
import { PingService } from "../../gen/ping/v1/ping_pb.ts";

export interface ApiOptions {
  baseUrl?: string;
  onUnauthenticated: () => void;
}

export function createApi({ baseUrl = "/api", onUnauthenticated }: ApiOptions) {
  const unauthenticated: Interceptor = (next) => async (req) => {
    try {
      return await next(req);
    } catch (err) {
      if (ConnectError.from(err).code === Code.Unauthenticated) {
        onUnauthenticated();
      }
      throw err;
    }
  };
  const transport = createConnectTransport({
    baseUrl,
    interceptors: [unauthenticated],
  });
  return createClient(PingService, transport);
}
```

Generated imports end in `.ts`, so `tsconfig.json` needs `allowImportingTsExtensions` with `noEmit`. For a server-streaming call the error can surface while iterating the stream, after `next` returned: handle it in the consumer, and treat the interceptor as covering unary calls only (not tested for streams).

Component tests fake the client with an object of the client's type (`svelte/references/testing.md`).
