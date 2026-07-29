# Grok CLI for 32-bit Linux (i686)

Prebuilt **32-bit** [`xai-org/grok-build`](https://github.com/xai-org/grok-build) binary for machines that can only run **i386** userspace — specifically a **Sony Vaio P** (Intel Atom Z550) running **antiX / Debian trixie**.

Official Grok Build releases do not ship i686 binaries. Rust supports `i686-unknown-linux-gnu` as a Tier-1 target, but the dependency graph (and a few arch-gated code paths) need care.

| Item | Value |
|---|---|
| Artifact | [`dist/grok`](dist/grok) |
| Format | ELF 32-bit LSB, Intel 80386 |
| Upstream package | `xai-grok-pager` (installed as `grok`) |
| Upstream rev | `5da6962e4adb9c857f3def762542b52b4ec3e522` |
| Max GLIBC needed | **2.39** (trixie ships **2.41** → OK) |
| Rebuild | [`scripts/build-i686.sh`](scripts/build-i686.sh) |

> **Git LFS:** `dist/grok` is ~170 MB. Clone with Git LFS installed (`git lfs install` then `git clone`).

## Quick start (use the binary)

```bash
# requires: git-lfs
git clone https://github.com/mattkanwisher/grok-i686.git
cd grok-i686
git lfs pull

# copy to any i386 Linux with glibc ≥ 2.39
scp dist/grok user@vaio:~/.local/bin/grok
ssh user@vaio 'chmod 755 ~/.local/bin/grok && grok --version'
```

Set `XAI_API_KEY` (or complete the browser auth flow on first run).

On a 2 GB Atom machine: expect a heavy fullscreen TUI; codebase-indexing features may be too memory-hungry.

## Rebuild from source

**Do not build on the Atom.** Use any x86_64 Linux box with multilib.

```bash
git clone https://github.com/mattkanwisher/grok-i686.git
cd grok-i686
./scripts/build-i686.sh
# → dist/grok
```

Requirements (Debian/Ubuntu-like):

- `gcc-multilib`, `g++-multilib`, `libc6-dev-i386`
- `cmake`, `clang`, `libclang-dev`, `libssl-dev`, `nasm`, `protobuf-compiler`
- several GB disk + several GB RAM for a full Rust release link

The script clones `xai-org/grok-build`, applies the patches under [`patches/`](patches/), bundles an i686 `rg`, and runs:

```bash
cargo build -p xai-grok-pager-bin --release --target i686-unknown-linux-gnu
```

## What we learned

### aws-lc is *not* an automatic show-stopper

`aws-lc-sys` (via `aws-lc-rs`) is in the tree through JWT / TLS / sigstore paths. AWS-LC does not advertise 32-bit x86 as a supported platform, but with a proper `-m32` C toolchain and bindgen available it **compiled and linked for i686** on this lockfile. Feature-eviction onto `ring` was not required for the published build.

### Real blockers were elsewhere

| Issue | Fix |
|---|---|
| `fastant` uses `core::arch::x86_64` under a broad `cfg(x86 \| x86_64)` | Patch: split imports for `x86` vs `x86_64` |
| `nono` only defines `SYS_OPENAT{,2}` for x86_64/aarch64 | Patch: i386 numbers 295 / 437 |
| Sandbox seccomp uses `libc::SYS_accept` (missing on i686; socketcall) | No-op network filter on non-x86_64/aarch64 |
| `pprof::blocklist` only exists on some arches | `cfg` around the call |
| `rlim_t` is `u32` on i686, `u64` on x86_64 | Cast via `libc::rlim_t` |
| Ripgrep bundling only knows x86_64/aarch64 assets | Ship/download i686 `rg`, set `GROK_*_BUNDLE_RG_PATH` |
| Fastly / IPv6 stalls for rustup & crates.io sparse index | Force IPv4 where needed; cargo `protocol = "git"` for crates-io |
| Docker `linux/386` still reports `uname -m = x86_64` | Prefer host cross-compile with multilib |

Narrative write-up with more color: **[docs/problems-and-solutions.html](docs/problems-and-solutions.html)**.

## Repository layout

```
dist/grok                 Prebuilt 32-bit CLI (Git LFS)
dist/rg-i686              Bundled ripgrep used at build time (Git LFS)
patches/fastant           Crate patch for i686
patches/nono              Crate patch for i686
patches/grok-build-*.patch  Diffs applied to xai-org/grok-build
scripts/build-i686.sh     End-to-end rebuild
docs/problems-and-solutions.html
```

## Security / redistribution notes

- This is a **personal / experimental** port for owned hardware.
- Plugin marketplace signature verification still goes through the same crates as upstream when built this way; the sandbox **network** seccomp path is weaker on i686 (see patches).
- Do not treat this as an official xAI release.

## License

- Scripts, patches, and docs in this repo: [Apache-2.0](LICENSE)
- Grok Build upstream: Apache-2.0 ([xai-org/grok-build](https://github.com/xai-org/grok-build))
- Bundled ripgrep: MIT / Unlicense ([BurntSushi/ripgrep](https://github.com/BurntSushi/ripgrep))
