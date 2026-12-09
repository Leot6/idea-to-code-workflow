#!/usr/bin/env bash
# schedule.sh — run independent commands longest-first, bounded by the cores
# available now. Manifest: estimated seconds <TAB> name <TAB> shell command.
# CHECK_JOBS may lower, never raise, that bound. Every command gets its own
# process and log; a failure never hides the rest.
set -uo pipefail
export LC_ALL=C

run() {
  local manifest=$1 cores jobs total next=0 running=0 i weight name cmd rc secs finished
  cores=$(getconf _NPROCESSORS_ONLN 2>/dev/null || printf '1\n')
  case $cores in ''|*[!0-9]*) cores=1 ;; esac
  jobs=${CHECK_JOBS:-$cores}
  case $jobs in ''|*[!0-9]*) echo "schedule: CHECK_JOBS must be a positive integer" >&2; return 2 ;; esac
  [ "$jobs" -ge 1 ] || jobs=1
  [ "$jobs" -le "$cores" ] || jobs=$cores
  [ -f "$manifest" ] || { echo "schedule: no such manifest: $manifest" >&2; return 2; }
  OUT=$(mktemp -d "${TMPDIR:-/tmp}/workflow-schedule.XXXXXX") || return 2
  trap 'for p in $(jobs -pr); do pkill -P "$p" 2>/dev/null; kill "$p" 2>/dev/null; done; rm -rf "$OUT"' EXIT
  mapfile -t ROWS < <(sort -t $'\t' -k1,1nr "$manifest") || return 2
  total=${#ROWS[@]}; declare -A ACTIVE=() SHOWN=()
  echo "schedule: $total sections, $jobs at once ($cores available)"
  while [ "$next" -lt "$total" ] || [ "$running" -gt 0 ]; do
    while [ "$next" -lt "$total" ] && [ "$running" -lt "$jobs" ]; do
      IFS=$'\t' read -r weight name cmd <<< "${ROWS[$next]}"
      if [ -z "$weight" ] || [ -z "$name" ] || [ -z "$cmd" ]; then echo "schedule: malformed row $((next + 1))" >&2; return 2; fi
      ACTIVE[$next]=$name
      ( s=$SECONDS; bash -c "$cmd" > "$OUT/$next.log" 2>&1; rc=$?
        printf '%s %s\n' "$rc" "$((SECONDS - s))" > "$OUT/$next.tmp" && mv "$OUT/$next.tmp" "$OUT/$next.rc" ) &
      next=$((next + 1)); running=$((running + 1))
    done
    finished=0
    for i in "${!ACTIVE[@]}"; do
      [ -z "${SHOWN[$i]:-}" ] && [ -f "$OUT/$i.rc" ] || continue
      SHOWN[$i]=1; running=$((running - 1)); finished=1
      read -r rc secs < "$OUT/$i.rc"
      echo "== ${ACTIVE[$i]} =="; cat "$OUT/$i.log"
      if [ "$rc" -eq 0 ]; then echo "== ${ACTIVE[$i]}: PASS, ${secs}s =="; else echo "== ${ACTIVE[$i]}: FAIL, ${secs}s =="; fi
      # on GitHub an ::error:: line is an annotation, shown on the run's page
      # to anyone, while its log needs a sign-in: the section and its first five
      # failed cases, escaped as GitHub's own toolkit escapes a message
      [ "$rc" -eq 0 ] || [ -z "${GITHUB_ACTIONS:-}" ] || awk -v n="${ACTIVE[$i]}" '
        /^ *FAIL / { sub(/^ */, ""); gsub(/%/, "%25"); gsub(/\r/, "%0D"); m = m "%0A" $0; if (++k == 5) exit }
        END { print "::error::" n ": FAIL" m }' "$OUT/$i.log"
    done
    [ "$finished" -eq 1 ] || [ "$running" -eq 0 ] || sleep 0.1
  done
  wait
  for i in "${!ACTIVE[@]}"; do read -r rc secs < "$OUT/$i.rc"; [ "$rc" -eq 0 ] || return 1; done
  echo "schedule: every section green"
}

self_test() {
  local T rc fails=0
  T=$(mktemp -d "${TMPDIR:-/tmp}/schedule-test.XXXXXX") || return 2
  cat > "$T/task.sh" <<'EOF'
#!/usr/bin/env bash
T=$1 mode=$2 name=$3
case $mode in
  order) echo "$name" >> "$T/order"; sleep 0.02 ;;
  # an append is atomic, so the file's order is the order in time: no lock, no shared count
  bound) echo 1 >> "$T/bound"; sleep 0.05; echo -1 >> "$T/bound" ;;
esac
EOF
  chmod +x "$T/task.sh"
  row() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$T/m"; }
  try() { if [ "$1" -eq 0 ]; then echo "  ok   $2"; else echo "  FAIL $2"; fails=$((fails + 1)); fi; }
  mkdir "$T/tmp"
  # a real run is a process of its own, and its scratch goes when it ends
  sched() { ( TMPDIR=$T/tmp; run "$T/m" ) > "$T/result" 2>&1; }
  : > "$T/m"; row 1 short "bash $T/task.sh $T order short"; row 3 long "bash $T/task.sh $T order long"; row 2 middle "bash $T/task.sh $T order middle"
  CHECK_JOBS=1 sched; rc=$?
  [ "$rc" -eq 0 ] && [ "$(cat "$T/order")" = $'long\nmiddle\nshort' ]; try "$?" "longest runs first"
  : > "$T/m"; for n in 1 2 3 4 5 6; do row 1 "task$n" "bash $T/task.sh $T bound task$n"; done
  CHECK_JOBS=2 sched; rc=$?
  [ "$rc" -eq 0 ] && awk '{ n += $1; if (n > 2) over = 1 } END { exit over }' "$T/bound"; try "$?" "at most CHECK_JOBS commands overlap"
  : > "$T/m"; row 1 failing 'printf "  FAIL 1 at 100%%\r\n"; for c in 2 3 4 5 6; do echo "  FAIL $c"; done; exit 7'; row 2 completed "touch $T/completed"
  GITHUB_ACTIONS=true sched; rc=$?
  [ "$rc" -eq 1 ] && [ -e "$T/completed" ] && grep -q '== failing: FAIL' "$T/result"; try "$?" "a failure is reported without hiding the rest"
  [ "$(grep '^::error::' "$T/result")" = '::error::failing: FAIL%0AFAIL 1 at 100%25%0D%0AFAIL 2%0AFAIL 3%0AFAIL 4%0AFAIL 5' ]
  try "$?" "on GitHub the failed section alone is annotated, with its first five failed cases, escaped"
  [ -z "$(ls "$T/tmp")" ]; try "$?" "a run leaves no scratch behind"
  printf '%s\n' 'SECTIONS=(a b); . "$1/section.sh"; section_cli t --section a' 'if section a; then : $(( < 1 )); fi; section_end' \
    'if section b; then :; fi; section_end' section_ended > "$T/suite.sh"
  bash "$T/suite.sh" "$(dirname "${BASH_SOURCE[0]}")" > "$T/result" 2>&1; [ "$?" -eq 1 ] && grep -q 'FAIL section a ' "$T/result"; try "$?" "a suite whose selected section an error stopped before its end fails, naming it"
  if [ "$fails" -eq 0 ]; then rm -rf "$T"; else echo "self-test scratch: $T"; fi
  echo "summary: $((6 - fails)) passed, $fails failed"
  [ "$fails" -eq 0 ]
}

case ${1:-} in
  --self-test) self_test ;;
  *) run "${1:?usage: schedule.sh <manifest> | schedule.sh --self-test}" ;;
esac
