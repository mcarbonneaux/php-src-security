#!/bin/bash
#
# Builds the generator tools (autoconf, bison, re2c) at the exact versions
# used for an official PHP release, into a prefix.
#
# Usage: build-tools.sh <prefix> <autoconf-version> <bison-version> <re2c-version|->
#
# An autoconf version like 2.69+debian-2.69-14 means upstream autoconf 2.69
# with the patches of the Debian package 2.69-14 (some PHP releases were
# made with it: its configure has a --runstatedir option).
#
set -euo pipefail

prefix=$1 autoconf_version=$2 bison_version=$3 re2c_version=$4

declare -A SHA256=(
  [autoconf-2.67.tar.xz]=80c6bda1dd6ab04510d42f594c69a06f98dc5e589683b03c11abd89270502ac1
  [autoconf-2.69.tar.xz]=64ebcec9f8ac5b2487125a86a7760d2591ac9e1d3dbd59489633f9de62a57684
  [autoconf-2.71.tar.xz]=f14c83cfebcc9427f2c3cea7258bd90df972d92eb26752da4ddad81c87a0faa4
  [autoconf_2.69-14.debian.tar.xz]=156bbeaeeb8a9c5cdd7d482a7d85c05c2050456959656c3b7f5f0b062dbe6f9e
  [autoconf-2.72.tar.xz]=ba885c1319578d6c94d46e9b0dceb4014caafe2490e437a0dbca3f270a223f5a
  [bison-2.4.1.tar.gz]=6233f763693a3620944ce937a791650867597f542124b6e063e68ee3e1899397
  [bison-3.0.2.tar.xz]=a2c3e8528bdb50567d6fa26deeb493dc5ccd7e277b865251608a9e43ac928f3c
  [bison-3.0.4.tar.xz]=a72428c7917bdf9fa93cb8181c971b6e22834125848cf1d03ce10b1bb0716fe1
  [bison-3.4.tar.xz]=6f3582cce1bb040fa09cfa238d6ee8643c03c79e34d0d203a7466b8cc1038efa
  [bison-3.8.2.tar.xz]=9bba0214ccf7f1079c5d59210045227bcf619519840ebfa80cd3849cff5a5bf2
  [re2c-0.13.5.tar.gz]=f3a995139af475e80a30207d02728b1e0065b0caade7375e974cb1b14861668c
  [re2c-0.16.tar.gz]=48c12564297641cceb5ff05aead57f28118db6277f31e2262437feba89069e84
  [re2c-3.0.tar.xz]=b3babbbb1461e13fe22c630a40c43885efcfbbbb585830c6f4c0d791cf82ba0b
  [re2c-4.1.tar.xz]=cd7d9bbadb3f04f20da25e20e155655de57beef48e0807266938069f0e322e8b
)

GNU_MIRRORS="https://ftp.gnu.org/gnu https://mirrors.kernel.org/gnu https://ftpmirror.gnu.org"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
jobs=$(nproc 2>/dev/null || echo 2)

# fetch <file> <url>...: download the first URL that works and check its sha256.
fetch() {
  local file=$1; shift
  local sum=${SHA256[$file]:-}
  if [ -z "$sum" ]; then
    echo "build-tools: no known sha256 for $file, add it to $0" >&2
    exit 1
  fi
  for url in "$@"; do
    if curl -fsSL --retry 3 --retry-all-errors -o "$work/$file" "$url"; then
      echo "$sum  $work/$file" | sha256sum -c - >&2
      return 0
    fi
  done
  echo "build-tools: cannot download $file" >&2
  exit 1
}

gnu_urls() {
  local path=$1 m
  for m in $GNU_MIRRORS; do echo "$m/$path"; done
}

# build <archive> <configure options>...  (MAKE_JOBS overrides the parallelism,
# DEBIAN_PATCHES names a Debian *.debian.tar.xz whose patch series is applied)
build() {
  local archive=$1; shift
  local make_jobs=${MAKE_JOBS:-$jobs}
  local dir=${archive%.tar.*}
  tar xf "$work/$archive" -C "$work"
  (
    cd "$work/$dir"
    if [ -n "${DEBIAN_PATCHES:-}" ]; then
      tar xJf "$work/$DEBIAN_PATCHES"
      while read -r p; do
        case $p in ''|'#'*) continue ;; esac
        patch -p1 --no-backup-if-mismatch < "debian/patches/$p" > /dev/null
      done < debian/patches/series
    fi
    # Old gnulib (bison 3.0.x) does not build with glibc >= 2.28: apply the
    # usual fix (as in Linux From Scratch) when that code is present.
    if [ -f lib/stdio-impl.h ] && grep -q '_IO_ftrylockfile' lib/*.c 2>/dev/null; then
      sed -i 's/IO_ftrylockfile/IO_EOF_SEEN/' lib/*.c
      echo '#define _IO_IN_BACKUP 0x100' >> lib/stdio-impl.h
    fi
    ./configure --prefix="$prefix" "$@" > "$work/$dir.configure.log" 2>&1 \
      || { tail -50 "$work/$dir.configure.log"; exit 1; }
    # MAKEINFO=true: the manuals are not needed (and Debian patches need a newer texinfo).
    make -j"$make_jobs" MAKEINFO=true > "$work/$dir.make.log" 2>&1 \
      || { tail -50 "$work/$dir.make.log"; exit 1; }
    make install MAKEINFO=true > "$work/$dir.install.log" 2>&1 \
      || { tail -50 "$work/$dir.install.log"; exit 1; }
  )
}

mkdir -p "$prefix"
export PATH="$prefix/bin:$PATH"

debian_patches=
case $autoconf_version in
  *+debian-*)
    debian_patches=autoconf_${autoconf_version#*+debian-}.debian.tar.xz
    autoconf_version=${autoconf_version%%+*}
    fetch "$debian_patches" \
      "https://deb.debian.org/debian/pool/main/a/autoconf/$debian_patches" \
      "https://snapshot.debian.org/archive/debian/20240101T000000Z/pool/main/a/autoconf/$debian_patches"
    ;;
esac
f=autoconf-$autoconf_version.tar.xz
# shellcheck disable=SC2046
fetch "$f" $(gnu_urls "autoconf/$f")
DEBIAN_PATCHES=$debian_patches build "$f"

case $bison_version in
  2.*) f=bison-$bison_version.tar.gz ;;
  *)   f=bison-$bison_version.tar.xz ;;
esac
# shellcheck disable=SC2046
fetch "$f" $(gnu_urls "bison/$f")
# bison 3.4's examples have a race with parallel make.
MAKE_JOBS=1 build "$f" --disable-nls

if [ "$re2c_version" != "-" ]; then
  case $re2c_version in
    0.13.*)
      f=re2c-$re2c_version.tar.gz
      fetch "$f" "https://downloads.sourceforge.net/project/re2c/old/$f" ;;
    0.*)
      f=re2c-$re2c_version.tar.gz
      fetch "$f" "https://github.com/skvadrik/re2c/releases/download/$re2c_version/$f" ;;
    *)
      f=re2c-$re2c_version.tar.xz
      fetch "$f" "https://github.com/skvadrik/re2c/releases/download/$re2c_version/$f" ;;
  esac
  build "$f" --disable-docs --disable-benchmarks
fi

"$prefix/bin/autoconf" --version | head -1
"$prefix/bin/bison" --version | head -1
if [ "$re2c_version" != "-" ]; then "$prefix/bin/re2c" --version || true; fi  # re2c 0.13 exits 2
