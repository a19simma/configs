# Rust handler

Tested with axum 0.8.9, `rust-embed` 8.14.0 with `mime-guess`, Rust 1.93, and a SvelteKit 3 static build. `rust-embed` is allowed for this shape only (`rust/references/crates.md`).

## `Cargo.toml`

```toml
[dependencies]
axum = "0.8.9"
rust-embed = { version = "8.14.0", features = ["mime-guess"] }
serde_json = "1"
tokio = { version = "1", features = ["rt-multi-thread", "macros", "net"] }
```

`mime-guess` is not a default feature. Without it, `file.metadata.mimetype()` fails to compile.

## `src/main.rs`

```rust
use axum::{
    Json, Router,
    http::{HeaderValue, Method, StatusCode, Uri, header},
    response::{IntoResponse, Response},
    routing::{any, get},
};
use rust_embed::RustEmbed;
use serde_json::json;

#[derive(RustEmbed)]
#[folder = "web/build"]
struct Assets;

const IMMUTABLE: &str = "public, max-age=31536000, immutable";
const NO_CACHE: &str = "no-cache";

async fn ping() -> Response {
    (
        [(header::CACHE_CONTROL, NO_CACHE)],
        Json(json!({ "ok": true })),
    )
        .into_response()
}

async fn api_not_found() -> Response {
    (
        StatusCode::NOT_FOUND,
        [(header::CACHE_CONTROL, NO_CACHE)],
        Json(json!({ "error": "not found" })),
    )
        .into_response()
}

fn asset_response(path: &str, cache: &'static str) -> Option<Response> {
    let file = Assets::get(path)?;
    let mime = file.metadata.mimetype().to_owned();
    let mut res = file.data.into_owned().into_response();
    let h = res.headers_mut();
    h.insert(header::CONTENT_TYPE, HeaderValue::from_str(&mime).ok()?);
    h.insert(header::CACHE_CONTROL, HeaderValue::from_static(cache));
    Some(res)
}

async fn static_handler(method: Method, uri: Uri) -> Response {
    if method != Method::GET && method != Method::HEAD {
        return StatusCode::METHOD_NOT_ALLOWED.into_response();
    }
    let path = uri.path().trim_start_matches('/');
    let cache = if path.starts_with("_app/immutable/") {
        IMMUTABLE
    } else {
        NO_CACHE
    };
    if !path.is_empty()
        && let Some(res) = asset_response(path, cache)
    {
        return res;
    }
    if path.starts_with("_app/") {
        return (StatusCode::NOT_FOUND, "not found").into_response();
    }
    asset_response("200.html", NO_CACHE).unwrap_or_else(|| StatusCode::NOT_FOUND.into_response())
}

#[tokio::main]
async fn main() {
    let app = Router::new()
        .route("/api/ping", get(ping))
        .route("/api", any(api_not_found))
        .route("/api/", any(api_not_found))
        .route("/api/{*rest}", any(api_not_found))
        .fallback(static_handler);
    let addr = std::env::var("ADDR").unwrap_or_else(|_| "127.0.0.1:8081".into());
    let listener = tokio::net::TcpListener::bind(addr).await.unwrap();
    axum::serve(listener, app).await.unwrap();
}
```

## Behaviour

- Debug builds read `web/build` from disk, so a UI rebuild shows without recompiling the Rust. Release builds embed the files.
- `#[folder]` is relative to the crate root (the directory of `Cargo.toml`); the prototype used `../web/build` from a crate one level down. A missing folder is a compile error.
- `mime-guess` sets `text/html` and `text/javascript` with no charset.
- A known route with the wrong method (`POST /api/ping`) returns 405 with an empty body, not the JSON 404. Register the route with `any` and match the method inside the handler if the contract needs JSON there.
- The static 405 sends no `Allow` header.
