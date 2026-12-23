#!/usr/bin/env bats
# Unit tests for scripts/patch-fff-android.py: fff's bionic build segfaults the
# server on Android, so the patch excludes android from upstream's fff default.

load '../lib/helper'

setup() {
	make_tmpdir
	PATCHER="$(script_path scripts/patch-fff-android.py)"
	SRC_DIR="$TEST_TMPDIR/packages/cli/src"
	mkdir -p "$SRC_DIR"
	SRC="$SRC_DIR/server-process.ts"
	cat > "$SRC" <<'EOF'
            fff:
              process.env.OPENCODE_DISABLE_FFF === undefined
                ? process.platform !== "win32"
                : !truthy(process.env.OPENCODE_DISABLE_FFF),
EOF
}

teardown() {
	clean_tmpdir
}

@test "adds android to the fff exclusion" {
	run python3 "$PATCHER" "$TEST_TMPDIR"
	[ "$status" -eq 0 ]
	run grep -F 'process.platform !== "win32" && process.platform !== "android"' "$SRC"
	[ "$status" -eq 0 ]
}

@test "is idempotent" {
	run python3 "$PATCHER" "$TEST_TMPDIR"
	[ "$status" -eq 0 ]
	before="$(sha256sum "$SRC")"
	run python3 "$PATCHER" "$TEST_TMPDIR"
	[ "$status" -eq 0 ]
	[ "$(sha256sum "$SRC")" = "$before" ]
	[[ "$output" == *"already applied"* ]]
}

@test "fails when the source tree has no server-process.ts" {
	rm -rf "$TEST_TMPDIR/packages"
	run python3 "$PATCHER" "$TEST_TMPDIR"
	[ "$status" -ne 0 ]
	[[ "$output" == *"expected one server-process.ts"* ]]
}

@test "fails when the fff default changed upstream" {
	sed -i 's/process.platform !== "win32"/process.platform !== "windows"/' "$SRC"
	run python3 "$PATCHER" "$TEST_TMPDIR"
	[ "$status" -ne 0 ]
	[[ "$output" == *"fff default changed upstream"* ]]
}
