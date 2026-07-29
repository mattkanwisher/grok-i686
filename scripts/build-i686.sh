#!/usr/bin/env bash
# Rebuild Grok CLI (xai-grok-pager) as a 32-bit i686 Linux binary.
#
# Target: antiX / Debian trixie on Sony Vaio P (Atom Z550, i386 only).
# Host:   any x86_64 Linux with enough RAM/disk (do NOT build on the Atom).
#
# Usage (from repo root):
#   ./scripts/build-i686.sh
#   ./scripts/build-i686.sh --skip-deps   # skip apt installs
#
# Output:
#   dist/grok          (stripped, also copied to repo dist/ if writable)
#   work/grok-build/target/i686-unknown-linux-gnu/release/xai-grok-pager
#
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="${WORK_DIR:-$REPO_ROOT/work}"
GROK_SRC="$WORK/grok-build"
# Pin to the revision used for the published binary (update when re-basing).
GROK_REV="${GROK_REV:-5da6962e4adb9c857f3def762542b52b4ec3e522}"
GROK_URL="${GROK_URL:-https://github.com/xai-org/grok-build.git}"
RUST_VER="${RUST_VER:-1.92.0}"
CARGO_HOME="${CARGO_HOME:-$WORK/cargo-home}"
RUSTUP_HOME="${RUSTUP_HOME:-$WORK/rustup-home}"
export CARGO_HOME RUSTUP_HOME
SKIP_DEPS=0
for arg in "$@"; do
  case "$arg" in
    --skip-deps) SKIP_DEPS=1 ;;
    -h|--help)
      sed -n '2,20p' "$0"
      exit 0
      ;;
  esac
done

log() { printf '\n\033[1;34m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$(uname -m)" == "x86_64" ]] || die "build host must be x86_64 (got $(uname -m))"
command -v curl >/dev/null || die "curl required"
command -v git >/dev/null || die "git required"

# ---------------------------------------------------------------------------
# Host packages
# ---------------------------------------------------------------------------
if [[ "$SKIP_DEPS" -eq 0 ]]; then
  log "Installing host packages (sudo)"
  if command -v apt-get >/dev/null; then
    sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
      build-essential cmake clang libclang-dev pkg-config \
      libssl-dev perl git curl ca-certificates nasm file binutils \
      gcc-multilib g++-multilib libc6-dev-i386 protobuf-compiler \
      xz-utils
  else
    log "Non-Debian host: ensure multilib gcc, cmake, clang, protoc, libssl-dev are installed"
  fi
fi

command -v protoc >/dev/null || die "protoc not found (install protobuf-compiler)"
command -v gcc >/dev/null || die "gcc not found"
echo 'int main(){return 0;}' | gcc -m32 -x c - -o /tmp/i686-cc-test \
  || die "gcc -m32 failed — install gcc-multilib / libc6-dev-i386"
rm -f /tmp/i686-cc-test

# ---------------------------------------------------------------------------
# Rust toolchain (host x86_64 + i686 std)
# ---------------------------------------------------------------------------
mkdir -p "$CARGO_HOME" "$RUSTUP_HOME" "$WORK"
export PATH="$CARGO_HOME/bin:$PATH"

if ! command -v rustup >/dev/null 2>&1 && [[ ! -x "$CARGO_HOME/bin/rustup" ]]; then
  log "Installing rustup"
  # Prefer IPv4; static.rust-lang.org IPv6 / large downloads can stall.
  curl -4 --http1.1 -fsSL https://sh.rustup.rs | sh -s -- -y --default-toolchain none
fi
# shellcheck source=/dev/null
[[ -f "$CARGO_HOME/env" ]] && . "$CARGO_HOME/env"
export PATH="$CARGO_HOME/bin:$PATH"

log "Ensuring Rust $RUST_VER + i686-unknown-linux-gnu"
rustup toolchain install "$RUST_VER" --profile minimal || true
rustup target add i686-unknown-linux-gnu --toolchain "$RUST_VER"
rustup default "$RUST_VER"
rustc -vV | grep -E 'host:|release:'

# Prefer git crates.io index if sparse HTTP to Fastly flakes on your network.
mkdir -p "$CARGO_HOME"
cat > "$CARGO_HOME/config.toml" << 'EOF'
[registries.crates-io]
protocol = "git"

[net]
git-fetch-with-cli = true
retry = 10

[http]
multiplexing = false
timeout = 120
EOF

# ---------------------------------------------------------------------------
# Source + patches
# ---------------------------------------------------------------------------
if [[ ! -d "$GROK_SRC/.git" ]]; then
  log "Cloning grok-build @ $GROK_REV"
  git clone --filter=blob:none "$GROK_URL" "$GROK_SRC"
fi
git -C "$GROK_SRC" fetch --tags origin
git -C "$GROK_SRC" checkout -f "$GROK_REV"
git -C "$GROK_SRC" clean -fdx -e target

log "Laying out crate patches next to clone"
rm -rf "$WORK/patches"
cp -a "$REPO_ROOT/patches" "$WORK/patches"

log "Applying i686 source patch"
# patch is relative to grok-build root; Cargo.toml expects ../patches/{fastant,nono}
if ! git -C "$GROK_SRC" apply --check "$WORK/patches/grok-build-i686-sources.patch" 2>/dev/null; then
  log "git apply --check failed; trying patch(1)"
fi
git -C "$GROK_SRC" apply "$WORK/patches/grok-build-i686-sources.patch" \
  || patch -d "$GROK_SRC" -p1 < "$WORK/patches/grok-build-i686-sources.patch"

# Avoid dotslash-wrapped protoc from the upstream tree
cat > "$GROK_SRC/bin/protoc" << 'EOF'
#!/bin/bash
exec protoc "$@"
EOF
chmod +x "$GROK_SRC/bin/protoc"

# ---------------------------------------------------------------------------
# Bundled i686 ripgrep (upstream only auto-downloads x86_64/aarch64 assets)
# ---------------------------------------------------------------------------
RG_BIN="${GROK_TOOLS_BUNDLE_RG_PATH:-$REPO_ROOT/dist/rg-i686}"
if [[ ! -x "$RG_BIN" ]]; then
  log "Fetching ripgrep 15.0.0 i686"
  mkdir -p "$WORK/rg"
  RG_TGZ="$WORK/rg/ripgrep-i686.tar.gz"
  curl -4 --http1.1 -fL --retry 5 -o "$RG_TGZ" \
    "https://github.com/BurntSushi/ripgrep/releases/download/15.0.0/ripgrep-15.0.0-i686-unknown-linux-gnu.tar.gz"
  tar -xzf "$RG_TGZ" -C "$WORK/rg"
  RG_BIN="$(find "$WORK/rg" -type f -name rg | head -1)"
  [[ -n "$RG_BIN" && -x "$RG_BIN" ]] || die "rg not found in archive"
fi
export GROK_TOOLS_BUNDLE_RG_PATH="$RG_BIN"
export GROK_SHELL_BUNDLE_RG_PATH="$RG_BIN"
file "$RG_BIN" | grep -q '80386\|i386\|32-bit' || die "rg is not a 32-bit binary: $RG_BIN"

# ---------------------------------------------------------------------------
# Cross-compile env
# ---------------------------------------------------------------------------
export CARGO_TARGET_I686_UNKNOWN_LINUX_GNU_LINKER=gcc
export CC_i686_unknown_linux_gnu="gcc -m32"
export CXX_i686_unknown_linux_gnu="g++ -m32"
export CFLAGS_i686_unknown_linux_gnu="-m32"
export CXXFLAGS_i686_unknown_linux_gnu="-m32"
export BINDGEN_EXTRA_CLANG_ARGS_i686_unknown_linux_gnu="--target=i686-unknown-linux-gnu"
export AWS_LC_SYS_CFLAGS="-m32"
export CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-$(nproc 2>/dev/null || echo 4)}"

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------
log "cargo build --release --target i686-unknown-linux-gnu -p xai-grok-pager-bin"
cd "$GROK_SRC"
cargo build -p xai-grok-pager-bin --release --target i686-unknown-linux-gnu

OUT="$GROK_SRC/target/i686-unknown-linux-gnu/release/xai-grok-pager"
[[ -f "$OUT" ]] || die "missing binary: $OUT"

file "$OUT" | grep -q 'ELF 32-bit' || die "not a 32-bit ELF: $(file "$OUT")"
log "GLIBC symbols (highest versions should be ≤ target machine glibc, e.g. 2.41 on trixie)"
objdump -T "$OUT" 2>/dev/null | grep -o 'GLIBC_[0-9.]*' | sort -Vu | tail -8 || true

mkdir -p "$REPO_ROOT/dist"
cp -f "$OUT" "$REPO_ROOT/dist/grok"
strip "$REPO_ROOT/dist/grok" || true
chmod 755 "$REPO_ROOT/dist/grok"

log "Done"
file "$REPO_ROOT/dist/grok"
ls -lah "$REPO_ROOT/dist/grok"
"$REPO_ROOT/dist/grok" --version 2>/dev/null || true

cat <<EOF

Deploy to Vaio P (antiX):
  scp dist/grok USER@vaiop-blk1:~/.local/bin/grok
  ssh USER@vaiop-blk1 'chmod 755 ~/.local/bin/grok && grok --version'
EOF
