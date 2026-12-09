#!/usr/bin/env bash
# check_all.sh — every gate, one command. Each self-check's sections run
# apart (tools/schedule.sh), so no suite or long section hides behind another.
set -uo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT"
OUT=$(mktemp -d "${TMPDIR:-/tmp}/check-all.XXXXXX") || exit 2
trap 'rm -rf "$OUT"' EXIT
M=$OUT/manifest
printf '13\tprivacy\tbash privacy/privacy_scan.sh --self-test\n' > "$M"
# every commit and tag as the push door reads them: a scanner or list change
# re-reads them all, and a shallow clone holds only some of them
h='bash privacy/privacy_scan.sh --commits HEAD && bash privacy/privacy_scan.sh --tags'
[ "$(git rev-parse --is-shallow-repository 2>/dev/null)" != true ] \
  || h='echo "this clone is shallow, so part of the history is not here to read: git fetch --unshallow"; false'
printf '1\tprivacy:history\t%s\n' "$h" >> "$M"
printf '1\tcaps\tbash tools/check_caps.sh --self-test && bash tools/check_caps.sh\n' >> "$M"
printf '1\ttools:scheduler\tbash tools/schedule.sh --self-test\n' >> "$M"
printf '3\tcontract\tbash contract/self-check.sh\n' >> "$M"
printf '1\treport\tbash report.sh --self-test\n' >> "$M"
printf '2\tmonitor\tbash monitor.sh --self-test\n' >> "$M"
for suite in runner/self-check.sh planning-workflow/self-check.sh delivery-workflow/self-check.sh; do
  bash "$ROOT/$suite" --manifest >> "$M" || exit 2
done
bash "$ROOT/tools/schedule.sh" "$M"; rc=$?
# a clone that would let a private name into a commit says so, last, where it
# is read; CI makes no commits of its own
if [ -z "${CI:-}" ]; then
  [ "$(git config core.hooksPath)" = .githooks ] \
    || echo "check_all: the git hooks are off in this clone, so no commit is scanned for private names: git config core.hooksPath .githooks"
  : > "$OUT/empty"; out=$(bash privacy/privacy_scan.sh "$OUT/empty" 2>&1)
  [[ $out != *"no local denylist"* ]] \
    || echo "check_all: no list of your private words was found: put them in .privacy-denylist at the repository's root, or in ~/.config/workflows/privacy-denylist"
fi
rm -rf "$OUT"; trap - EXIT
exit "$rc"
