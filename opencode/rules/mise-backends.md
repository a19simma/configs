# mise backends

- Prefer the `github:` backend for CLI tools that ship release binaries.
- Use a registry short name when one exists.
- Fall back to `aqua:` or `cargo:`/`go:` only when there is no GitHub release asset.
- Never add new `ubi:` entries: it is deprecated upstream.
- Never set `asset_pattern` or any other OS- or arch-specific asset name on a mise tool: every entry must resolve on all operating systems and architectures. If auto-detect picks the wrong asset, choose another backend or registry entry.
