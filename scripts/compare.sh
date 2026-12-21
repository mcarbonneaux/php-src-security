#!/bin/bash
#
# Compares the generated files of a tarball with those of the reference
# php.net release, and prints a markdown report.
#
# Usage: compare.sh <tarball.tar.xz> <reference.tar.xz>
#
# A generated file can only be identical when the sources it is generated
# from are unchanged since the reference release: the report says so.
#
set -euo pipefail

ours=$(mktemp -d) ref=$(mktemp -d)
trap 'rm -rf "$ours" "$ref"' EXIT
tar xJf "$1" -C "$ours" --strip-components=1
tar xJf "$2" -C "$ref" --strip-components=1

# generated file: its sources
generated=(
  "configure:configure.ac configure.in acinclude.m4 build/*.m4 */*/config*.m4 sapi/*/config*.m4 Zend/*.m4"
  "main/php_config.h.in:configure.ac configure.in acinclude.m4 build/*.m4 */*/config*.m4 sapi/*/config*.m4 Zend/*.m4"
  "Zend/zend_language_parser.c:Zend/zend_language_parser.y"
  "Zend/zend_language_parser.h:Zend/zend_language_parser.y"
  "Zend/zend_ini_parser.c:Zend/zend_ini_parser.y"
  "Zend/zend_ini_parser.h:Zend/zend_ini_parser.y"
  "Zend/zend_language_scanner.c:Zend/zend_language_scanner.l"
  "Zend/zend_ini_scanner.c:Zend/zend_ini_scanner.l"
  "ext/json/json_parser.tab.c:ext/json/json_parser.y"
  "ext/json/json_scanner.c:ext/json/json_scanner.re"
  "ext/standard/var_unserializer.c:ext/standard/var_unserializer.re"
  "ext/standard/url_scanner_ex.c:ext/standard/url_scanner_ex.re"
  "ext/pdo/pdo_sql_parser.c:ext/pdo/pdo_sql_parser.re"
  "ext/phar/phar_path_check.c:ext/phar/phar_path_check.re"
  "ext/date/lib/parse_date.c:ext/date/lib/parse_date.re"
  "ext/date/lib/parse_iso_intervals.c:ext/date/lib/parse_iso_intervals.re"
  "sapi/phpdbg/phpdbg_lexer.c:sapi/phpdbg/phpdbg_lexer.l"
  "sapi/phpdbg/phpdbg_parser.c:sapi/phpdbg/phpdbg_parser.y"
  "pear/install-pear-nozlib.phar:"
)

echo "| Generated file | Result | Sources since reference |"
echo "|---|---|---|"
for entry in "${generated[@]}"; do
  file=${entry%%:*} sources=${entry#*:}
  [ -e "$ours/$file" ] || [ -e "$ref/$file" ] || continue
  if [ ! -e "$ours/$file" ]; then result="missing"
  elif [ ! -e "$ref/$file" ]; then result="not in reference"
  elif cmp -s "$ours/$file" "$ref/$file"; then result="identical"
  else result="differs"
  fi
  changed=""
  for pattern in $sources; do
    for s in $(cd "$ours" && compgen -G "$pattern" || true); do
      cmp -s "$ours/$s" "$ref/$s" 2>/dev/null || changed="$changed $s"
    done
  done
  if [ -z "$sources" ]; then changed="-"
  elif [ -z "$changed" ]; then changed="unchanged"
  else changed="changed:$(echo "$changed" | tr ' ' '\n' | sort -u | head -5 | tr '\n' ' ')"
  fi
  echo "| \`$file\` | $result | $changed |"
done
