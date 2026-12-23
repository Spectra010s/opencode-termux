#!/usr/bin/env python3
"""Disable fff on Android so file search falls back to rg.

@ff-labs/fff-bun's bionic build crashes the server on Termux, and there is no
Android build for x86_64. Upstream enables fff on every platform except win32;
this adds android to that exclusion.

Applied to the installed package after `bun install`, before `Bun.build`.

    patch-fff-android.py <opencode-source-tree>
"""

import sys
from pathlib import Path

ANCHOR = '''? process.platform !== "win32"
                : !truthy(process.env.OPENCODE_DISABLE_FFF),
'''

NEW = '''? process.platform !== "win32" && process.platform !== "android"
                : !truthy(process.env.OPENCODE_DISABLE_FFF),
'''


def main() -> int:
    if len(sys.argv) != 2:
        raise SystemExit("usage: patch-fff-android.py SOURCE_ROOT")
    root = Path(sys.argv[1])
    if not root.is_dir():
        raise SystemExit(f"patch-fff-android: not a directory: {root}")

    candidates = sorted(root.glob("**/packages/cli/src/server-process.ts"))
    unique = sorted({path.resolve() for path in candidates})
    if len(unique) != 1:
        raise SystemExit(
            f"patch-fff-android: expected one server-process.ts, got {unique}"
        )

    path = unique[0]
    text = path.read_text(encoding="utf-8")
    if NEW in text:
        print(f"patch-fff-android: already applied to {path}")
        return 0
    if text.count(ANCHOR) != 1:
        raise SystemExit("patch-fff-android: fff default changed upstream; update the anchor")

    path.write_text(text.replace(ANCHOR, NEW, 1), encoding="utf-8")
    print(f"patch-fff-android: disabled fff on Android in {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
