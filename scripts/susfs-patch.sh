#!/usr/bin/env bash
# Apply the SUSFS kernel patch (50_add_susfs_in_gki-android12-5.10.patch).
#
# The patch is written against the stock 5.10 scripts/kallsyms.c. This tree carries the
# token-indexed kallsyms backport, so the patch's first kallsyms hunk (the global flag and
# the usage string) no longer finds its context. The remaining kallsyms hunks apply fine,
# so apply with rejects allowed, make sure nothing else was rejected, and add the two
# missing pieces by hand.
#
#   usage: susfs-patch.sh <patch file>     (run from the kernel tree root)
#   stdout: "plain" if the patch applied as-is, "ported" if the kallsyms hunk was fixed up
set -uo pipefail

PATCH="$(realpath "$1")"
F=scripts/kallsyms.c

BEFORE=$(mktemp); AFTER=$(mktemp)
find . -name '*.rej' -not -path './.git/*' | sort > "$BEFORE"

patch -p1 --batch --no-backup-if-mismatch < "$PATCH"
RC=$?

find . -name '*.rej' -not -path './.git/*' | sort > "$AFTER"
NEW=$(comm -13 "$BEFORE" "$AFTER" | tr '\n' ' ')
rm -f "$BEFORE" "$AFTER"

if [[ $RC -eq 0 ]]; then
  echo plain
  exit 0
fi

# Only scripts/kallsyms.c is allowed to have new rejects.
if [[ "$NEW" != "./scripts/kallsyms.c.rej " ]]; then
  echo "::error::SUSFS: patch left rejects outside ${F}: ${NEW:-none}"
  for r in $NEW; do echo "--- $r"; cat "$r"; done
  exit 1
fi
if [[ $(grep -c '^@@' "$F.rej") -ne 1 ]] || ! grep -q '^+static int ksu_susfs_symbol_hide;' "$F.rej"; then
  echo "::error::SUSFS: ${F} rejected more than the known flag/usage hunk"
  cat "$F.rej"
  exit 1
fi

if ! grep -q '^static int ksu_susfs_symbol_hide;' "$F"; then
  if grep -q '^static unsigned char best_table_len\[256\];' "$F"; then
    sed -i '/^static unsigned char best_table_len\[256\];$/a\\nstatic int ksu_susfs_symbol_hide;' "$F"
  elif grep -q '^static int token_profit\[0x10000\];' "$F"; then
    sed -i '/^static int token_profit\[0x10000\];$/a\\nstatic int ksu_susfs_symbol_hide;' "$F"
  fi
fi
sed -i 's/\[--base-relative\] < in.map > out.S/[--base-relative] [--ksu-susfs-symbol-hide] < in.map > out.S/' "$F"
rm -f "$F.rej"

ok=1
grep -q '^static int ksu_susfs_symbol_hide;' "$F" || { echo "::error::SUSFS: could not add the ksu_susfs_symbol_hide flag to ${F}"; ok=0; }
grep -q '\[--ksu-susfs-symbol-hide\]' "$F"       || { echo "::error::SUSFS: could not update the usage string in ${F}"; ok=0; }
grep -q '"--ksu-susfs-symbol-hide"' "$F"         || { echo "::error::SUSFS: ${F} does not parse --ksu-susfs-symbol-hide"; ok=0; }
[[ $ok -eq 1 ]] || exit 1

echo "==> SUSFS: ${F} carries the token-indexed kallsyms backport; added the flag and usage string the patch could not place"
echo ported
