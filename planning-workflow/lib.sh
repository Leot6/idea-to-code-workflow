#!/usr/bin/env bash
# lib.sh — what dispatch.sh, converge_check.sh, converge.sh and monitor.sh share. Sourced.
# The formats are protocol.md's "What a program reads". Every reader here
# fails closed: what it cannot read counts as open, never as nothing.
WF_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
. "$WF_ROOT/contract/lib.sh"

trimv() { local -n _v=$1; _v=${_v#"${_v%%[![:space:]]*}"}; _v=${_v%"${_v##*[![:space:]]}"}; }   # <variable>: trimmed where it is

rows() { # <file> <letter> -> those rows, in file order
  [ -f "$1" ] || return 0
  grep -E "^[[:space:]]*\|[[:space:]]*$2-[0-9]+[[:space:]]*\|" "$1" || true
}
# odd_rows <file> <letter> -> "<line>: <text>" for every table row whose first
# cell starts with such an id but is not the id alone (dressed in emphasis, or
# followed by more text): a row the readers above would pass over in silence.
# A cell that only mentions an id further in, or a word ending in one, is
# some other table's.
odd_rows() {
  [ -f "$1" ] || return 0
  awk -v L="$2" '
    /^[ \t]*\|/ {
      split($0, c, "|"); x = c[2]; gsub(/^[ \t]+|[ \t\r]+$/, "", x)
      y = x; gsub(/[*_`]/, "", y)
      if (y ~ ("^" L "-[0-9]+([^A-Za-z0-9]|$)") && x !~ ("^" L "-[0-9]+$")) print NR ": " $0
    }' "$1"
}
# cells [<k>...]: stdin, table rows; of each, a line with its id, then one
# with its k-th cell from the end, trimmed, for every k
cells() {
  awk -v ks="$*" 'BEGIN { nk = split(ks, K, " ") } {
    s = $0; sub(/^[ \t]*\|[ \t]*/, "", s); sub(/[ \t]*\|.*/, "", s); print s
    s = $0; gsub(/\\[|]/, "\001", s); sub(/[ \t]*[|][ \t\r]*$/, "", s); n = split(s, c, "|")
    for (i = 1; i <= nk; i++) { x = (n - K[i] + 1 >= 2) ? c[n - K[i] + 1] : ""; gsub(/^[ \t]+|[ \t]+$/, "", x); gsub(/\001/, "|", x); print x }
  }'
}
row_of() { # <file> <letter> <id> -> the row with that id; rc 1 when there is none
  local r
  r=$(rows "$1" "$2" | awk -v x="$3" '{ s = $0; sub(/^[ \t]*\|[ \t]*/, "", s); sub(/[ \t]*\|.*/, "", s); if (s == (x "")) { print; exit } }')
  [ -n "$r" ] && printf '%s\n' "$r"
}
blank() { case $1 in ''|-|—|–) return 0 ;; esac; return 1; }      # a cell that says "nothing"

# decisions_init: the decision table by row, in file order: D_ROW the row as
# written, D_ID its id, D_LAST its last cell and D_ACC the one before, the
# findings it accepts
D_ROW=(); D_ID=(); D_LAST=(); D_ACC=()
decisions_init() {
  local id last acc
  D_ID=(); D_LAST=(); D_ACC=(); mapfile -t D_ROW < <(rows "$TOPIC/planning/decisions.md" D)
  [ "${#D_ROW[@]}" -eq 0 ] || while IFS= read -r id && IFS= read -r last && IFS= read -r acc; do
    D_ID+=("$id"); D_LAST+=("$last"); D_ACC+=("$acc")
  done < <(printf '%s\n' "${D_ROW[@]}" | cells 1 2)
}
decision_signed() { # <decision id>: the first row with that id is signed
  local i; for i in "${!D_ID[@]}"; do [ "${D_ID[i]}" != "$1" ] || { [ "${D_LAST[i]}" = signed ]; return; }; done; return 1
}

# fact_fps <topic> -> "<id>\t<fingerprint>" for every row of the fact table, in
# its order. A fingerprint is the row as written, its spacing evened out
# (re-aligning the table changes nothing), and the content at its pin of
# every anchor the row lists, apart by spaces or commas. A verdict holds for
# one fingerprint, so restating the row, or an anchor whose content is no
# longer the same, leaves the fact unverified. "-" for a fingerprint: an
# anchor is not registered or cannot be read. Each file is read from git
# once, and every fingerprint comes from one git process.
fact_fps() {
  local t id last a row pin path s e p _x n=0 i=0 rc; local -a as even ids=() files=() fps=(); local -A arow=() blob=()
  t=$(mktemp -d "${TMPDIR:-/tmp}/facts.XXXXXX") || return 1
  [ ! -f "$1/plan/anchors" ] || while IFS= read -r row; do [ -n "${arow[${row%%$'\t'*}]+x}" ] || arow[${row%%$'\t'*}]=${row#*$'\t'}; done < <(rows_good "$1/plan/anchors" 6)
  mapfile -t even < <(rows "$1/planning/facts.md" F | awk '{ s = $0; sub(/[ \t\r]*\|[ \t\r]*$/, "", s); gsub(/[ \t]+/, " ", s); gsub(/ ?\| ?/, "|", s); sub(/^ /, "", s); sub(/ $/, "", s); print s }')
  while IFS= read -r id && IFS= read -r last; do
    n=$((n + 1)); printf '%s\n' "${even[n - 1]}" > "$t/$n"; rc=0
    read -ra as <<< "${last//,/ }"
    for a in "${as[@]}"; do                     # under the row, each anchor's lines at its pin, below a line that names it
      blank "$a" && continue
      is_id "$a" && row=${arow[$a]:-} && [ -n "$row" ] || { rc=1; break; }
      IFS=$'\t' read -r pin path s e _x <<< "$row"
      if [ -z "${blob[$pin $path]+x}" ]; then
        blob[$pin $path]=""; i=$((i + 1))
        ! { pin_get "$1/plan" "$pin" && git -C "$PIN_PATH" show "$PIN_SHA:$path" > "$t/b.$i" 2>/dev/null; } || blob[$pin $path]="$t/b.$i"
      fi
      [ -n "${blob[$pin $path]}" ] || { rc=1; break; }
      { echo "anchor $a"; sed -n "${s},${e}p" "${blob[$pin $path]}"; } >> "$t/$n" || { rc=1; break; }
    done
    ids+=("$id"); if [ "$rc" -ne 0 ]; then files+=(""); else files+=("$t/$n"); fi
  done < <(rows "$1/planning/facts.md" F | cells 1)
  [ "$n" -eq 0 ] || mapfile -t fps < <(for p in "${files[@]}"; do [ -z "$p" ] || printf '%s\n' "$p"; done | git hash-object --no-filters --stdin-paths 2>/dev/null)
  i=0; for n in "${!ids[@]}"; do
    if [ -z "${files[n]}" ]; then p=-; else p=${fps[i]:--}; i=$((i + 1)); fi
    printf '%s\t%s\n' "${ids[n]}" "$p"
  done
  rm -rf "$t"
}

# A session's result counts when the runner judged the step done, the result
# file is still the one it fingerprinted then, and the session says it did
# its work: one that answers status=blocked could not.
# ses_rows -> "<t>\t<number>\t<kind>\t<lens>\t<dir>" for every valid session,
# oldest first; the result files are fingerprinted in one git process
ses_rows() {
  local d t k i=0; local -a rs=() fps=()
  for d in "$TOPIC"/planning/sessions/*/; do
    d=${d%/}; [ -f "$d/dispatch.kv" ] && [ -f "$d/result.kv" ] || continue
    kv_get "$d/outcome.kv" status; [ "$REPLY" = done ] || continue
    kv_get "$d/result.kv" status; [ "$REPLY" = done ] || continue
    rs+=("$d/result.kv")
  done
  [ "${#rs[@]}" -eq 0 ] || mapfile -t fps < <(printf '%s\n' "${rs[@]}" | git hash-object --no-filters --stdin-paths 2>/dev/null)
  for d in "${rs[@]}"; do
    d=${d%/result.kv}; i=$((i + 1))
    kv_get "$d/outcome.kv" result_fp; [ -n "${fps[i - 1]:-}" ] && [ "$REPLY" = "${fps[i - 1]}" ] || continue
    kv_get "$d/dispatch.kv" t; t=$REPLY; case $t in ''|*[!0-9]*) continue ;; esac
    kv_get "$d/dispatch.kv" kind; k=$REPLY; kv_get "$d/dispatch.kv" lens
    printf '%s\t%s\t%s\t%s\t%s\n' "$t" "${d##*-}" "$k" "$REPLY" "$d"
  done | sort -t $'\t' -k1,1n -k2,2n
}
# records_init, once in a program before it reads a session, a finding or a
# decision: those rows by field; RAISED[<session dir>], a line
# "<id>\t<blocking|note|unreadable>\t<why>" for every finding a valid review
# or re-read raised (protocol.md, "What a program reads"), sorted; and the
# decision table
SINCE=0; S_T=(); S_KIND=(); S_LENS=(); S_DIR=(); declare -A RAISED=() SAME=()
records_init() {
  local row d id v f i; local -A listed
  S_T=(); S_KIND=(); S_LENS=(); S_DIR=(); RAISED=(); SAME=(); decisions_init
  while IFS= read -r row; do
    S_T+=("${row%%$'\t'*}"); row=${row#*$'\t'}; row=${row#*$'\t'}
    S_KIND+=("${row%%$'\t'*}"); row=${row#*$'\t'}; S_LENS+=("${row%%$'\t'*}"); S_DIR+=("${row#*$'\t'}")
  done < <(ses_rows)
  while IFS= read -r row; do d=${row%%$'\t'*}; RAISED[$d]+=${row#*$'\t'}$'\n'; done < <(
    for i in "${!S_DIR[@]}"; do
      case ${S_KIND[i]} in review|reread) ;; *) continue ;; esac
      d=${S_DIR[i]}; listed=()
      while IFS= read -r row || [ -n "$row" ]; do
        row=${row#"${row%%[![:space:]]*}"}; [[ $row == finding.[!=]*=* ]] || continue
        id=${row%%=*}; id=${id#finding.}; trimv id; [ -n "$id" ] || id="(no id)"
        v=${row#*=}; trimv v; v=${v,,}; listed[$id]=1
        if [ ! -f "$d/findings/$id.md" ]; then printf '%s\t%s\tunreadable\tthere is no findings/%s.md\n' "$d" "$id" "$id"
        else case $v in blocking|note) printf '%s\t%s\t%s\t\n' "$d" "$id" "$v" ;; *) printf '%s\t%s\tunreadable\tits result says %s\n' "$d" "$id" "${v:-nothing}" ;; esac; fi
      done < "$d/result.kv"
      for f in "$d"/findings/*.md; do
        [ -e "$f" ] || continue
        id=${f##*/}; id=${id%.md}; [ -n "${listed[$id]+x}" ] || printf '%s\t%s\tunreadable\tits result does not list it\n' "$d" "$id"
      done
    done | sort)
}
# ses_of <kind> [<lens>]: SES, the valid sessions of that kind (and lens) dispatched after SINCE
ses_of() {
  local i; SES=()
  for i in "${!S_DIR[@]}"; do
    [ "${S_KIND[i]}" = "$1" ] && { [ -z "${2:-}" ] || [ "${S_LENS[i]}" = "$2" ]; } && [ "${S_T[i]}" -gt "$SINCE" ] || continue
    SES+=("${S_DIR[i]}")
  done
}
sessions() { ses_of "$@"; [ "${#SES[@]}" -eq 0 ] || printf '%s\n' "${SES[@]}"; }   # the same -> those, one on a line
# amendment: in an amendment, AMEND=1, DONE its completed slices and SINCE the
# time the plan last converged, after which what was reviewed counts
amendment() {
  AMEND=""; DONE=""; BASE=""; TIP=""; [ -f "$TOPIC/plan.amend" ] || return 0
  AMEND=1; hdr_get "$TOPIC/plan.converged" 'time'; SINCE=$REPLY; hdr_get "$TOPIC/plan.amend" 'done'; DONE=$REPLY
  hdr_get "$TOPIC/plan.amend" base; BASE=$REPLY; hdr_get "$TOPIC/plan.amend" tip; TIP=$REPLY
  case $SINCE in ''|*[!0-9]*) die "plan.amend needs a plan.converged with the time it was written" ;; esac
  [ -n "$TIP" ] || die "plan.amend names no tip, the commit the topic branch stands at (contract/PLAN.md)"
}

# findings <lens> -> "<id>\t<state>\t<session dir>\t<why>" for the
# findings of that lens's reviews and re-reads dispatched after SINCE
findings() {
  local k d id state why
  for k in review reread; do
    ses_of "$k" "$1"
    for d in "${SES[@]}"; do
      while IFS=$'\t' read -r id state why; do
        [ -z "$id" ] || printf '%s\t%s\t%s\t%s\n' "$id" "$state" "$d" "${why%%$'\t'*}"
      done <<< "${RAISED[$d]:-}"
    done
  done
}
# next_number <lens> -> the number the lens's next finding takes, after those
# of every valid session of the lens, whatever SINCE says: finding ids are
# never reused, across amendments too
next_number() {
  ( SINCE=0; findings "$1" ) | cut -f1 | sed -n 's/.*-\([0-9][0-9]*\)$/\1/p' | sort -n | tail -1 | awk '{ n = $1 } END { print n + 1 }'
}

# header <document> -> its header lines, to the first blank line
header() { awk '/^[ \t]*$/ { exit } { print }' "$1"; }

# --- A verdict holds while what it read is as it is now (protocol.md,
# "Converge"). The callers set TOPIC, and HASH, the plan's hash now.

# reads_still <session dir> [<plan file>...]: those files of the plan, and the
# pins, are as the session read them; with no file named, or one its copy of
# the plan does not hold, the whole plan is. SAME keeps each comparison.
reads_still() {
  local d=$1 b="$1/plan.read" f; kv_get "$1/dispatch.kv" plan; shift
  [ "$REPLY" != "$HASH" ] || return 0              # it read the plan as it is now
  [ "$#" -gt 0 ] || return 1                       # it rests on the whole plan, which changed
  for f in "$@"; do [ -f "$b/$f" ] && [[ $f != *..* ]] || return 1; done
  for f in pins "$@"; do
    [ -n "${SAME[$d $f]:-}" ] || { SAME[$d $f]=n; ! cmp -s "$b/$f" "$TOPIC/plan/$f" || SAME[$d $f]=y; }
    [ "${SAME[$d $f]}" = y ] || return 1
  done
}
# about_set <lens> <finding id>: ABOUT, the plan files its about: header names,
# apart by blanks or commas, in every session that raised it; none when one of
# them names none
about_set() {
  local k d f all=""; local -a w; ABOUT=()
  for k in review reread; do
    ses_of "$k" "$1"
    for d in "${SES[@]}"; do
      [[ $'\n'${RAISED[$d]:-} == *$'\n'"$2"$'\t'* ]] || continue
      hdr_get "$d/findings/$2.md" about; [ -n "$REPLY" ] || return 0; all+=" $REPLY"
    done
  done
  IFS=$', \t' read -ra w <<< "$all"
  for f in "${w[@]}"; do [ -z "$f" ] || ABOUT+=("$f"); done
}
about_of() { about_set "$@"; [ "${#ABOUT[@]}" -eq 0 ] || printf '%s\n' "${ABOUT[@]}" | sort -u | tr '\n' ' '; }   # the same -> those, in order, on a line
# closed_by <lens> <finding id>: HOW, how it was closed; rc 1 while it is open.
# A signed decision that accepts it closes it; so does a re-read of what the
# finding is about, as it is now, that judges it fixed or refuted, unless such
# a re-read judges that it still holds or writes a verdict that cannot be
# read, whatever else that re-read wrote. A session never closes a finding it
# raises itself.
closed_by() {
  local d v i; HOW=""
  for i in "${!D_ID[@]}"; do
    [ "${D_LAST[i]}" = signed ] && [[ " ${D_ACC[i]//,/ } " == *" $2 "* ]] || continue
    HOW="accepted by decision ${D_ID[i]}"; return 0
  done
  about_set "$1" "$2"; ses_of reread "$1"
  for d in "${SES[@]}"; do
    reads_still "$d" "${ABOUT[@]}" || continue
    kv_get "$d/result.kv" "closed.$2"; v=${REPLY,,}
    case $v in
      ''|fixed|refuted) ;;                         # '': this re-read did not judge it
      *) HOW=""; return 1 ;;
    esac
    [[ $'\n'${RAISED[$d]:-} != *$'\n'"$2"$'\t'* ]] || continue
    [ -z "$v" ] || HOW="$v, re-read ${d##*/}"
  done
  [ -n "$HOW" ]
}
# topic_inputs -> the project's rules and gates, as topic.kv declares them (KV);
# a rules file outside the repository with what it holds, one in it as the pins
# hold it. rc 1 when a rules file outside it cannot be read: no input stands for it
topic_inputs() {
  local k r=${KV[rules]:-} h
  case $r in /*) h=$(git hash-object --no-filters -- "$r" 2>/dev/null) && [ -n "$h" ] || return 1; r+=@$h ;; esac
  printf 'rules=%s' "$r"; for k in "${KV_ORDER[@]}"; do case $k in gate.*) printf ' %s=%s' "$k" "${KV[$k]}" ;; esac; done
}
# known_open <slice file> -> its "## Known open" section: what the plan
# leaves open on purpose, each entry with its default
known_open() { awk '/^## / { k = ($0 ~ /^## Known open[ \t]*$/) } k' "$1" 2>/dev/null; }
# answered_in <slice> <gap id>: the slice's Known open names the id, as a whole word
answered_in() { known_open "$TOPIC/plan/slices/$1.md" | tr -c 'A-Za-z0-9_.-' '\n' | sed 's/\.$//' | grep -qxF -- "$2"; }

# readable <file>...: each is a file this user can read. One git reads them all
# below, and it stops at the first it cannot open.
readable() { local f; for f; do [ -f "$f" ] && [ -r "$f" ] || return 1; done; }

# --- The execution reads (protocol.md, "Converge"). walks_init, once in a program: WALKS, the
# valid reads; INPUTS, the rules and gates as they are now, empty when unreadable; and of each
# read: what it walked (W_HAS); whether it is sound (W_READ): as many gap files as its gaps=
# says, each filed under a slice it walked, for one that is not counts for no slice, as if it
# had not run; and the slices that rest on what it read (W_CUR): the rules, the gates,
# context.md, invariants.md, the pins, and each slice of the order up to it but its Known open.
declare -A W_HAS=() W_READ=() W_CUR=()
gap_slice() { hdr_get "$1" slice; trimv REPLY; }   # <gap>: REPLY, the slice it is filed under
walks_init() {
  local d f l n p="$TOPIC/plan" i=0; local -a as ds=() fs=() hs=()
  WALKS=$(SINCE=0; sessions execution); INPUTS=$(topic_inputs) || INPUTS=""; W_HAS=(); W_READ=(); W_CUR=()
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    as=(); [ ! -f "$d/assigned" ] || mapfile -t as < "$d/assigned"
    l=$'\n'; for f in "${as[@]}"; do l+=$f$'\n'; done; W_HAS[$d]=$l
    n=0; for f in "$d"/gaps/*; do [ -e "$f" ] || continue; n=$((n + 1)); gap_slice "$f"; [[ $l == *$'\n'"$REPLY"$'\n'* ]] || continue 2; done
    kv_get "$d/result.kv" gaps; [ "$REPLY" = "$n" ] || continue
    W_READ[$d]=1; [ -n "$INPUTS" ] || continue
    l=""; while IFS= read -r f || [ -n "$f" ]; do [[ $f != inputs=* ]] || l+=${f#inputs=}$'\n'; done < "$d/dispatch.kv"
    l=${l%"${l##*[!$'\n']}"}                    # every inputs= line, less the line ends that close them
    [ "$l" = "$INPUTS" ] && readable "$d/plan.read/"{context.md,invariants.md,pins} || continue
    ds+=("$d"); fs+=("$d/plan.read/"{context.md,invariants.md,pins})
  done <<< "$WALKS"
  [ "${#ds[@]}" -gt 0 ] && readable "$p/"{context.md,invariants.md,pins} || return 0
  mapfile -t hs < <(printf '%s\n' "$p/"{context.md,invariants.md,pins} "${fs[@]}" | git hash-object --no-filters --stdin-paths 2>/dev/null)
  for d in "${ds[@]}"; do
    i=$((i + 3)); [ -n "${hs[i + 2]:-}" ] && [ "${hs[i]}" = "${hs[0]}" ] && [ "${hs[i + 1]}" = "${hs[1]}" ] && [ "${hs[i + 2]}" = "${hs[2]}" ] || continue
    # the slices of the order, from its first on, while the read's order lists the same one there and its copy of the slice is the same but its Known open
    W_CUR[$d]=$'\n'$(awk '
      function rest(file,   line, t, k) {
        t = ""; k = 0
        while ((getline line < file) > 0) { if (line ~ /^## /) k = (line ~ /^## Known open[ \t]*$/); if (!k) t = t line "\n" }
        close(file); sub(/\n+$/, "", t); return t
      }
      BEGIN {
        P = ARGV[1]; B = ARGV[2]
        while ((getline line < (P "/order")) > 0) po[++n] = line
        while ((getline line < (B "/order")) > 0) bo[++m] = line
        for (i = 1; i <= n && i <= m && bo[i] == po[i]; i++) {
          if (rest(B "/slices/" po[i] ".md") != rest(P "/slices/" po[i] ".md")) break
          print po[i]
        }
      }' "$p" "$d/plan.read")$'\n'
  done
}
# verdict <slice> -> the latest sound read that walked the slice, at the inputs it has now
verdict() {
  local d v=""
  while IFS= read -r d; do [ -n "$d" ] && [[ ${W_CUR[$d]:-} == *$'\n'"$1"$'\n'* ]] && [[ ${W_HAS[$d]} == *$'\n'"$1"$'\n'* ]] && v=$d; done <<< "$WALKS"
  printf '%s' "$v"
}
# open_gaps <slice> <its verdict> -> the verdict's blocking gaps filed under the slice that the
# slice's Known open does not name by id, <read>.<n>
open_gaps() {
  local f b
  for f in "$2"/gaps/*; do
    [ -e "$f" ] || continue; gap_slice "$f"; [ "$REPLY" = "$1" ] || continue
    hdr_get "$f" blocking; b=$REPLY; trimv b; [ "${b,,}" != no ] || continue
    b=${f##*/}; answered_in "$1" "${2##*/}.${b%.md}" || echo "$f"
  done
}
