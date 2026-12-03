#!/usr/bin/env bash
# What the self-checks share: section dispatch, the words their cases are
# written in, and cleanup. Callers set SECTIONS, WEIGHTS, HERE and ROOT before
# calling section_cli.

section_manifest() {
  local prefix=$1 i
  for i in "${!SECTIONS[@]}"; do
    printf '%s\t%s\tbash %q --section %q\n' "${WEIGHTS[$i]}" "$prefix:${SECTIONS[$i]}" "$HERE/self-check.sh" "${SECTIONS[$i]}"
  done
}

section_cli() {
  local prefix=$1 M rc
  shift
  if [ $# -eq 0 ]; then
    M=$(mktemp "${TMPDIR:-/tmp}/$prefix-manifest.XXXXXX") || exit 2
    trap 'rm -f "$M"' EXIT
    section_manifest "$prefix" > "$M"
    bash "$ROOT/tools/schedule.sh" "$M"; rc=$?
    rm -f "$M"; trap - EXIT; exit "$rc"
  fi
  case ${1:-} in
    --manifest) section_manifest "$prefix"; exit ;;
    --section)
      SECTION=${2:-}
      case " ${SECTIONS[*]} " in *" $SECTION "*) ;; *) echo "usage: $0 --section <${SECTIONS[*]}>"; exit 2 ;; esac ;;
    *) echo "usage: $0 [--section <${SECTIONS[*]}>]"; exit 2 ;;
  esac
}

section() { SECTION_AT=$1; [ "$SECTION" = "$1" ]; }
# Each section closes with `fi; section_end`, one line, the rest of which an
# error that stops the section skips; a suite's last line asks section_ended,
# which fails, by name, a selected section that did not reach its end.
section_end() { [ "$SECTION_AT" != "$SECTION" ] || SECTION_ENDED=1; }
section_ended() { [ -n "${SECTION_ENDED:-}" ] || { echo "  FAIL section $SECTION stopped before its end"; return 1; }; }

suite_cleanup() {
  # The unique temporary path also catches children detached from this shell's
  # job table; nothing outside this suite matches it. Each of its tmux servers,
  # named SOCK or SOCK and one letter, is ended and its socket file removed by
  # path: a server leaves the file behind, even one that exited before this.
  local T=$1 SOCK=$2 job s d="${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)"
  pkill -KILL -f "$T/" 2>/dev/null
  for job in $(jobs -pr); do
    pkill -P "$job" 2>/dev/null
    kill "$job" 2>/dev/null
  done
  for s in "$d/$SOCK" "$d/$SOCK"[a-z]; do tmux -S "$s" kill-server 2>/dev/null; rm -f "$s"; done
  rm -rf "$T"
}

# A case: run a command, then expect its exit code and what its output holds; is compares two values.
PASS=0; FAIL=0; OUT=""; RC=0
ok() { PASS=$((PASS + 1)); echo "  ok   $1"; }
no() { FAIL=$((FAIL + 1)); echo "  FAIL $1"; printf '%s\n' "$OUT" | sed 's/^/         /'; [ -z "${CHECK_STOP_AT_FAIL:-}" ] || exit 1; }   # stop at the first failure when asked
run() { OUT=$("$@" 2>&1); RC=$?; }
expect() { # <label> <rc> [<text the output must contain>]...
  local label=$1 want=$2 s; shift 2
  [ "$RC" -eq "$want" ] || { no "$label (rc $RC, expected $want)"; return; }
  for s in "$@"; do [[ $OUT == *"$s"* ]] || { no "$label (output lacks: $s)"; return; }; done
  ok "$label"
}
is() { if [ "$2" = "$3" ]; then ok "$1"; else OUT="got: $2"$'\n'"wanted: $3"; no "$1"; fi; }
# every line of a frame fits 74 columns, but a command that attaches to a session
fits() { awk '!/ attach -r -t / { s = $0; gsub(/[\200-\277]/, "", s); if (length(s) > 74) bad = 1 } END { exit bad }' <<< "$1"; }
told_turn_end() { tail -n "$(wc -l < "$ROOT/runner/turn-end.md")" "$1" | cmp -s - "$ROOT/runner/turn-end.md"; }   # <input>: it ends with the runner's turn-end constraint
