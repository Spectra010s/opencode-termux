#!/usr/bin/env python3
"""Patch process-daemon's build.rs and opencode-pty.ts for Android/Bionic.

process-daemon's Ghostty build needs the Android target triple plus the bionic
--libc file, and opencode-pty.ts must map the Android libc slot to the musl
asset slot where the bionic opencode-pty binary is installed before Bun.build.

    patch-opencode-pty-android.py <opencode-source-tree>
"""

import sys
from pathlib import Path


def replace_once(path: Path, old: str, new: str) -> None:
    text = path.read_text(encoding="utf-8")
    if new in text:
        return
    count = text.count(old)
    if count != 1:
        raise SystemExit(f"patch-opencode-pty-android: {path.name}: expected 1 anchor, found {count}")
    path.write_text(text.replace(old, new, 1), encoding="utf-8")


def main() -> int:
    if len(sys.argv) != 2:
        raise SystemExit("usage: patch-opencode-pty-android.py SOURCE_ROOT")
    root = Path(sys.argv[1])
    if not root.is_dir():
        raise SystemExit("patch-opencode-pty-android: not a directory")

    build_rs = root / "packages/process-daemon/build.rs"
    pty_ts = root / "packages/cli/script/opencode-pty.ts"
    for path in (build_rs, pty_ts):
        if not path.is_file():
            raise SystemExit(f"patch-opencode-pty-android: missing {path}")

    replace_once(
        build_rs,
        '    println!("cargo:rerun-if-env-changed=OPENCODE_ZIG_CPU");\n',
        '    println!("cargo:rerun-if-env-changed=OPENCODE_ZIG_CPU");\n'
        '    println!("cargo:rerun-if-env-changed=ZIG_ANDROID_API_LEVEL");\n'
        '    println!("cargo:rerun-if-env-changed=ZIG_LIBC_FILE");\n',
    )
    replace_once(
        build_rs,
        '            "aarch64-unknown-linux-musl" => "aarch64-linux-musl",\n',
        '            "aarch64-unknown-linux-musl" => "aarch64-linux-musl",\n'
        '            "aarch64-linux-android" => "aarch64-linux-android",\n'
        '            "x86_64-linux-android" => "x86_64-linux-android",\n',
    )
    replace_once(
        build_rs,
        '        build.arg(format!("-Dtarget={zig_target}"));\n'
        '    }\n'
        '    run(&mut build);\n',
        '        // API level selects emulated TLS (API < 29); without it Zig emits\n'
        '        // __tls_get_addr, which bionic before API 29 does not have.\n'
        '        let zig_target = match env::var("ZIG_ANDROID_API_LEVEL") {\n'
        '            Ok(api) if target.ends_with("-android") => format!("{zig_target}.{api}"),\n'
        '            _ => zig_target.to_string(),\n'
        '        };\n'
        '        build.arg(format!("-Dtarget={zig_target}"));\n'
        '        if let Some(libc) = env::var_os("ZIG_LIBC_FILE") {\n'
        '            build.arg("--libc").arg(libc);\n'
        '        }\n'
        '    }\n'
        '    run(&mut build);\n',
    )

    replace_once(
        pty_ts,
        '  readonly libc?: "glibc" | "musl"\n',
        '  readonly libc?: "glibc" | "musl" | "android"\n',
    )
    replace_once(
        pty_ts,
        '  const suffix = [target.platform, target.arch, target.platform === "linux" ? (target.libc ?? "glibc") : undefined]\n',
        '  const libc = target.libc === "android" ? "musl" : target.libc\n'
        '  const suffix = [target.platform, target.arch, target.platform === "linux" ? (libc ?? "glibc") : undefined]\n',
    )

    print("patch-opencode-pty-android: Android PTY hooks applied")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
