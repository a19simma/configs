---
name: cli
description: Design a command-line tool, or add flags to one, so an agent can run it and prove it works. Covers streams, exit codes, non-interactive use, --debug and --timing output, redaction, and a Rust clap and tracing recipe. Use when building or changing a CLI, or when a CLI misbehaves and you cannot see why.
---

A CLI an agent cannot observe is a CLI nobody can validate. Build the observation surface with the feature, not after the first stuck session.

## Design contract

Every command meets all of these. Done when each has a command that proves it.

1. **Streams.** Results go to stdout. Logs, progress, errors and debug go to stderr. Proof: `cmd > out.txt 2> err.txt`, then read both files.
2. **Machine output.** `--json` prints one parseable document. Proof: `cmd --json | jq .`.
3. **Exit codes.** Zero on success, non-zero per failure mode. Claude Code's Bash tool cuts a failing command's output to about 10,000 characters with no saved file, unless the command is one it treats as benign (`grep`, `diff`, `find`, `test`). Exit non-zero only for a real failure, and print the decisive line last.
4. **Non-interactive.** Prompt only on a TTY. Every prompt has a flag (`--yes`, `--force`, `--no-input`). Proof: `cmd < /dev/null` returns in bounded time.
5. **Responsive.** Print something within 100 ms and bound every wait with a timeout. A silent hang is a defect.
6. **Errors say what to do next.** Name what failed, the likely cause, and the command to run next.
7. **Bounded output.** Cap size, say when truncated, and say how to get the rest.
8. **Secrets stay out.** Never in flags, argv, logs or debug output.

## Debug and timing flags

Ship both as global flags, with env twins (`TOOL_DEBUG=1`, `TOOL_TIMING=1`). Use `-d` or `--debug`; `-v` is ambiguous (verbose or version).

- `--timing` prints one stderr line per phase and per network call: name, status, elapsed. It never changes stdout.
- `--debug` adds decisions, retries, resolved config sources and request paths. It implies timing.
- Time the phases that hide waits: connect, auth, each RPC or HTTP call, each poll loop, each child process.
- Print the total last, and print the slowest span.
- Redact by allowlist: log names, paths, status codes and durations. Never log headers, metadata, bodies, tokens or `{:?}` of an error that carries them. Prior art redacts only some fields (kubectl masks `Authorization`; AWS `--debug` and curl `-v` mask nothing), so copy the allowlist, not the denylist.

## Validate by running

1. Run the command with `--timing` and read stderr. Compare each span to its budget.
2. Run the failure path on purpose (bad token, no network, missing arg). Check the exit code and the next-step line.
3. Run it with stdin closed and stdout piped.
4. For a slow loop, fix the cause the spans name, then rerun and compare the numbers.
5. Add an on-box or in-service probe (a non-interactive `exec --command`, a status call that makes a real round trip). A status that reads local files proves nothing about a remote credential.

## Rust recipe (clap 4.6, tracing-subscriber 0.3)

```toml
clap = { version = "4", features = ["derive", "env"] }
tracing = "0.1"
tracing-subscriber = { version = "0.3", features = ["env-filter"] }
secrecy = "0.10"
```

```rust
#[derive(clap::Parser)]
struct Cli {
    #[arg(long, global = true, env = "TOOL_DEBUG")]
    debug: bool,
    #[arg(long, global = true, env = "TOOL_TIMING")]
    timing: bool,
}

fn init(debug: bool, timing: bool) {
    use tracing_subscriber::{fmt::format::FmtSpan, EnvFilter};
    let level = if debug { "debug" } else if timing { "info" } else { "warn" };
    let filter = EnvFilter::builder()
        .with_default_directive(level.parse().unwrap())
        .with_env_var("TOOL_LOG")
        .from_env_lossy();
    let spans = if timing { FmtSpan::CLOSE } else { FmtSpan::NONE };
    tracing_subscriber::fmt()
        .with_env_filter(filter)
        .with_writer(std::io::stderr)
        .with_span_events(spans)
        .with_ansi(std::io::IsTerminal::is_terminal(&std::io::stderr()))
        .init();
}
```

- `FmtSpan::CLOSE` emits one `close` event per span with `time.busy` and `time.idle`.
- `#[tracing::instrument(skip_all, fields(...))]` records only the fields you name. Plain `#[instrument]` records every argument with `Debug`.
- Time gRPC with a tower `Layer` around the `Channel`. A tonic `Interceptor` sees only the request, so it cannot time a call or read the status. Log `uri().path()`, status code and elapsed. A normal success carries its status in trailers, so a header read misses it: wrap the body to read trailers.
- Hold tokens as `secrecy::SecretString`. Call `expose_secret()` only where the value is sent.
- Compile and run the snippets before relying on them: the researcher did not.

## Sources

Quotes below came through a summarising fetcher. Open the link before quoting.

- clig.dev, official docs: [Output](https://clig.dev/#output), [Interactivity](https://clig.dev/#interactivity), [Robustness](https://clig.dev/#robustness), [Arguments and flags](https://clig.dev/#arguments-and-flags).
- Anthropic, maintainer blog: [Writing effective tools for agents](https://www.anthropic.com/engineering/writing-tools-for-agents). Official docs: [Tools reference](https://code.claude.com/docs/en/tools-reference), [Headless](https://code.claude.com/docs/en/headless).
- git, official docs: [GIT_TRACE and GIT_TRACE_PERFORMANCE](https://git-scm.com/docs/git#Documentation/git.txt-codeGITTRACEcode). curl, official docs: [manpage](https://curl.se/docs/manpage.html). kubectl, source code: [client-go round_trippers.go](https://raw.githubusercontent.com/kubernetes/client-go/master/transport/round_trippers.go). gh, official docs: [environment](https://cli.github.com/manual/gh_help_environment). aws, official docs: [--debug](https://docs.aws.amazon.com/cli/latest/userguide/cli-chap-troubleshooting.html#general-debug).
- Rust, source code: [tracing-subscriber fmt_layer.rs](https://raw.githubusercontent.com/tokio-rs/tracing/tracing-subscriber-0.3.23/tracing-subscriber/src/fmt/fmt_layer.rs), [tonic tower client](https://raw.githubusercontent.com/hyperium/tonic/master/examples/src/tower/client.rs). Official docs: [secrecy](https://docs.rs/secrecy/0.10.3/secrecy/).
