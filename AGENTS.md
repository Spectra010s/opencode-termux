# PROJECT KNOWLEDGE BASE

## STATE (2026-12-23)

- Published: `2.6.4` (tag `v2.6.4`, release published 2026-12-18) and merged to `native-android` at `c4dd025`. The README marks it as the final release from this repository; OpenCode is now in Termux's official repo.
- In flight: `feat/2.6.7`, lock `current: 2.6.7`, `package_revision: 1`, OpenTUI `0.9.18`, Zig `0.17.1` + `0.16.0` (for `opencode-pty`), Bun `1.4.4` host build tool.
- `2.6.7` changes: Iroh machine-link and fff removed (fff segfaulted the server on Android), bionic `opencode-pty` daemon added so the web terminal works, unused OpenTUI platform assets blanked. Installed size ~56 MB.
- Publishing is tag-driven: `publish-native-android.yml` runs `build-native-android.yml` as its first job, verifies both aarch64 and x86_64 candidates, signs one APT index for both, and publishes. `--target` must be `$GITHUB_SHA`.
- The product is `$PREFIX/lib/opencode/` plus a `$PREFIX/bin/opencode` launcher that execs Termux's `bun`. Actions call `scripts/ci/*` directly; there is no Makefile or top-level wrapper.

## OVERVIEW
Termux-first OpenCode build and packaging workspace. Pinned upstream source, bionic native libraries and the Rune Web UI are built in GitHub Actions and shipped as a JS bundle for Termux's `bun`.

## STRUCTURE
```text
opencode-termux/
├── scripts/                    # CI entrypoints, transforms, lock reader, guard check
├── packing/                    # launcher template
├── docs/                       # flat: index, build guide, APT runbook
├── apt/                        # public signing key
├── assets/                     # screenshots
├── tests/                      # bats unit tests
├── install.sh, setup-apt.sh    # device install paths
├── supply-chain-lock.json      # single source of truth for pins
└── .github/workflows/          # build, publish, tests
```

## WHERE TO LOOK
| Task | Location | Notes |
|---|---|---|
| Build orchestration | `scripts/ci/*.sh`, `.github/workflows/build-native-android.yml` | Actions call scripts directly |
| Runtime bundle | `scripts/ci/build-opencode-bundle.sh`, `scripts/patch-opencode-*.py` | Android bundle target, bionic natives |
| OpenTUI build | `scripts/patch-opentui-android.py`, `scripts/opentui/` | build.zig hooks, shims, guard gate |
| PTY daemon | `scripts/ci/build-rust-pty-android.sh`, `scripts/patch-opencode-pty-android.py` | bun-pty + opencode-pty for aarch64 and x86_64 |
| Packaging | `scripts/ci/package-release-bundle.sh`, `scripts/materialize-bundle.sh` | deb + tarball, launcher substitution |
| Signed APT source | `scripts/ci/write-flat-apt-release.py`, `scripts/ci/sign-apt-index.sh`, `setup-apt.sh`, `apt/opencode-termux.gpg` | flat repo on GitHub Releases |
| Pinned versions | `supply-chain-lock.json`, `scripts/ocver.py` | no hardcoded versions |
| Release notes | `.release/v<version>.md`, `.release/v<version>-highlights.md` | first five bullets become the TUI banner |
| Build and patch rationale | `docs/native-v2-build.md` | what is patched and why |
| APT runbook | `docs/apt-repository.md` | repo setup, key, failure modes |

## CONVENTIONS
- Shell scripts use `set -euo pipefail` and fail fast on missing binaries or files.
- Build scripts read versions from `supply-chain-lock.json`; never hardcode them.
- The launcher template lives at `packing/launcher/opencode`; the deb is assembled by `scripts/ci/package-release-bundle.sh`.
- Patch scripts must be idempotent, and must replace source before `Bun.build`.

## ANTI-PATTERNS
- Do not use musl/proot as the Termux runtime path.
- Do not add 32-bit targets; 32-bit Bun builds fail.
- Do not re-enable fff on Android; its bionic build segfaults the server.
- Do not edit generated outputs (`artifacts/`, versioned `.deb` / `.tar.gz`).
- Do not run staging scripts against shared or wrong prefixes; cleanup uses `rm -rf`.

## COMMANDS
```bash
VER="$(python3 scripts/ocver.py current)"
REV="$(python3 scripts/ocver.py revision)"
bash scripts/ci/build-opencode-bundle.sh
bash scripts/ci/package-release-bundle.sh "artifacts/bundle/$VER" "$VER" artifacts/release "$REV"

./tests/run.sh
python3 scripts/ocver.py current
git push origin "$(python3 scripts/ocver.py tag)"
```

## NOTES
- Update this map and `docs/README.md` when workflow-critical files move.
