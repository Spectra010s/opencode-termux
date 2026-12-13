#!/bin/sh
set -eu

repo=Spectra010s/opencode-termux
# No arguments: use whatever GitHub reports as the latest release. With
# --version, pin an exact tag instead.
base_url="https://github.com/$repo/releases/latest/download"
requested_version=
if [ "$#" -gt 0 ]; then
  [ "$#" -eq 2 ] && [ "$1" = --version ] || { echo 'Usage: install.sh [--version X.Y.Z[-N]]' >&2; exit 2; }
  base=${2%%-*}
  case "$2" in
    *-*) case "${2#*-}" in ''|*[!0-9]*|0*) echo 'Invalid package revision.' >&2; exit 2 ;; esac ;;
  esac
  case "$base" in
    *[!0-9.]*|.*|*..*|*.) echo 'Invalid release version.' >&2; exit 2 ;;
  esac
  printf '%s\n' "$base" | awk -F. 'NF == 3 && $1 != "" && $2 != "" && $3 != "" { ok = 1 } END { exit !ok }' || { echo 'Invalid release version.' >&2; exit 2; }
  requested_version=$base
  base_url="https://github.com/$repo/releases/download/v$2"
fi

prefix=${PREFIX:-/data/data/com.termux/files/usr}
lib_dir=$prefix/lib/opencode
launcher=$prefix/bin/opencode

for tool in curl sha256sum tar sed mktemp install rm uname getprop awk; do
  command -v "$tool" >/dev/null 2>&1 || { printf 'Missing command: %s\n' "$tool" >&2; exit 1; }
done

# The release ships one tarball per 64-bit Android architecture.
case "$(uname -m)" in
  aarch64|x86_64) arch=$(uname -m) ;;
  *) echo 'This release requires Android aarch64 or x86_64.' >&2; exit 1 ;;
esac
android_api=$(getprop ro.build.version.sdk)
case "$android_api" in
  ''|*[!0-9]*) echo 'Could not detect Android API level.' >&2; exit 1 ;;
esac
[ "$android_api" -ge 28 ] || { echo 'This release requires Android API 28 or newer.' >&2; exit 1; }

# bun, ripgrep and libc++ are real dependencies now (same set as the deb `Depends`).
missing=
command -v bun >/dev/null 2>&1 || missing="$missing bun"
command -v rg >/dev/null 2>&1 || missing="$missing ripgrep"
# libc++ has no binary on PATH; the renderer links against its shared library.
[ -e "$prefix/lib/libc++_shared.so" ] || missing="$missing libc++"
if [ -n "$missing" ]; then
  if [ "${OPENCODE_INSTALL_DEPS:-1}" = 0 ] || ! command -v pkg >/dev/null 2>&1; then
    printf 'opencode needs:%s\n' "$missing" >&2
    printf 'Install them with: pkg install%s\n' "$missing" >&2
    exit 1
  fi
  printf 'Installing dependencies:%s\n' "$missing"
  # shellcheck disable=SC2086 # the list is word-split into pkg arguments
  pkg install -y $missing || {
    printf 'Could not install:%s\n' "$missing" >&2
    printf 'Run it yourself: pkg install%s\n' "$missing" >&2
    exit 1
  }
  # pkg can report success while the binary lands somewhere off PATH.
  for tool in bun rg; do
    command -v "$tool" >/dev/null 2>&1 || {
      printf 'Installed but not on PATH: %s\n' "$tool" >&2
      exit 1
    }
  done
fi

if command -v dpkg-query >/dev/null 2>&1 &&
  dpkg-query -S "$launcher" 2>/dev/null | grep -q '^opencode:'; then
  echo 'opencode is installed as a package; upgrade it with: pkg upgrade opencode' >&2
  exit 1
fi

temporary_dir=$(mktemp -d)
trap 'rm -rf -- "$temporary_dir"' EXIT HUP INT TERM

curl -fL --retry 3 -o "$temporary_dir/SHA256SUMS" "$base_url/SHA256SUMS"
archive=$(awk -v a="$arch" '$2 ~ "^opencode-[0-9]+(\.[0-9]+)*-android-" a "\.tar\.gz$" { print $2; exit }' "$temporary_dir/SHA256SUMS")
[ -n "$archive" ] || { echo 'Release bundle asset is missing from SHA256SUMS.' >&2; exit 1; }
# The tarball is named after the version; the revision only moves the tag.
version=${archive#opencode-}
version=${version%%-*}
if [ -n "$requested_version" ] && [ "$archive" != "opencode-$requested_version-android-$arch.tar.gz" ]; then
  echo "Release $requested_version has no matching bundle asset." >&2
  exit 1
fi
curl -fL --retry 3 -o "$temporary_dir/$archive" "$base_url/$archive"
checksum_line=$(awk -v name="$archive" '$2 == name && length($1) == 64 { print }' "$temporary_dir/SHA256SUMS")
[ -n "$checksum_line" ] || { echo 'Release checksum for archive is missing.' >&2; exit 1; }
[ "$(printf '%s\n' "$checksum_line" | awk 'END { print NR }')" -eq 1 ] || { echo 'Release archive checksum is ambiguous.' >&2; exit 1; }
printf '%s\n' "$checksum_line" | (cd "$temporary_dir" && sha256sum -c -)

tar -xzf "$temporary_dir/$archive" -C "$temporary_dir" bin lib

# The bundle is built against @TERMUX_PREFIX@ so one artefact fits every
# Termux prefix; point it at this device's prefix before installing.
find "$temporary_dir/lib" -type f -name '*.js' -exec \
  sed -i "s|@TERMUX_PREFIX@/lib/opencode|$lib_dir|g" {} +
if grep -rlq '@TERMUX_PREFIX@' "$temporary_dir/lib"; then
  echo 'Release bundle contains an unexpected placeholder path.' >&2
  exit 1
fi

# The launcher is a template too; materialize-bundle.sh stamps it for the deb,
# and the curl path has to do the same.
sed -i "s|__OPENCODE_VERSION__|$version|g" "$temporary_dir/bin/opencode"
if grep -q '__OPENCODE_VERSION__' "$temporary_dir/bin/opencode"; then
  echo 'Release launcher contains an unexpected version placeholder.' >&2
  exit 1
fi

mkdir -p "$prefix/lib" "$prefix/bin"
rm -rf "$lib_dir"
mv "$temporary_dir/lib/opencode" "$lib_dir"
install -m 755 "$temporary_dir/bin/opencode" "$launcher.new.$$"
mv -f "$launcher.new.$$" "$launcher"

# 2.2.6 and earlier installed a standalone binary here; two `opencode`
# commands would resolve by PATH order.
legacy=$HOME/.local/bin/opencode
if [ -f "$legacy" ]; then
  rm -f "$legacy"
  printf 'Removed the previous install: %s\n' "$legacy"
fi

printf 'Installed: %s\n' "$launcher"
printf 'Run: opencode\n'
