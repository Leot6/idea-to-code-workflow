#!/usr/bin/env bash
# lib.sh — what dispatch.sh, converge_check.sh, converge.sh and monitor.sh share. Sourced.
# The formats are protocol.md's "What a program reads". Every reader here
# fails closed: what it cannot read counts as open, never as nothing.
WF_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
. "$WF_ROOT/contract/lib.sh"

low() { printf '%s' "$1" | tr 'A-Z' 'a-z'; }
trim() { printf '%s' "$1" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//'; }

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
row_id() { awk '{ s = $0; sub(/^[ \t]*\|[ \t]*/, "", s); sub(/[ \t]*\|.*/, "", s); print s }' <<< "$1"; }
row_end() { # <row> <k> -> its k-th cell from the end, trimmed
  awk -v k="$2" '{
    s = $0; gsub(/\\[|]/, "\001", s); sub(/[ \t]*[|][ \t\r]*$/, "", s); n = split(s, c, "|")
    x = (n - k + 1 >= 2) ? c[n - k + 1] : ""; gsub(/^[ \t]+|[ \t]+$/, "", x); gsub(/\001/, "|", x); print x }' <<< "$1"
}
row_of() { # <file> <letter> <id> -> the row with that id; rc 1 when there is none
  local r
  r=$(rows "$1" "$2" | awk -v x="$3" '{ s = $0; sub(/^[ \t]*\|[ \t]*/, "", s); sub(/[ \t]*\|.*/, "", s); if (s == (x "")) { print; exit } }')
  [ -n "$r" ] && printf '%s\n' "$r"
}
blank() { case $1 in ''|-|—|–) return 0 ;; esac; return 1; }      # a cell that says "nothing"

decision_signed() { # <topic> <decision id>
  local r
  r=$(row_of "$1/planning/decisions.md" D "$2") && [ "$(row_end "$r" 1)" = signed ]
}

# anchor_text <topic> <anchor id> -> the region's lines at its pin; rc 1 when
# the anchor is not registered or cannot be read
anchor_text() {
  local row pin path s e p _x
  [ -f "$1/plan/anchors" ] || return 1
  row=$(rows_good "$1/plan/anchors" 6 | awk -F'\t' -v x="$2" '$1 == (x "") { print; exit }')
  [ -n "$row" ] || return 1
  IFS=$'\t' read -r _x pin path s e _x <<< "$row"
  p=$(pin_row "$1/plan" "$pin") || return 1
  git -C "${p%%$'\t'*}" show "${p#*$'\t'}:$path" 2>/dev/null | sed -n "${s},${e}p"
}

# fact_fp <topic> <fact row> -> the fact's fingerprint: its row as written,
# its spacing evened out (re-aligning the table changes nothing), and the
# content of every anchor it lists. A verdict holds for one fingerprint, so
# restating the row, or an anchor whose content is no longer the same, leaves
# the fact unverified. rc 1: an anchor cannot be read.
fact_fp() {
  local a tmp rc=0
  local -a as
  tmp=$(mktemp "${TMPDIR:-/tmp}/fact.XXXXXX") || return 1
  awk '{ s = $0; sub(/[ \t\r]*\|[ \t\r]*$/, "", s)
         gsub(/[ \t]+/, " ", s); gsub(/ ?\| ?/, "|", s); sub(/^ /, "", s); sub(/ $/, "", s); print s }' <<< "$2" > "$tmp"
  read -ra as <<< "$(row_end "$2" 1)"
  for a in "${as[@]}"; do
    blank "$a" && continue
    is_id "$a" || { rc=1; break; }
    echo "anchor $a" >> "$tmp"
    anchor_text "$1" "$a" >> "$tmp" || { rc=1; break; }
  done
  [ "$rc" -ne 0 ] || git hash-object --no-filters -- "$tmp"
  rm -f "$tmp"
  return "$rc"
}

# A session's result counts when the runner judged the step done, the result
# file is still the one it fingerprinted then, and the session says it did
# its work: one that answers status=blocked could not.
ses_valid() { # <session dir>
  [ -f "$1/dispatch.kv" ] && [ -f "$1/result.kv" ] || return 1
  [ "$(kvf "$1/outcome.kv" status)" = "done" ] || return 1
  [ "$(kvf "$1/outcome.kv" result_fp)" = "$(git hash-object --no-filters -- "$1/result.kv")" ] || return 1
  [ "$(kvf "$1/result.kv" status)" = "done" ]
}

# sessions <topic> <kind> [<lens>] -> the valid sessions of that kind (and
# lens) dispatched after SINCE, oldest first
SINCE=0
sessions() {
  local d t
  for d in "$1"/planning/sessions/*/; do
    d=${d%/}; [ -f "$d/dispatch.kv" ] || continue
    [ "$(kvf "$d/dispatch.kv" kind)" = "$2" ] || continue
    [ -z "${3:-}" ] || [ "$(kvf "$d/dispatch.kv" lens)" = "$3" ] || continue
    t=$(kvf "$d/dispatch.kv" t); case $t in ''|*[!0-9]*) continue ;; esac
    [ "$t" -gt "$SINCE" ] || continue
    ses_valid "$d" || continue
    printf '%s\t%s\t%s\n' "$t" "${d##*-}" "$d"
  done | sort -t "$(printf '\t')" -k1,1n -k2,2n | cut -f3
}
# amendment: in an amendment, AMEND=1, DONE its completed slices and SINCE the
# time the plan last converged, after which what was reviewed counts
amendment() {
  AMEND=""; DONE=""; [ -f "$TOPIC/plan.amend" ] || return 0
  AMEND=1; SINCE=$(hdr "$TOPIC/plan.converged" 'time' 2>/dev/null | sed -n 1p); DONE=$(hdr "$TOPIC/plan.amend" 'done' | sed -n 1p)
  case $SINCE in ''|*[!0-9]*) die "plan.amend needs a plan.converged with the time it was written" ;; esac
}

# raised <session dir> -> "<id>\t<blocking|note|unreadable>\t<why>" for every finding the
# session raised (protocol.md, "What a program reads")
raised() {
  local d=$1 line id v f; local -A listed=()
  { while IFS= read -r line; do
      id=${line%%=*}; id=$(trim "${id#finding.}"); [ -n "$id" ] || id="(no id)"; v=$(low "$(trim "${line#*=}")"); listed[$id]=1
      if [ ! -f "$d/findings/$id.md" ]; then printf '%s\tunreadable\tthere is no findings/%s.md\n' "$id" "$id"
      else case $v in blocking|note) printf '%s\t%s\t\n' "$id" "$v" ;; *) printf '%s\tunreadable\tits result says %s\n' "$id" "${v:-nothing}" ;; esac; fi
    done < <(grep -E '^[[:space:]]*finding\.[^=]+=' "$d/result.kv" 2>/dev/null | sed 's/^[[:space:]]*//')
    for f in "$d"/findings/*.md; do [ -e "$f" ] || continue; id=$(basename "$f" .md); [ -n "${listed[$id]+x}" ] || printf '%s\tunreadable\tits result does not list it\n' "$id"; done
  } | sort
}

# findings <topic> <lens> -> "<id>\t<state>\t<session dir>\t<why>" for the
# findings of that lens's reviews and re-reads dispatched after SINCE
findings() {
  local d
  { sessions "$1" review "$2"; sessions "$1" reread "$2"; } | while IFS= read -r d; do
    raised "$d" | awk -F'\t' -v d="$d" '{ print $1 "\t" $2 "\t" d "\t" $3 }'
  done
}
# all_raised <topic> <lens> -> "<id>\t<session dir>" over every valid session
# of the lens, whatever SINCE says: finding ids are never reused, across
# amendments too
all_raised() {
  ( SINCE=0; findings "$1" "$2" | cut -f1,3 )
}
next_number() { # <topic> <lens> -> the number the lens's next finding takes
  all_raised "$1" "$2" | cut -f1 | sed -n 's/.*-\([0-9][0-9]*\)$/\1/p' | sort -n | tail -1 | awk '{ n = $1 } END { print n + 1 }'
}

# header <document> -> its header lines, to the first blank line
header() { awk '/^[ \t]*$/ { exit } { print }' "$1"; }

# --- A verdict holds while what it read is as it is now (protocol.md,
# "Converge"). The callers set TOPIC, and HASH, the plan's hash now.

# reads_still <session dir> [<plan file>...]: those files of the plan, and the
# pins, are as the session read them; with no file named, or one its copy of
# the plan does not hold, the whole plan is
reads_still() {
  local h b f; h=$(kvf "$1/dispatch.kv" plan); b="$1/plan.read"; shift
  [ "$h" != "$HASH" ] || return 0                  # it read the plan as it is now
  [ "$#" -gt 0 ] || return 1                       # it rests on the whole plan, which changed
  for f in "$@"; do [ -f "$b/$f" ] && [[ $f != *..* ]] || return 1; done
  for f in pins "$@"; do cmp -s "$b/$f" "$TOPIC/plan/$f" || return 1; done
}
# about_of <lens> <finding id> -> the plan files its about: header names, in
# every session that raised it; nothing when one of them names none
about_of() {
  local d a all=""
  while IFS= read -r d; do
    a=$(hdr "$d/findings/$2.md" about 2>/dev/null | sed -n 1p); [ -n "$a" ] || return 0; all+=" $a"
  done < <(findings "$TOPIC" "$1" | awk -F'\t' -v x="$2" '$1 == (x "") { print $3 }')
  tr ' ' '\n' <<< "$all" | sed '/^$/d' | sort -u | tr '\n' ' '
}
# closed_by <lens> <finding id> -> how it was closed; rc 1 while it is open.
# A signed decision that accepts it closes it; so does a re-read of what the
# finding is about, as it is now, that judges it fixed or refuted, unless such
# a re-read judges that it still holds or writes a verdict that cannot be
# read, whatever else that re-read wrote. A session never closes a finding it
# raises itself.
closed_by() {
  local d row v how="" on
  while IFS= read -r row; do
    [ "$(row_end "$row" 1)" = signed ] || continue
    case " $(row_end "$row" 2) " in *" $2 "*) echo "accepted by decision $(row_id "$row")"; return 0 ;; esac
  done < <(rows "$TOPIC/planning/decisions.md" D)
  on=$(about_of "$1" "$2")
  while IFS= read -r d; do
    reads_still "$d" $on || continue
    v=$(low "$(kvf "$d/result.kv" "closed.$2")")
    case $v in
      ''|fixed|refuted) ;;                         # '': this re-read did not judge it
      *) return 1 ;;
    esac
    raised "$d" | cut -f1 | grep -qxF -- "$2" && continue
    [ -z "$v" ] || how="$v, re-read $(basename "$d")"
  done < <(sessions "$TOPIC" reread "$1")
  [ -n "$how" ] || return 1
  echo "$how"
}
# topic_inputs -> the project's rules and gates, as topic.kv declares them (KV);
# a rules file outside the repository with what it holds, one in it as the pins
# hold it. rc 1 when a rules file outside it cannot be read: no input stands for it
topic_inputs() {
  local k r=${KV[rules]:-} h
  case $r in /*) h=$(git hash-object --no-filters -- "$r" 2>/dev/null) && [ -n "$h" ] || return 1; r+=@$h ;; esac
  printf 'rules=%s' "$r"; for k in "${KV_ORDER[@]}"; do case $k in gate.*) printf ' %s=%s' "$k" "${KV[$k]}" ;; esac; done
}
# known_open <slice file> [out] -> its "## Known open" section: what the plan
# leaves open on purpose, each entry with its default; with out, the rest
known_open() { awk -v out="${2:-}" '/^## / { k = ($0 ~ /^## Known open[ \t]*$/) } k != (out != "")' "$1" 2>/dev/null; }
# answered_in <slice> <gap id>: the slice's Known open names the id, as a whole word
answered_in() { known_open "$TOPIC/plan/slices/$1.md" | tr -c 'A-Za-z0-9_.-' '\n' | sed 's/\.$//' | grep -qxF -- "$2"; }

# --- The execution reads (protocol.md, "Converge"). walks_init, once in a program: WALKS,
# the valid reads; INPUTS, the rules and gates as they are now, empty when unreadable.
walks_init() { WALKS=$(SINCE=0; sessions "$TOPIC" execution); INPUTS=$(topic_inputs) || INPUTS=""; }
gap_slice() { trim "$(hdr "$1" slice 2>/dev/null | sed -n 1p)"; }   # <gap> -> the slice it is filed under
# read_ok <read>: as many gap files as its gaps= says, each filed under a slice it walked.
# A read that is not counts for no slice, as if it had not run.
read_ok() {
  local f n=0; for f in "$1"/gaps/*; do [ -e "$f" ] || continue; n=$((n + 1)); grep -qxF -- "$(gap_slice "$f")" "$1/assigned" 2>/dev/null || return 1; done
  [ "$(kvf "$1/result.kv" gaps)" = "$n" ]
}
# current <read> <slice>: what the slice rests on is as the read had it: the rules, the gates,
# context.md, invariants.md, the pins, and each slice of the order up to it but its Known open
current() {
  local b f id; [ -n "$INPUTS" ] && [ "$(sed -n 's/^inputs=//p' "$1/dispatch.kv")" = "$INPUTS" ] && grep -qxF -- "$2" "$TOPIC/plan/order" || return 1
  b="$1/plan.read"; for f in context.md invariants.md pins; do cmp -s "$b/$f" "$TOPIC/plan/$f" || return 1; done
  [ "$(sed "/^$2\$/q" "$b/order" 2>/dev/null)" = "$(sed "/^$2\$/q" "$TOPIC/plan/order")" ] || return 1
  while IFS= read -r id; do [ "$(known_open "$b/slices/$id.md" out)" = "$(known_open "$TOPIC/plan/slices/$id.md" out)" ] || return 1; done < <(sed "/^$2\$/q" "$TOPIC/plan/order")
}
# verdict <slice> -> the latest sound read that walked the slice, at the inputs it has now
verdict() { local d v=""; while IFS= read -r d; do [ -n "$d" ] && grep -qxF -- "$1" "$d/assigned" 2>/dev/null && read_ok "$d" && current "$d" "$1" && v=$d; done <<< "$WALKS"; printf '%s' "$v"; }
# open_gaps <slice> <its verdict> -> the verdict's blocking gaps filed under the slice that the
# slice's Known open does not name by id, <read>.<n>
open_gaps() {
  local f; for f in "$2"/gaps/*; do
    [ -e "$f" ] && [ "$(gap_slice "$f")" = "$1" ] && [ "$(low "$(trim "$(hdr "$f" blocking 2>/dev/null | sed -n 1p)")")" != no ] \
      && ! answered_in "$1" "$(basename "$2").$(basename "$f" .md)" && echo "$f"
  done
}
