#!/usr/bin/env bash
# lib.sh — what delivery's programs share. Sourced, never run.
# The formats are protocol.md's "What a program reads". A run reads topic.kv
# only through the copy launch made of it, delivery/topic.kv.
WF_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
. "$WF_ROOT/contract/lib.sh"
. "$WF_ROOT/runner/lib/platform.sh"            # on macOS: the runner's stand-in for timeout

# complete <file> -> its lines that end in a newline: a line still being
# written is not read
complete() {
  [ -s "$1" ] || return 0
  local end; { end=$(tail -c 1 "$1"; echo .); } 2> /dev/null   # the dot keeps the newline a substitution drops
  if [ "$end" = $'\n.' ]; then cat "$1"; else sed '$d' "$1"; fi
}

# snapshot <topic>: KV and KV_ORDER from the run's copy of topic.kv
snapshot() {
  [ -f "$1/delivery/topic.kv" ] || die "no delivery/topic.kv in $1: it is written when the topic is launched"
  kv_load "$1/delivery/topic.kv"
}

cmd_fp() { printf '%s' "$1" | git hash-object --stdin; }   # <command> -> its fingerprint

# A conductor's limits, which a reader of the run shows against its counts
ATTEMPTS=3                                     # fresh sessions per step and launch
FIXES=2                                        # repairs per slice and launch, after a failed check
MAX_REVIEWS=3                                  # reviews per item and generation; after the last, only --accept, amend or redo

# clean <topic> <checkout>: no tracked file changed or staged, and every
# untracked path is one delivery/leftovers lists (what a prepare command or a
# gate leaves in a checkout that holds only committed content)
clean() {
  local out line path
  out=$(git -C "$2" status --porcelain --untracked-files=all 2>/dev/null) || return 1
  [ -n "$out" ] || return 0
  while IFS= read -r line; do
    case $line in
      '?? '*) path=${line#?? }
              [ -f "$1/delivery/leftovers" ] && grep -qxF -- "$path" "$1/delivery/leftovers" || return 1 ;;
      *) return 1 ;;
    esac
  done <<< "$out"
}

# leave <topic> <checkout>: adds the checkout's untracked paths to
# delivery/leftovers; for a checkout that held only committed content
leave() {
  local out
  out=$(git -C "$2" status --porcelain --untracked-files=all 2>/dev/null) || return 1
  { sed -n 's/^?? //p' <<< "$out"
    [ ! -f "$1/delivery/leftovers" ] || cat "$1/delivery/leftovers"
  } | LC_ALL=C sort -u > "$1/delivery/leftovers.tmp.$$" && mv "$1/delivery/leftovers.tmp.$$" "$1/delivery/leftovers"
}

# check_name <topic> -> the name of its temporary checkout, beside the repository
check_name() { printf '%s-%s-check' "$(basename "${KV[repo]}")" "$(basename "$1")"; }

# green <topic> <gate> <commit> <fingerprint> <base>: rc 0 when a record shows
# that gate green on that range: exit code 0, base and HEAD matching before and
# after, the tree clean before and after, the command the one declared now, and,
# for a final gate, the run made in the temporary checkout
green() {
  [ -f "$1/delivery/gates.tsv" ] || return 1
  complete "$1/delivery/gates.tsv" | awk -F'\t' -v g="$2" -v c="$3" -v f="$4" -v b="${5:-}" -v t="/$(check_name "$1")" '
    NF == 12 && $2 == g && $3 == "0" && (b == "" || $5 == b) && $6 == c && $7 == c && $8 == "1" && $9 == "1" && $12 == f && (g !~ /^final[.]/ || substr($10, length($10) - length(t) + 1) == t) { ok = 1; exit }
    END { exit !ok }'
}

# ses_current <session dir>: the runner judged this step done, and its result
# is still the one it fingerprinted then.
ses_current() {
  [ -f "$1/result.kv" ] && [ "$(kvf "$1/outcome.kv" status)" = done ] \
    && [ "$(kvf "$1/outcome.kv" result_fp)" = "$(git hash-object --no-filters -- "$1/result.kv")" ]
}

# role_kv <slice> <role> <key> -> slice.<id>.<role>.<key> if topic.kv sets
# it, else <role>.<key>
role_kv() { local k="slice.$1.$2.$3"; [ -n "${KV[$k]+x}" ] && printf '%s' "${KV[$k]}" || printf '%s' "${KV[$2.$3]:-}"; }

ledger() { # <kind> <slice or -> [<key=value>]... [<free text, last>]
  local row f
  row="$(date +%s)"$'\t'"$1"$'\t'"${2:--}"$'\t'"$(git -C "$CO" rev-parse -q --verify HEAD 2>/dev/null || echo -)"$'\t'"$PLAN"
  shift 2
  for f in "$@"; do row+=$'\t'${f//[$'\t\n']/ }; done
  printf '%s\n' "$row" >> "$TOPIC/delivery/ledger.tsv" \
    || { echo "$PROG: the ledger could not take this row: $row" >&2; exit 30; }
}
# rows_of <kind> [<slice>] -> the ledger's complete rows of that kind
rows_of() { complete "$TOPIC/delivery/ledger.tsv" 2>/dev/null | awk -F'\t' -v k="$1" -v s="${2:-}" '$2 == k && (s == "" || $3 == s)'; }
# live_rows -> complete ledger rows without those of slices, or of the landing, done again since
live_rows() { complete "$TOPIC/delivery/ledger.tsv" 2>/dev/null | awk -F'\t' -v order="$(tr '\n' ' ' < "$TOPIC/plan/order") land" '
  BEGIN { n = split(order, o, " "); for (i = 1; i <= n; i++) pos[o[i]] = i }
  { row[NR] = $0; kd[NR] = $2; sl[NR] = $3
    if ($2 != "redo" && $3 != "-" && $3 != "land" && !($3 in sfirst)) sfirst[$3] = NR }
  $2 == "redo" { cut = ($3 in sfirst) ? sfirst[$3] : 0
    for (i = 1; i < NR; i++) if ((i in row) && (sl[i] == "land" || (sl[i] == "-" && (kd[i] == "adopt" || kd[i] == "ruling")) \
        || (cut && i >= cut && sl[i] != "-") || (!cut && ($3 in pos) && (sl[i] in pos) && pos[sl[i]] >= pos[$3]))) delete row[i]
    for (k in sfirst) if (cut && sfirst[k] >= cut) delete sfirst[k] }
  END { for (i = 1; i <= NR; i++) if (i in row) print row[i] }'; }
field() { printf '%s\n' "$1" | tr '\t' '\n' | sed -n "s/^$2=//p" | sed -n 1p; }   # <row> <key> -> that field's value

HANDED="overloaded operator limit_unknown"   # a step the runner handed back: its session kept, the step still open

# fold_ledger -> where the topic stands, one reading of its ledger as key=value
# lines (protocol.md, "What a program reads"); fold_load puts them in F. A
# program loads them where it decides and never keeps them across rows it writes.
fold_ledger() {
  local order amend="" ids=(); mapfile -t ids 2> /dev/null < "$TOPIC/plan/order"; printf -v order '%s ' "${ids[@]}"; [ ! -e "$TOPIC/plan.amend" ] || amend=1
  complete "$TOPIC/delivery/ledger.tsv" 2>/dev/null | awk -F'\t' -v order="$order" -v handed="$HANDED" -v amend="$amend" '
    function f(k,   i) { for (i = 6; i <= NF; i++) if (index($i, k "=") == 1) return substr($i, length(k) + 2); return "" }
    function opened(x) { return x == "running" || (x != "" && index(" " handed " ", " " x " ")) }
    BEGIN { n = split(order, o, " "); for (i = 1; i <= n; i++) pos[o[i]] = i }
    { row[NR] = $0; any = $0; plan = $5; if ($2 != "redo" && $3 != "-" && $3 != "land" && !($3 in sfirst)) sfirst[$3] = NR } $2 != "launch" { last = $0 } $2 == "launch" { launch = NR }
    $2 == "slice_done" { sd[NR] = $3 } $2 == "landed" { landed = $0 }
    $2 == "redo" { redo = gen = NR; cuts++; why = ""; cut = ($3 in sfirst) ? sfirst[$3] : 0
      for (r in sd) if ((cut && r + 0 >= cut) || (!cut && ($3 in pos) && (sd[r] in pos) && pos[sd[r]] >= pos[$3])) gone[r] = 1
      for (r in gone) delete sd[r]; split("", gone); for (k in sfirst) if (cut && sfirst[k] >= cut) delete sfirst[k] }
    $2 == "park" && f("reason") == "plan_amend" { pw = $NF } $2 == "unpark" && f("reason") == "plan_amend" { gen = NR; cuts++; why = pw }
    $2 ~ /^(start_check|slice_done|rebase_end|adopt|redo|final_gate)$/ { tip = $4 }
    $2 ~ /^(slice_done|redo|adopt)$/ { final = "" } $2 == "final_gate" { final = f("result") " " $4; mr = f("result") == "red" ? NR : 0 }
    END {
      for (r = 1; r <= NR; r++) if (r in sd) done = done (done == "" ? "" : " ") sd[r]
      item = "land"; for (i = 1; i <= n; i++) if (index(" " done " ", " " o[i] " ") == 0) { item = o[i]; break }
      for (r = (item == "land" ? gen : redo) + 1; r <= NR; r++) { $0 = row[r]
        if ($2 == "session" && $3 == item) { d = f("dir"); x = f("outcome"); p = f("op"); ld = d; lx = x
          if (x == "running") { if (!(d in beg)) beg[d] = $0 } else if (!opened(x)) delete beg[d]
          if (f("role") == "implementer") { im = d " " x (p == "" ? "" : " " p); if (!(d in at)) at[d] = r }
          if (p != "") { if (!(p in first)) first[p] = d; op[p] = d " " x " " first[p] }
          if (r > launch && f("how") == "continue" && f("input") == "repair") rep++ }
        if (r <= gen) continue
        if ($2 == "review" && $3 == item) rv[f("round")] = f("dir") " " f("head") " " f("verdict")
        if ($2 == "unpark" && $3 == item && f("reason") == "operator_stop") ou = r
        if ($5 != plan) continue
        if ($2 == "await_approval") { a = r; ah = $4 }
        if ($2 == "slice_done" || $2 == "adopt" || f("result") == "repaired") dn = r
        if ($2 == "session" && $3 == "land" && f("input") == "rebase" && f("outcome") == "running") c = r
        if (($3 == "land" && $2 == "rebase_begin") || r == mr) { ro = r != mr; rb = $0; split("", op); split("", first); split("", rv); im = ""; ou = 0 }   # a rebase, or the repair of a red final gate: the steps of the landing begin again
        if (ro && ($2 == "adopt" || ($3 == "land" && $2 ~ /^(rebase_begin|session|review|fix|accepted)$/))) ot = $4   # where its own acts left the branch
        if ($3 == "land" && $2 == "rebase_end") ro = 0 }
      if (last == "") last = any; split(last, l, "\t"); split(im, m, " ")
      print "gen=" gen + 0; print "cuts=" cuts + 0; print "done=" done; print "next=" item; print "tip=" (ro ? ot : tip); print "last=" last; print "landed=" landed
      print "awaiting=" (amend == "" && l[2] == "await_approval" ? l[1] : ""); print "final=" final
      print "rebase=" (ro ? rb : ""); print "mend=" (mr > gen ? row[mr] : ""); print "approval=" (c > a ? "stale" : (a > dn ? "current " ah : ""))
      print "open=" (opened(lx) ? beg[ld] : ""); print "impl=" im; print "repairs=" rep + 0
      print "amended=" (m[1] != "" && at[m[1]] < gen ? m[1] " " why : "")
      print "kept=" (m[1] != "" && at[m[1]] < ou ? m[1] : "")
      for (p in op) print "op." p "=" op[p]; for (k in rv) print "review." k "=" rv[k] }'
}
fold_load() { local l; declare -gA F=(); while IFS= read -r l; do F[${l%%=*}]=${l#*=}; done < <(fold_ledger); }   # its answers, in F
ruling_for() { local f; for f in "$D"/rulings/*.md; do [ -e "$f" ] && [ "$(hdr "$f" park | sed -n 1p)" = "$1" ] && { echo "$f"; return 0; }; done; return 1; }   # <park id> -> the ruling that answers it
ruling_names() { local s; for s in "${@:-*}"; do (cd "$D/rulings" 2> /dev/null && ls -d -- $s.*.md 2> /dev/null) | sort -t. -k1,1 -k2,2n; done; }   # [<slice>...] -> the names of the rulings on each (on all when none is given), in the order given
# active_rulings [<slice>...]: ruling_names still in force (topic-wide, or not ruled on a slice/landing redone since)
active_rulings() {
  local f all live
  all=$(rows_of ruling); live=$(live_rows | awk -F'\t' '$2 == "ruling"')
  for f in $(ruling_names "$@"); do
    case $f in topic.*) echo "$f"; continue ;; esac
    ! grep -qF $'\tfile='"$f"$'\t' <<< "$all" || grep -qF $'\tfile='"$f"$'\t' <<< "$live" || continue
    echo "$f"
  done
}

# notice <page|info> <event> <message>: through the runner, with the topic's
# own command when topic.kv names one; rc 1 when no command took it
notice() { bash "$WF_ROOT/runner/run.sh" notify "$1" "$2" "$3" ${KV[notify.cmd]:+--notify "${KV[notify.cmd]}"} > /dev/null 2>&1; }

# park <reason> <detail> [<screen file>]: the run stops for the owner. The
# record is written first, then the ledger row, then the notice; notified is
# set only when a command took it, so a later launch sends what was not sent.
# A screen goes beside the record, never into it; a park without one clears it.
park() {
  local p="$TOPIC/delivery/park" detail t
  detail=${2//[$'\t\n']/ }
  # a park that stands already, its row too, is not written again; only a notice it never sent is owed
  if [ "$(kvf "$p" resolved) $(kvf "$p" reason) $(kvf "$p" slice) $(kvf "$p" step)" != "0 $1 ${SLICE:--} ${STEP:--}" ] \
     || ! complete "$TOPIC/delivery/ledger.tsv" | awk -F'\t' '$2 == "park" { p = NR } $2 == "unpark" { u = NR } END { exit !(p > u) }'; then
    if [ -n "${3:-}" ]; then cp -f "$3" "$TOPIC/delivery/park.screen" 2>/dev/null || rm -f "$TOPIC/delivery/park.screen"
    else rm -f "$TOPIC/delivery/park.screen"; fi
    t=$(date +%s)                                  # a conductor parks once and exits: t and its pid name this park
    printf 'reason=%s\nslice=%s\nstep=%s\nt=%s\nid=%s.%s\nnotified=0\nresolved=0\ndetail=%s\n' \
      "$1" "${SLICE:--}" "${STEP:--}" "$t" "$t" "$$" "$detail" > "$p.tmp.$$" && mv "$p.tmp.$$" "$p" \
      || { echo "$PROG: cannot write $p" >&2; exit 30; }
    ledger park "${SLICE:--}" "reason=$1" "step=${STEP:--}" "$detail"
  fi
  if [ "$(kvf "$p" notified)" = 0 ] && notice page "park.$1" "$(basename "$TOPIC") parked ($1${SLICE:+, slice $SLICE}): $detail"; then
    sed 's/^notified=0$/notified=1/' "$p" > "$p.tmp.$$" && mv "$p.tmp.$$" "$p"
  fi
  echo "$PROG: parked: $1: $detail" >&2
  exit 20
}

# --- what the readers of a run share: launch.sh status and monitor.sh ----------

# The park reasons only the owner's ruling on that park answers (protocol.md,
# "Parks"); any other park is answered by launching again.
RULED_PARKS="blocked review_findings branch_moved land_conflict rebase_findings"
needs_ruling() { case " $RULED_PARKS " in *" $1 "*) return 0 ;; esac; return 1; }   # <park reason>
review_limit() { # <reason> <step>: parked on the last review round (no further fix)
  case $1:$2 in
    review_findings:review.*|rebase_findings:review.*)
      local r=${2#review.}; case $r in ''|*[!0-9]*) return 1 ;; *) [ "$r" -ge "$MAX_REVIEWS" ] ;; esac ;;
    *) return 1 ;;
  esac
}
supervised() { # <topic>: its supervisor runs (pid+start when recorded; exact command match for legacy records)
  local f="$1/delivery/supervisor" pid st args
  [ -f "$f" ] || return 1
  pid=$(kvf "$f" pid); [ -n "$pid" ] || return 1
  st=$(kvf "$f" start)
  if [ -n "$st" ]; then [ "$(plat_starttime "$pid" 2>/dev/null)" = "$st" ]; return; fi
  kill -0 "$pid" 2>/dev/null || return 1
  args=$(ps -o args= -p "$pid" 2>/dev/null) || return 1
  args=${args%"${args##*[![:space:]]}"}
  case $args in *"supervise.sh $1") return 0 ;; *) return 1 ;; esac
}

# clock_end <topic> <now> -> the moment a reading of the run's clocks ends:
# now while the run goes on or stands waiting for the owner (a park, the
# approval), else the ledger's last row: a run nothing drives spends no time
clock_end() { local TOPIC=$1; fold_load
  if supervised "$1" || [ "$(kvf "$1/delivery/park" resolved)" = 0 ] || [ -n "${F[awaiting]}" ] || [ -z "${F[last]}" ]; then echo "$2"; else cut -f1 <<< "${F[last]}"; fi; }

# tally <topic> <end> [rounds] -> the run in stretches: the start, each slice in the
# order it ran, the landing. One TAB-separated line each:
#   name from to done parked quota approval sessions repairs fixes reviews commits gates ran
# from and to are its first and last moments, to being <end> for the stretch
# under way; parked, quota and approval are the seconds it stood waiting for
# the owner's answer to a park, for a quota limit to lift, and for his
# approval; gates, the seconds the gates ran in it; ran, the seconds it was
# the stretch under way, each time it was: every moment of the run is one
# stretch's, and a wait still open when another takes over goes on under
# that one. A row with the slice `-`
# belongs to the stretch under way: the start until the start check passed,
# then the first slice not done, then the landing. With rounds: every step
# instead, in the order it ran, with its clock and how it ended, under the
# stretch it belongs to and that stretch's two clocks (status --rounds).
tally() {
  local order; order=$(tr '\n' ' ' < "$1/plan/order" 2>/dev/null)
  { complete "$1/delivery/ledger.tsv" | sed 's/^/L\t/'; complete "$1/delivery/gates.tsv" | sed 's/^/G\t/'; } | awk -F'\t' -v end="$2" -v order="$order" -v rounds="${3:-}" -v handed="$HANDED" '
    function f(key,   i) { for (i = 7; i <= NF; i++) if (index($i, key "=") == 1) return substr($i, length(key) + 2); return "" }
    function next_one(   i) { for (i = 1; i <= nord; i++) if (!(ord[i] in sdone)) return ord[i]; return "land" }
    function dur(s) { if (s < 0) s = 0; if (s < 3600) return int(s / 60) "m"
      if (s < 86400) return sprintf("%dh%02dm", int(s / 3600), int((s % 3600) / 60)); return sprintf("%dd%dh", int(s / 86400), int((s % 86400) / 3600)) }
    function add(what, who, open) { e[++ne] = what; ewho[ne] = who; et[ne] = t; eg[ne] = g; if (!open) eend[ne] = -1; return ne }
    BEGIN { nord = split(order, ord, " "); for (i = 1; i <= nord; i++) pos[ord[i]] = i; cur = "start" }
    $1 == "G" { if ($2 ~ /^[0-9]+$/ && $5 ~ /^[0-9]+$/) { gt[++ng] = $2; gs[ng] = $5 } next }
    $1 != "L" || $2 !~ /^[0-9]+$/ { next }
    {
      t = $2; kind = $3; g = $4
      if (kind != "redo" && g != "-" && g != "land" && !(g in sfirst)) sfirst[g] = NR
      if (aopen != "" && kind != "launch") { approval[ag] += t - aopen; aopen = ""; eend[aw] = t }   # a launch ends no wait
      if (g == "-") g = cur; else if (g != "land") cur = g
      if (lastg != "") ran[lastg] += t - lastt
      if (g != lastg) { if (popen != "") { parked[pg] += t - popen; popen = t; pg = g }; ct[++nc] = t; cs[nc] = g }
      if (!(g in from)) { from[g] = t; names[++n] = g }
      to[g] = t; lastg = g; lastt = t
      if (kind == "park") { if (popen != "") parked[pg] += t - popen; popen = t; pg = g }
      else if (kind == "unpark") { if (popen != "") parked[pg] += t - popen; popen = "" }
      else if (kind == "await_approval") { aopen = t; ag = g }
      else if (kind == "session") {
        if (f("outcome") == "running") { if (f("how") == "start") ses[g]++; if (f("how") == "continue" && f("input") == "repair") rep[g]++ }
        else quota[g] += f("waited") + 0
      }
      else if (kind == "fix") fix[g]++
      else if (kind == "review") rev[g]++
      else if (kind == "commit") com[g]++
      else if (kind == "start_check") { done["start"] = 1; cur = next_one() }
      else if (kind == "slice_done") { done[g] = 1; sdone[g] = 1; sdat[g] = NR; cur = next_one() }
      else if (kind == "redo") { cut = (g in sfirst) ? sfirst[g] : 0
        for (k in com) if ((cut && (k in sfirst) && sfirst[k] >= cut) || (!cut && (g in pos) && (k in pos) && pos[k] >= pos[g])) delete com[k]
        for (k in sdone) if ((cut && sdat[k] >= cut) || (!cut && (g in pos) && (k in pos) && pos[k] >= pos[g])) { delete done[k]; delete sdone[k]; delete sdat[k] }
        for (k in sfirst) if (cut && sfirst[k] >= cut) delete sfirst[k]; cur = next_one() }
      else if (kind == "landed") done["land"] = 1
    }
    !rounds { next }
    kind == "session" {
      d = f("dir")
      if (f("outcome") != "" && index(" " handed " ", " " f("outcome") " ")) next   # handed back: the step goes on after the next launch
      if (f("outcome") == "running") {
        if (d in open) { taken[open[d]] = 1; next }              # taken up again after a restart
        w = f("input"); if (w == "") w = f("role")
        if (f("attempt") > 1) w = w " (attempt " f("attempt") ")"
        open[d] = add(w, d, 1); next }
      if (d in open) { i = open[d]; eend[i] = t; r = f("outcome"); if (f("reason") != "") r = r " " f("reason")
        if (f("waited") > 0) r = r ", " dur(f("waited") + 0) " waiting out a quota limit"
        eres[i] = r; last[d] = i; delete open[d] }
      next }
    kind == "review" { i = last[f("dir")]; if (i) eres[i] = eres[i] " · " f("verdict"); next }
    kind == "park" { p = add("parked", f("reason"), 1); next }
    kind == "ruling" { if (p) eres[p] = "ruled: " f("file"); next }
    kind == "unpark" { if (p && eend[p] == "") eend[p] = t; next }
    kind == "launch" { add("launched", "", 0); next }
    kind == "start_check" { add("start check", "passed", 0); next }
    kind == "slice_done" { add("slice done", "", 0); next }
    kind == "redo" { add("done again", "from here on", 0); next }
    kind == "adopt" { add("adopted", "the branch as it is", 0); next }
    kind == "rebase_begin" { rb = add("rebase", "onto the target", 1); next }
    kind == "rebase_end" { if (rb) eend[rb] = t; next }
    kind == "final_gate" { add("final gates", f("result"), 0); next }
    kind == "await_approval" { aw = add("waiting for approval", "", 1); next }
    kind == "landed" { add("landed", "", 0); next }
    kind == "cleanup" { add("cleaned up", (f("kept") == "" ? "" : "git kept " f("kept")), 0); next }
    END {
      if (popen != "") parked[pg] += end - popen
      if (aopen != "") approval[ag] += end - aopen
      if (lastg != "" && !done[lastg]) { ran[lastg] += end - lastt; to[lastg] = end }
      for (i = 1; i <= ng; i++) { k = 0; for (j = 1; j <= nc && ct[j] <= gt[i]; j++) k = j; if (k) gates[cs[k]] += gs[i] }
      for (i = 1; rounds && i <= ne; i++) {
        if (eg[i] != shown) { shown = eg[i]; down = parked[shown] + quota[shown] + approval[shown]
          printf "%s%s · work %s · down %s\n", (i > 1 ? "\n" : ""), (shown == "start" || shown == "land" ? shown : "slice " shown), dur(ran[shown] - down), dur(down) }
        if (eend[i] == -1) { r = sprintf("  @%s@  %-20s %s", et[i], e[i], ewho[i]); sub(/ +$/, "", r); print r }
        else { x = (eend[i] == "" ? end : eend[i])
          if (eend[i] != "") r = eres[i]; else r = (e[i] == "parked" ? "still parked" : e[i] == "waiting for approval" ? "still waiting" : "under way")
          if (taken[i]) r = r " (taken up after a restart)"
          printf "  @%s@  %-20s %-20s %6s  %s\n", et[i], e[i], ewho[i], dur(x - et[i]), r }
      }
      for (k = 1; !rounds && k <= n; k++) { g = names[k]
        printf "%s\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\n", g, from[g], to[g], done[g], parked[g], quota[g], approval[g], ses[g], rep[g], fix[g], rev[g], com[g], gates[g], ran[g] }
    }'
}
