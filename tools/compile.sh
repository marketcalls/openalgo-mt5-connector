#!/usr/bin/env bash
# Compile one or more .mq5 files with MetaEditor against this repo's MQL5 folder.
# Usage: tools/compile.sh path/to/File.mq5 [more.mq5 ...]
# Prints errors and warnings for each file and exits non-zero if any file has errors.
# Set METAEDITOR to override the MetaEditor64.exe location.
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"
ME="${METAEDITOR:-}"
if [ -z "$ME" ]; then
  for c in "/c/Program Files/STARTRADER Financial MetaTrader 5/MetaEditor64.exe" \
           "/c/Program Files/MetaTrader 5/MetaEditor64.exe"; do
    [ -f "$c" ] && ME="$c" && break
  done
fi
[ -f "$ME" ] || { echo "MetaEditor64.exe not found; set METAEDITOR"; exit 2; }
LOCK="$REPO/.compile.lock"
# MetaEditor is not safe to run concurrently: serialize with a directory lock.
for i in $(seq 1 600); do mkdir "$LOCK" 2>/dev/null && break; sleep 1; done
trap 'rmdir "$LOCK" 2>/dev/null' EXIT
ORIG="$PWD"
cd "$REPO" || exit 2
INC="$(cygpath -w "$REPO/MQL5")"
fail=0
for f in "$@"; do
  # Resolve relative paths against the caller's directory, not the repo root.
  case "$f" in /*|[A-Za-z]:*) p="$f" ;; *) p="$ORIG/$f" ;; esac
  abs="$(cd "$(dirname "$p")" && pwd)/$(basename "$p")"
  win="$(cygpath -w "$abs")"
  log="$REPO/.compile-$(basename "$f" .mq5).log"
  rm -f "$log"
  "$ME" /compile:"$win" /inc:"$INC" /log:"$(cygpath -w "$log")" >/dev/null 2>&1
  if [ ! -f "$log" ]; then echo "== $f: no log produced (MetaEditor did not run)"; fail=1; continue; fi
  out="$(iconv -f UTF-16LE -t UTF-8 "$log" | tr -d '\r' | sed 's/^\xEF\xBB\xBF//')"
  echo "== $f"
  echo "$out" | grep -E " : (error|warning) " | OA_P="$(cygpath -w "$REPO")\\" awk '{ p = ENVIRON["OA_P"]; if (index($0, p) == 1) $0 = substr($0, length(p) + 1); print }'
  res="$(echo "$out" | grep -E '^Result:')"
  echo "$res"
  rm -f "$log"
  echo "$res" | grep -qE '^Result: 0 errors' || fail=1
done
exit $fail
