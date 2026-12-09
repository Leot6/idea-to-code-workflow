#!/usr/bin/env bash
# anchor.sh — the plan's pins and anchors (PLAN.md): record them, and tell
# whether the code a plan depends on still reads the same at another commit.
#
#   anchor.sh pin <topic> <name> <checkout>
#   anchor.sh add <topic> <pin> <path> <start> <end> <name>
#   anchor.sh rm <topic> <id>
#   anchor.sh check <topic> <commit> [<tip>]
#   anchor.sh repin <topic> <pin> <commit>
set -uo pipefail
export LC_ALL=C
PROG=anchor
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

TMP=$(mktemp -d "${TMPDIR:-/tmp}/anchor.XXXXXX") || die "cannot make a temporary directory"
NEW_PINS=""; NEW_ANCHORS=""
trap 'rm -rf "$TMP"; [ -z "$NEW_PINS" ] || rm -f "$NEW_PINS"; [ -z "$NEW_ANCHORS" ] || rm -f "$NEW_ANCHORS"' EXIT

# locate <old file> <start> <end> <new file> -> "same S E" | "moved S E" | "changed".
locate() {
  perl -e '
    my ($old, $s, $e, $new) = @ARGV;
    open my $o, "<", $old or exit 2; my @o = <$o>; close $o; chomp @o;
    open my $n, "<", $new or exit 2; my @n = <$n>; close $n; chomp @n;
    exit 2 if $s < 1 || $e > @o || $s > $e;
    my @want = @o[$s - 1 .. $e - 1]; my $len = @want; my $best;
    for my $i (0 .. @n - $len) {
      my $j = 0; $j++ while $j < $len && $n[$i + $j] eq $want[$j];
      next unless $j == $len;
      $best = $i if !defined $best || abs($i - ($s - 1)) < abs($best - ($s - 1));
    }
    if (!defined $best) { print "changed\n" }
    else { printf "%s %d %d\n", ($best == $s - 1 ? "same" : "moved"), $best + 1, $best + $len }
  ' "$1" "$2" "$3" "$4"
}

pin_of() { pin_get "$PLAN" "$1" || die "no pin named $1"; }   # <name> -> sets PIN_PATH and PIN_SHA
# The two tables are read only when every line of them is a row, and never
# when one cannot be read: taken as empty, it would leave nothing to compare.
tables_whole() {
  local f
  for f in pins:3 anchors:6; do
    [ -f "$PLAN/${f%:*}" ] || continue
    [ -r "$PLAN/${f%:*}" ] || die "plan/${f%:*} cannot be read"
    [ -z "$(rows_bad "$PLAN/${f%:*}" "${f#*:}")" ] || die "plan/${f%:*} has a line that is not a row; plan_check.sh check names it"
  done
}

# append_row <table> <field>...: one more row, on a line of its own even when
# the table's last line was left without its newline.
append_row() {
  local f=$1 row; shift
  row=$(IFS=$'\t'; printf '%s' "$*")
  { [ ! -s "$f" ] || [ -z "$(tail -c 1 "$f")" ] || echo; printf '%s\n' "$row"; } >> "$f" || die "cannot write $f"
}

cmd_pin() {
  local name=$2 co sha
  plan_of "$1"; tables_whole
  is_id "$name" || die "a pin's name is [A-Za-z0-9_-]+: $name"
  ! pin_get "$PLAN" "$name" || die "a pin named $name exists; repin moves it"
  [ "$name" != tip ] || [ -f "$TOPIC/plan.amend" ] || die "the pin named tip is the topic branch's, recorded once delivery has handed the plan back"
  [ -d "$3" ] || die "no such checkout: $3"
  co=$(git -C "$3" rev-parse --show-toplevel 2>/dev/null) || die "not a git checkout: $3"
  sha=$(git -C "$co" rev-parse HEAD 2>/dev/null) || die "the checkout has no commit: $co"
  [[ $co != *$'\t'* ]] || die "a checkout path may not contain a TAB"
  [ -z "$(git -C "$co" status --porcelain --untracked-files=no)" ] || die "the checkout has modified tracked files: $co"
  append_row "$PLAN/pins" "$name" "$co" "$sha"
  echo "$PROG: pin $name = $sha at $co"
}

cmd_add() {
  local pin=$2 path=$3 start=$4 end=$5 name=$6 repo id n base
  plan_of "$1"; tables_whole; pin_of "$pin"
  is_pos_int "$start" && is_pos_int "$end" && [ "$start" -le "$end" ] || die "start and end are line numbers, start <= end"
  [[ $name != *[[:space:]]* && -n $name ]] || die "the name is one word"
  [[ $path != *$'\t'* ]] || die "a path may not contain a TAB"
  [ -f "$TOPIC/topic.kv" ] || die "no topic.kv in $TOPIC"
  kv_load "$TOPIC/topic.kv"; repo=${KV[repo]:-}
  [ -n "$repo" ] && [ "$(common_dir "$repo")" = "$(common_dir "$PIN_PATH")" ] \
    || die "pin $pin is not a worktree of the product repository (topic.kv repo); anchors are registered only there"
  [ "$(git -C "$PIN_PATH" cat-file -t "$PIN_SHA:$path" 2>/dev/null)" = blob ] || die "$path is not a file at pin $pin"
  git -C "$PIN_PATH" show "$PIN_SHA:$path" > "$TMP/old" || die "cannot read $path at pin $pin"
  n=$(awk 'END { print NR }' "$TMP/old")
  [ "$end" -le "$n" ] || die "$path has $n lines at pin $pin; the region ends at $end"
  awk -v a="$start" -v b="$end" 'NR >= a && NR <= b' "$TMP/old" > "$TMP/region"
  grep -qF -- "$name" "$TMP/region" || die "\"$name\" does not occur in lines $start-$end of $path at pin $pin"
  if [ "$pin" = tip ]; then   # only lines the topic branch wrote: any other the target can still change
    hdr_get "$TOPIC/plan.amend" base; base=$REPLY
    [ -n "$base" ] && git -C "$PIN_PATH" blame --line-porcelain -L "$start,$end" "$base..$PIN_SHA" -- "$path" > "$TMP/new" 2> /dev/null \
      || die "cannot tell which lines of $path the topic branch wrote: plan.amend names where the branch starts as its base"
    n=$(awk '/^\t/ { next } NF >= 3 && $1 ~ /^[0-9a-f]+$/ && $3 ~ /^[0-9]+$/ { l = $3 } $0 == "boundary" { printf " %s", l }' "$TMP/new")
    [ -z "$n" ] || die "lines$n of $path are as they were where the topic branch starts: the pin tip takes only lines the branch wrote; register the others on a pin on the target's side, where a change the target makes to them is seen"
  fi
  n=0
  [ ! -f "$PLAN/anchors" ] || n=$(cut -f1 "$PLAN/anchors" | sed -n 's/^a\([0-9][0-9]*\)$/\1/p' | sort -n | tail -1)
  id=a$(( ${n:-0} + 1 ))
  append_row "$PLAN/anchors" "$id" "$pin" "$path" "$start" "$end" "$name"
  echo "$PROG: $id = $path $start-$end at pin $pin"
  echo "  first: $(sed -n 1p "$TMP/region")"
  echo "  last:  $(sed -n '$p' "$TMP/region")"
}

cmd_rm() {
  plan_of "$1"; tables_whole
  [ -f "$PLAN/anchors" ] && [ -n "$(awk -F'\t' -v x="$2" '$1 == (x "")' "$PLAN/anchors")" ] || die "no anchor $2"
  NEW_ANCHORS="$TOPIC/.anchors.new.$$"
  awk -F'\t' -v x="$2" '$1 != (x "")' "$PLAN/anchors" > "$NEW_ANCHORS" && mv "$NEW_ANCHORS" "$PLAN/anchors" || die "cannot write $PLAN/anchors"
  echo "$PROG: removed $2"
}

# compare <commit> [<only this pin> [<tip>]]: prints one line per anchor and,
# for a changed one, the file's diff; writes "id<TAB>result<TAB>new start<TAB>new
# end" to $TMP/results. rc 0 when every compared anchor is same or moved. With
# a tip, the anchors of the pin named tip, the topic branch's, are compared
# with it, or left out when it is "-".
compare() {
  local commit=$1 only=${2:-} tip=${3:-} at id pin path start end name res ns ne old new failed=0 n=0 s=0 m=0 c=0 x=0 i=0
  local -A seen=() got=()
  : > "$TMP/results"
  [ -f "$PLAN/anchors" ] || { echo "$PROG: no anchors are registered"; return 0; }
  while IFS=$'\t' read -r id pin path start end name; do
    [ -z "$only" ] || [ "$pin" = "$only" ] || continue
    at=$commit; [ -z "$tip" ] || [ "$pin" != tip ] || at=$tip
    [ "$at" != - ] || continue
    pin_of "$pin"
    [ -n "${seen[$pin]:-}" ] || git -C "$PIN_PATH" rev-parse -q --verify "$at^{commit}" > /dev/null \
      || die "$at is not a commit in the repository of pin $pin"
    seen[$pin]=1; n=$((n + 1))
    if [ -z "${got[$pin $path]:-}" ]; then   # a file is read once for all its anchors: as the pin has it, and as the commit has it
      i=$((i + 1)); got[$pin $path]=$i
      git -C "$PIN_PATH" show "$PIN_SHA:$path" > "$TMP/old.$i" 2>/dev/null || rm -f "$TMP/old.$i"
      git -C "$PIN_PATH" show "$at:$path" > "$TMP/new.$i" 2>/dev/null || rm -f "$TMP/new.$i"
    fi
    old="$TMP/old.${got[$pin $path]}"; new="$TMP/new.${got[$pin $path]}"
    [ -f "$old" ] || die "anchor $id: $path does not exist at pin $pin"
    if [ ! -f "$new" ]; then
      echo "$PROG: $id missing  $path $start-$end  $name"; x=$((x + 1)); failed=1
      printf '%s\tmissing\t-\t-\n' "$id" >> "$TMP/results"; continue
    fi
    res=$(locate "$old" "$start" "$end" "$new") || die "anchor $id: lines $start-$end are not in $path at pin $pin"
    read -r res ns ne <<< "$res"
    case $res in
      same)  s=$((s + 1)); echo "$PROG: $id same     $path $start-$end  $name" ;;
      moved) m=$((m + 1)); echo "$PROG: $id moved    $path $start-$end -> $ns-$ne  $name" ;;
      changed)
        c=$((c + 1)); failed=1; echo "$PROG: $id changed  $path $start-$end  $name"
        git -C "$PIN_PATH" diff "$PIN_SHA" "$at" -- ":(top,literal)$path" | sed 's/^/    /' ;;
    esac
    printf '%s\t%s\t%s\t%s\n' "$id" "$res" "${ns:--}" "${ne:--}" >> "$TMP/results"
  done < <(rows_good "$PLAN/anchors" 6)
  echo "$PROG: $n anchors · $s same · $m moved · $c changed · $x missing"
  return $failed
}

cmd_check() {
  plan_of "$1"; tables_whole
  compare "$2" "" "${3:-}"
}

# The new tables are written beside plan/ first, so a write that fails stops
# before anything has moved; the checkout moves next, the tables last.
cmd_repin() {
  local pin=$2 commit=$3 full
  plan_of "$1"; tables_whole; pin_of "$pin"
  full=$(git -C "$PIN_PATH" rev-parse -q --verify "$commit^{commit}") || die "$commit is not a commit in the repository of pin $pin"
  [ -z "$(git -C "$PIN_PATH" status --porcelain --untracked-files=no)" ] || die "the pin's checkout has modified tracked files: $PIN_PATH"
  compare "$full" "$pin" || die "pin $pin stays where it is: remove or re-register the anchors that are changed or missing, then repin"
  NEW_PINS="$TOPIC/.pins.new.$$"
  awk -F'\t' -v OFS='\t' -v n="$pin" -v s="$full" '$1 == (n "") { $3 = s } { print }' "$PLAN/pins" > "$NEW_PINS" || die "cannot write beside $PLAN"
  if [ -f "$PLAN/anchors" ]; then
    NEW_ANCHORS="$TOPIC/.anchors.new.$$"
    awk -v res="$TMP/results" '
      BEGIN { FS = OFS = "\t"; while ((getline line < res) > 0) { split(line, f, "\t"); if (f[2] == "moved") { ns[f[1]] = f[3]; ne[f[1]] = f[4] } } }
      ($1 in ns) { $4 = ns[$1]; $5 = ne[$1] }
      { print }' "$PLAN/anchors" > "$NEW_ANCHORS" || die "cannot write beside $PLAN"
  fi
  git -C "$PIN_PATH" checkout -q --detach "$full" || die "cannot move the checkout $PIN_PATH to $full; nothing was changed"
  [ -z "$NEW_ANCHORS" ] || mv "$NEW_ANCHORS" "$PLAN/anchors" || die "the checkout is at $full, and plan/anchors and plan/pins were not rewritten"
  mv "$NEW_PINS" "$PLAN/pins" || die "the checkout is at $full and plan/anchors is rewritten, and plan/pins still names the old commit for $pin"
  echo "$PROG: pin $pin = $full"
}

usage="usage: anchor.sh pin <topic> <name> <checkout> | add <topic> <pin> <path> <start> <end> <name> | rm <topic> <id> | check <topic> <commit> [<tip>] | repin <topic> <pin> <commit>"
case ${1:-} in
  pin)   [ $# -eq 4 ] || die "$usage"; cmd_pin "$2" "$3" "$4" ;;
  add)   [ $# -eq 7 ] || die "$usage"; cmd_add "$2" "$3" "$4" "$5" "$6" "$7" ;;
  rm)    [ $# -eq 3 ] || die "$usage"; cmd_rm "$2" "$3" ;;
  check) [ $# -eq 3 ] || [ $# -eq 4 ] || die "$usage"; cmd_check "${@:2}" ;;
  repin) [ $# -eq 4 ] || die "$usage"; cmd_repin "$2" "$3" "$4" ;;
  *) die "$usage" ;;
esac
