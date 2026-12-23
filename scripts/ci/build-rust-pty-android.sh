#!/usr/bin/env bash
# Build bun-pty's rust-pty shared library for Android/Bionic.
#
# opencode's `#pty` backend imports bun-pty, which dlopens
# `librust_pty_arm64.so` at module load. The npm tarball only ships glibc and
# musl builds, so a Termux bundle needs its own bionic copy.
#
# Two build modes:
#   * NDK cross build (CI):        set NDK, builds aarch64-linux-android
#   * native Termux build:         run on aarch64 without NDK, builds for the
#                                 host (bionic) target
#
# Usage: build-rust-pty-android.sh OUTPUT_SO [SOURCE_DIR]
#
# Env:
#   BUN_PTY_REF   git ref to build (default from scripts/ocver.py, lock key
#                 bun_pty.ref) -- a tag or commit
#   BUN_PTY_SRC   checkout directory (default work/bun-pty)
#   ANDROID_API   API level for the cross linker (default 28)
#   NDK           Android NDK root; required off-device
#   ZIG_016       Zig 0.16.0 binary for the process-daemon Ghostty build
#   OPENCODE_PTY_OUT  optional output path for the built opencode-pty daemon
#   TARGET_ARCH   aarch64 (default) or x86_64
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

OUT="${1:?usage: build-rust-pty-android.sh OUTPUT_SO [SOURCE_DIR]}"
SRC="${2:-${BUN_PTY_SRC:-work/bun-pty}}"
REF="${BUN_PTY_REF:-$(python3 scripts/ocver.py bunpty ref)}"
ANDROID_API="${ANDROID_API:-28}"
TARGET_ARCH="${TARGET_ARCH:-aarch64}"
case "$TARGET_ARCH" in
  aarch64) rust_arch=aarch64; object_arch="ARM aarch64" ;;
  x86_64) rust_arch=x86_64; object_arch="x86-64" ;;
  *) echo "bun-pty: unsupported TARGET_ARCH: $TARGET_ARCH" >&2; exit 2 ;;
esac

for tool in cargo git readelf; do
  command -v "$tool" >/dev/null 2>&1 || { echo "missing command: $tool" >&2; exit 1; }
done

if [ ! -d "$SRC/.git" ]; then
  mkdir -p "$SRC"
  git -C "$SRC" init -q .
  git -C "$SRC" remote add origin https://github.com/sursaone/bun-pty.git
fi
git -C "$SRC" fetch -q --depth=1 origin "$REF"
git -C "$SRC" checkout -q --detach FETCH_HEAD
echo "bun-pty: $(git -C "$SRC" rev-parse HEAD) ($REF)"

# portable-pty 0.8.1 -> serial -> termios 0.2.2, whose crates.io release has no
# Android os module, so the build dies on `cfg(target_os = "android")`.
# portable-pty 0.9 carries the Android support upstream.
manifest="$SRC/rust-pty/Cargo.toml"
if grep -q 'portable-pty = { version = "0.8.1"' "$manifest"; then
  sed -i 's/portable-pty = { version = "0.8.1"/portable-pty = { version = "0.9"/' "$manifest"
fi
grep -q 'portable-pty = { version = "0.9"' "$manifest" || {
  echo "bun-pty: portable-pty pin changed upstream; update this script" >&2
  exit 1
}

target=""
if [ -n "${NDK:-}" ]; then
  host_tag="linux-x86_64"
  toolchain="$NDK/toolchains/llvm/prebuilt/$host_tag/bin"
  linker="$toolchain/${rust_arch}-linux-android$ANDROID_API-clang"
  test -x "$linker" || { echo "bun-pty: missing NDK linker $linker" >&2; exit 1; }
  target="${rust_arch}-linux-android"
  rustup target list --installed | grep -qx "$target" || rustup target add "$target"
  env_prefix="$(printf %s "$target" | tr - _ | tr "[:lower:]" "[:upper:"])"
  export "CARGO_TARGET_${env_prefix}_LINKER=$linker"
  export "CC_${target//-/_}=$linker"
  export "AR_${target//-/_}=$toolchain/llvm-ar"
  echo "bun-pty: cross building for $target with $linker"
elif [ "$(uname -m)" = "$rust_arch" ]; then
  echo "bun-pty: native bionic build (no NDK)"
else
  echo "bun-pty: NDK is required when not building on a $rust_arch host" >&2
  exit 1
fi

build_args=(build --release --manifest-path "$SRC/rust-pty/Cargo.toml")
[ -n "$target" ] && build_args+=(--target "$target")
cargo "${build_args[@]}"

if [ -n "$target" ]; then
  built="$SRC/rust-pty/target/$target/release/librust_pty.so"
else
  built="$SRC/rust-pty/target/release/librust_pty.so"
fi
test -f "$built" || { echo "bun-pty: build produced no $built" >&2; exit 1; }

# Gates: bionic only. A glibc soname means the wrong libc was linked and the
# library will fail to dlopen on device; zero bun_pty_* exports means the FFI
# surface the JS expects is gone.
file "$built" | grep -q "$object_arch" || { echo "bun-pty: not a $object_arch object: $(file -b "$built")" >&2; exit 1; }
needed="$(readelf -d "$built" | awk '/NEEDED/{print $NF}')"
if printf '%s\n' "$needed" | grep -Eq 'lib(c|m|dl|pthread|rt)\.so\.[0-9]'; then
  echo "bun-pty: glibc-linked NEEDED found: $needed" >&2
  exit 1
fi
exports="$(readelf --dyn-syms "$built" | grep -c ' bun_pty_' || true)"
[ "$exports" -ge 8 ] || { echo "bun-pty: expected 8 bun_pty_* exports, found $exports" >&2; exit 1; }

mkdir -p "$(dirname "$OUT")"
install -m 0755 "$built" "$OUT"
echo "bun-pty: $OUT ($(stat -c%s "$OUT") bytes)"
echo "bun-pty: NEEDED $(printf '%s ' $needed)"

# ---- opencode-pty daemon ---------------------------------------------------
if [ -n "${OPENCODE_PTY_OUT:-}" ]; then
  : "${ZIG_016:?ZIG_016 (Zig 0.16.0) is required for opencode-pty}"
  : "${NDK:?NDK is required for opencode-pty}"
  daemon="$ROOT/work/opencode"
  if [ ! -d "$daemon/.git" ]; then
    mkdir -p "$daemon"
    git -C "$daemon" init -q .
    git -C "$daemon" remote add origin https://github.com/anomalyco/opencode.git
  fi
  ver="$(python3 scripts/ocver.py current)"
  commit="$(python3 scripts/ocver.py field commit)"
  git -C "$daemon" fetch -q --depth=1 origin "$commit"
  git -C "$daemon" checkout -q --detach FETCH_HEAD
  python3 "$ROOT/scripts/patch-opencode-pty-android.py" "$daemon"

  sysroot="$NDK/toolchains/llvm/prebuilt/linux-x86_64/sysroot"
  crt="$sysroot/usr/lib/$rust_arch-linux-android/$ANDROID_API"
  libc_file="$ROOT/work/android-libc-zig016.txt"
  {
    echo "include_dir=$sysroot/usr/include"
    echo "sys_include_dir=$sysroot/usr/include/$rust_arch-linux-android"
    echo "crt_dir=$crt"
    echo "msvc_lib_dir="
    echo "kernel32_lib_dir="
    echo "gcc_dir="
  } > "$libc_file"

  (
    cd "$daemon/packages/process-daemon"
    export CARGO_HOME="${CARGO_HOME:-$HOME/.cargo}"
    export ANDROID_NDK_HOME="$NDK"
    export ZIG_ANDROID_API_LEVEL="$ANDROID_API"
    export ZIG_LIBC_FILE="$libc_file"
    export PATH="$(dirname "$ZIG_016"):$PATH"
    target="${rust_arch}-linux-android"
    rustup target list --installed | grep -qx "$target" || rustup target add "$target"
    env_prefix="$(printf %s "$target" | tr - _ | tr "[:lower:]" "[:upper:"])"
    export "CARGO_TARGET_${env_prefix}_LINKER=$linker"
    cargo build --release --target "$target"
  )
  daemon_bin="$daemon/packages/process-daemon/target/${rust_arch}-linux-android/release/opencode-pty"
  test -f "$daemon_bin" || { echo "bun-pty: opencode-pty was not built" >&2; exit 1; }
  file "$daemon_bin" | grep -q "$object_arch" || { echo "bun-pty: opencode-pty is not $object_arch" >&2; exit 1; }
  mkdir -p "$(dirname "$OPENCODE_PTY_OUT")"
  install -m 0755 "$daemon_bin" "$OPENCODE_PTY_OUT"
  echo "bun-pty: opencode-pty -> $OPENCODE_PTY_OUT ($(stat -c%s "$OPENCODE_PTY_OUT") bytes)"
fi
