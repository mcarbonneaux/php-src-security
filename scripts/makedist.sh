#!/bin/bash
#
# Runs the makedist script of a php-src checkout and collects the tarballs.
#
# Usage: makedist.sh <php-src checkout> <output dir> <package name> <pear phar>
#
# - <package name> is php-<version>[...]; a local tag of that name is put
#   on HEAD, as makedist packages a tag and uses its name as archive prefix.
# - <pear phar> is served instead of the download from pear.php.net, so the
#   tarball carries the same install-pear-nozlib.phar as the reference release.
# - the generator tools (autoconf, bison, re2c) must already be in PATH.
#
set -euo pipefail

src=$(cd "$1" && pwd)
mkdir -p "$2"
out=$(cd "$2" && pwd)
name=$3
phar=$(cd "$(dirname "$4")" && pwd)/$(basename "$4")

# makedist fetches the PEAR phar with wget: serve the reference one.
shim=$(mktemp -d)
trap 'rm -rf "$shim"' EXIT
real_wget=$(command -v wget || true)
cat > "$shim/wget" <<EOF
#!/bin/sh
case "\$*" in
  *install-pear-nozlib.phar*) mkdir -p pear && cp "$phar" pear/install-pear-nozlib.phar ;;
  *) exec ${real_wget:-false} "\$@" ;;
esac
EOF
chmod +x "$shim/wget"
export PATH="$shim:$PATH"

if [ "$(git -C "$src" rev-parse -q --verify "refs/tags/$name^{commit}" || true)" != "$(git -C "$src" rev-parse HEAD)" ]; then
  git -C "$src" tag -f "$name" HEAD
fi

if [ -f "$src/scripts/dev/makedist" ]; then
  # PHP >= 7.4: makedist <tree-ish>, archives written in the source root.
  (cd "$src" && bash scripts/dev/makedist "$name")
  mv "$src/$name".tar.gz "$src/$name".tar.bz2 "$src/$name".tar.xz "$out/"
  rm -f "$src/$name".tar
elif [ -f "$src/makedist" ]; then
  # PHP <= 7.3: makedist <version>, exports tag php-<version> from $PHPROOT,
  # archives written in the current directory.
  (cd "$out" && PHPROOT="$src" bash "$src/makedist" "${name#php-}")
else
  echo "makedist.sh: no makedist script in $src" >&2
  exit 1
fi

ls -la "$out"
