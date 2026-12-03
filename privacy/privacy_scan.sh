#!/usr/bin/env bash
# privacy_scan.sh — deployment-layer guard: nothing private reaches this repo.
#
# This repository is public and project-agnostic, and it learns from private
# work: every observation and measurement starts life inside a real project.
# This is the mechanical half of keeping the two apart (AGENTS.md's privacy
# contract carries the writing half). Three sources:
#
#   built-in   shapes that are private in ANY deployment — home-directory paths,
#              e-mail addresses, credentials, private network addresses. They
#              are committed below and run everywhere, CI included.
#   denylist   the words only YOU know are private — company, project, module,
#              repository, host, internal-tool and people names. One extended
#              regex per line (# comments), case-insensitive, matched against
#              each line's text (so `^` is the start of that text), read from
#                .privacy-denylist                               (repo root, gitignored)
#                ${XDG_CONFIG_HOME:-~/.config}/workflows/privacy-denylist
#              and never committed: a list of private names is itself private.
#   private repos  the repositories this repo must never cite — one path per
#              line (# comments, a leading ~ expanded), each a repository's top
#              directory or a bare repository, read from
#                .privacy-repos                                  (repo root, gitignored)
#                ${XDG_CONFIG_HOME:-~/.config}/workflows/privacy-repos
#              Every run of 7 to 64 hex digits in the scanned text is looked up
#              in each: a run that begins the id of an object there is a
#              finding (a ref NAMED like a run is no object), unless this
#              repository holds every object the run begins there (git's empty
#              tree is in every repository). A commit SHA is a private name no
#              pattern can know, so this is what keeps this repository citing
#              none. A listed repository is asked with the GIT_DIR a hook
#              exports cleared: a hook in a linked worktree carries one, and
#              git would otherwise answer from THIS repository. Its whole
#              object store (and every alternate's, as deep as git follows
#              them) must be readable: git skips what it cannot read, and a
#              skipped object is a silent pass.
#
# "Repo root" is the main worktree's, read from a linked worktree as well; a
# run that finds neither local list says so on stderr. Both lists grow after
# text is published, and a published commit cannot be withdrawn: refusing it
# again at every whole-history reading only teaches --no-verify. `git config
# privacy.published <rev>` names a commit the remote already has; the two local
# lists skip every commit it reaches, and the built-in shapes still read them.
# Never set it ahead of the remote.
#
# A line of FILE CONTENT whose text carries the marker `privacy-scan: allow` is
# exempt — for the rare fixture that must spell a shape. A path, a header, a
# message, an identity or a ref name is never exempt, whatever it carries. The
# marker is visible in review, which is the point: an exemption nobody can see
# is how a leak ships. The scanner's own three files (this one, its readers
# and its self-test) spell the shapes they refuse, so the BUILT-IN shapes
# skip what a file holds when its name says it is one of them: in the index,
# a commit, a tree a ref names and --all, a path privacy/<name> or the bare
# name at the top of the tree (a scratch copy's, and this repository's own
# top too); for a path given as an argument, one of the three files however
# it is spelled, or any file spelled exactly privacy/<name> or <name>.
# BOUNDARY: a symlink so named is read as its target by a path argument and
# by --all, and skipped like content by the index, commit and tree readings.
# The two local lists read all of it like any file, and every path is read
# like any path; a directory of such a name, or the name anywhere else, is
# read like any other.
#
# What a commit publishes is read whole: the commit IDENTITY too. Author and
# committer travel with every commit and are published by the push exactly
# like its content; a private address set in a global git config is the
# easiest leak there is — which is the pre-commit door's business, since that
# identity is the one about to be made here and is this machine's. An identity
# a commit or tag ALREADY carries may be anyone's (the tree is public and takes
# other people's commits), so the e-mail shape does not read one; every other
# rule still does, and a commit made outside `git commit` (commit-tree, a
# rebase) never meets the pre-commit hook at all — which is why pre-push scans
# what it publishes: every pushed ref's NAME and what it names (a tag's chain,
# a blob or a tree), and every commit the remote does not have yet — every
# header (a signature included: nothing verifies what a header holds), the
# message, and the added paths and lines. An identity is read without the time
# and zone git writes after it (digits, a blank, a sign and digits); a tail of
# any other shape is read with it. Every byte is read: a binary file's
# content (git's `binary` and `-diff` attributes and diff drivers overridden),
# an empty file's path, an empty directory's name (a tree git lists only when
# asked), a symlink's target, a submodule's commit id. NUL bytes
# are dropped before anything is matched, and a line feed or a tab in a path
# reads as a blank. A rename or a copy reads as an addition, and a type change
# as one. BOUNDARY: a commit that only DELETES text publishes nothing new.
#
# A commit message is read the way git will keep it (commit-msg sees it before
# git cleans it). A message git does not edit (`-m`, `-F`: the hook's
# GIT_EDITOR is `:`), or keeps as written (`commit.cleanup` verbatim or
# whitespace), is read whole. An edited one is read as git's default cleanup
# keeps it: comment lines dropped (a template names the branch and the
# untracked files), and nothing after the cut line `commit -v` writes — git's
# exact scissors line followed by a comment line; under
# `commit.cleanup=scissors` the comment lines above the cut are kept and read.
# A comment line starts with the comment character git is configured with
# (`core.commentString` on a git that reads it — 2.45 and later — else
# `core.commentChar`, else `#`; an empty value, which git itself refuses,
# reads as `#`). BOUNDARY: that git may hold the two keys as ONE variable, in
# which case the later of them in the config file wins and reading
# `core.commentString` first would differ where a file sets `core.commentChar`
# after it. This host runs 2.25.1 and cannot answer it; one `--self-test`
# and one real commit with both keys set in the opposite order, on a git of
# 2.45 or later, would: if the message is not read as git keeps it, the rule
# becomes "ask git for the later of the two". With `auto`, which a hook
# cannot resolve, the message is read whole.
# COMMIT_MSG_WHOLE=1 reads every line (CI, over published messages).
# BOUNDARY: a `--cleanup` given on the command line is invisible to a hook,
# and so is git's scissors line typed by hand in an edited message; what such
# a commit keeps is read again by pre-push and CI, which read every published
# message whole.
#
# A scan that cannot run, or cannot read everything it was asked to, refuses
# (exit 2) after printing what it did find: no temporary directory or file;
# --staged, --tags or --all outside a repository; a path argument that is no
# file; a list that exists but cannot be read; a denylist line that is no
# extended regex; a listed path that is no repository's top, or whose object
# store cannot be read whole; a published baseline that names no commit; a tag
# chain deeper than 64; refs --tags cannot read whole; any git read that fails.
# What it reads is copied only into a temporary directory only its owner
# can enter, removed on exit or interrupt (an interrupted scan exits 130).
#
# usage:
#   privacy_scan.sh --staged           added lines and paths in the git index, plus the
#                                      author and committer the commit will carry (pre-commit)
#   privacy_scan.sh --message <file>   a commit message, as git will keep it (commit-msg)
#   privacy_scan.sh --message-lines <file>
#                                      print the exact lines git will keep, one
#                                      per line (no scan; the commit-msg hook
#                                      reads its message through this, one engine)
#   privacy_scan.sh --commits <rev>... headers, message, added paths and lines of every
#                                      commit `git rev-list` names (CI)
#   privacy_scan.sh --tags [<tag>...]  the named tags, or every one in the repository: an
#                                      annotated tag's name, tagger and message, and a blob's
#                                      or tree's content wherever a tag leads to one (CI)
#   privacy_scan.sh --push <remote>    what a push publishes, read from pre-push's stdin
#                                      (the remote name is pre-push's, and unused): ref names,
#                                      what each ref names, and each new commit's headers,
#                                      message, added paths and lines
#   privacy_scan.sh --all              every tracked and unignored path and what it holds
#                                      (CI, manual audit), from any directory of the checkout
#   privacy_scan.sh --self-test        prove every reading fires, and public shapes do not
#   privacy_scan.sh <path>...          the given files
# exit: 0 clean · 1 findings (each printed as place: label: text) · 2 usage, or the scan
#       could not read everything (findings, if any, are printed first) · 3 UNSOUND: the
#       controls below did not fire, so this run gives no verdict at all
#
# EVERY READING RUNS THE CONTROLS FIRST. A scanner that found nothing and one
# that cannot see print the same nothing, so before any verdict this proves on
# planted lines that each built-in rule still fires and still stays silent on
# the nearest shapes that do not match it — one character short where the rule
# states a length, and beside those the shapes a literal or bound edit would
# admit. What they do NOT cover on their own: they drive `scan_lines`, the
# sink every reading pipes into, and prove nothing about the READER that
# feeds it. The CENSUS closes that
# half: every clean verdict prints the lines and places that crossed the
# sink's mouth, so a reader blinded at run time (measured: `scan true` in a
# reader's place) prints `0 place(s), 0 line(s)` over a corpus that has
# content, and the blindness is visible in the verdict itself instead of
# passing as clean.
set -uo pipefail
export LC_ALL=C
# a context-line count in the environment outranks -U0, and would put context
# lines into the added lines patch_lines numbers
unset GIT_DIFF_OPTS

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SELF="privacy_scan.sh"
# The scanner's own three files spell the shapes it refuses: the engine and
# its self-test hold the control strings, the readers sit beside them. A
# reading gives what they hold kind s, which the built-in rules skip and the
# two local lists read like any file's content; their paths are read like any
# path. One predicate, three names, each as privacy/<name> or bare — at the
# top of any tree, and a path argument spelled so (the header states the
# whole of it); the name anywhere else is any file's. files_to_lines asks the
# file's identity first; the readers file mirrors the predicate where a
# subshell cannot call it (the patch awk's env), and another engine file
# extends both.
TESTFILE="privacy_scan_selftest.sh"
READERS="privacy_scan_readers.sh"
SELFIS() { # a path from a reading -> rc 0 when it names one of this scanner's own three files
  case ${1#privacy/} in
    "$SELF" | "$TESTFILE" | "$READERS") return 0 ;;
    *) return 1 ;;
  esac
}
SCRIPT="$ROOT/$SELF"          # this file, kept: --self-test reassigns ROOT
ALLOW_MARK='privacy-scan: allow'
WORK=$(mktemp -d "${TMPDIR:-/tmp}/privacy_scan.XXXXXX") \
  || { echo "privacy_scan: no temporary directory — nothing was scanned" >&2; exit 2; }
FAILED="$WORK/failed"
trap 'chmod -R u+rwX "$WORK" 2>/dev/null; rm -rf "$WORK"' EXIT   # a fixture killed inside its chmod window locks a dir rm cannot enter
trap 'exit 130' INT TERM

# label<TAB>extended regex. Kept to shapes that are private wherever they
# appear, so the list needs no per-deployment tuning and CI can run it.
BUILTIN=$(cat <<'EOF'
home-path	/Users/[A-Za-z0-9._-]+/|/home/[A-Za-z0-9._-]{2,}/|[A-Za-z]:\\Users\\
email	[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}
private-key	-----BEGIN [A-Z ]*PRIVATE KEY-----
aws-key	AKIA[0-9A-Z]{16}
github-token	gh[pousr]_[A-Za-z0-9]{36}
slack-token	xox[abposr]-[A-Za-z0-9-]{10,}
api-key	sk-[A-Za-z0-9_-]{24,}
private-ip	(^|[^0-9.])(10\.[0-9]{1,3}|192\.168|172\.(1[6-9]|2[0-9]|3[01]))\.[0-9]{1,3}\.[0-9]{1,3}\.?([^0-9.]|$)
EOF
)

# ONE CONTROL PER RULE ABOVE: a line that MUST be found, and a line that must
# NOT be. label<TAB>positive<TAB>negative, and every label of BUILTIN owes a
# row here — a rule added without one is itself a control failure, so the two
# tables cannot drift apart. The pair must hold the rule's bounds from BOTH
# sides: the positive exercises the widest shape the rule admits (its longest
# quantifier run, its fullest literal), so a rule weakened to admit LESS stops
# finding it, and the negative holds the nearest shapes that must not match —
# one character short where the rule states a length, and beside that the
# shapes a literal edit would admit (a word swapped for the one the rule names,
# a digit turned, a bound stepped past) — so a rule weakened to admit MORE
# starts reporting it. A negative that is merely SOMEWHERE below the bound
# proves nothing on either side.
CONTROL=$(cat <<'EOF'
home-path	a path /home/someone/x here	a path /home/x/file here
email	mail a.b@corp-private.test here	mail x@y.z here
private-key	-----BEGIN PRIVATE KEY-----	-----BEGIN PUBLIC KEY----- or -----BEGIN PRIVATE KEY----
aws-key	id AKIA0123456789ABCDEF here	id AKIA0123456789ABCDE here
github-token	tok ghp_0123456789012345678901234567890aBcde	tok ghp_0123456789012345678901234567890aBcd
slack-token	hook xoxb-Ab1-cdefgh here	hook xoxb-Ab1-cdefg here
api-key	key sk-Ab1_cdefghijklmnopqrstuv here	key sk-Ab1_cdefghijklmnopqrstu here
private-ip	db at 10.123.456.789 here	db at 11.1.2.3 or 10.1.2.3333 here
EOF
)

# THE READERS: the engine's second
# file holds every reader and the sink; the engine keeps the verdicts.
# Sourced unconditionally — a scanner that cannot read has nothing to say.
# shellcheck source=privacy_scan_readers.sh
. "$ROOT/privacy_scan_readers.sh"

# THE CONTROLS, run before any verdict. A scanner that found nothing and a
# scanner that CANNOT SEE print the same line — nothing. A check whose
# silence is its verdict shows first that it can fire, and this is the
# instrument that matters most for: what this misses, nothing else looks for.
# They drive `scan_lines`, the same function every reading pipes into, because
# a control down a different path proves nothing about this one. One call
# over sixteen lines, against a ~0.4s `--all` scan of a fresh clone at loadavg 2.0.
# On any failure it prints UNSOUND and gives NO verdict — rc 3, its own
# status, so neither `-eq 0` nor `-eq 1` can read it as an answer, and
# distinct from 2, which says a reading could not be completed.
controls() {
  local label pos neg bad=() out_p out_n
  # no blank-line guard in these four loops: both tables are command
  # substitutions, which strip trailing newlines, so no iteration ever sees an
  # empty label — a guard that cannot fire has no witness
  while IFS=$'\t' read -r label _; do
    [[ $CONTROL == "$label"$'\t'* || $CONTROL == *$'\n'"$label"$'\t'* ]] \
      || bad+=("$label: a rule with no control")
  done <<< "$BUILTIN"
  while IFS=$'\t' read -r label pos neg; do
    [[ $BUILTIN == "$label"$'\t'* || $BUILTIN == *$'\n'"$label"$'\t'* ]] \
      || bad+=("$label: a control for no rule")
  done <<< "$CONTROL"
  # ONE pass over both halves: the place tells them apart, so the whole
  # control is a single reading of the function a real scan pipes into
  local st
  out_p=$(while IFS=$'\t' read -r label pos neg; do
            printf 'c\tctl-pos:%s\t%s\nc\tctl-neg:%s\t%s\n' "$label" "$pos" "$label" "$neg"
          done <<< "$CONTROL" | scan_lines; printf '\n%s' "${PIPESTATUS[1]}")
  st=${out_p##*$'\n'}; out_p=${out_p%$'\n'*}
  # THE MACHINERY FAILING IS NOT A RULE FAILING, and it does not exit here.
  # If `scan_lines` could not start at all it has said why on stderr; this
  # RECORDS it the way every other unreadable thing is recorded and returns,
  # so the reading below meets the same failure and refuses through the one
  # path that was already armed for it. Exiting here instead was measured to
  # shadow four decisions that had witnesses — the status mapping in `scan`,
  # its reader-status half, `scan_lines`' drain, and the dispatcher's own rc 2
  # branch all became unreachable, because the only case that distinguished
  # them was this one. Soundness is not traded away: a run that could not
  # control itself has a non-empty record of it, and a non-empty record is a
  # refusal whatever the reading then returns, so no verdict is ever given
  # having skipped these controls.
  if [ "$st" != 0 ]; then
    fail "the controls could not run, so nothing below was proved readable"
    return
  fi
  while IFS=$'\t' read -r label pos neg; do
    [[ $out_p == "ctl-pos:$label: $label: "* || $out_p == *$'\n'"ctl-pos:$label: $label: "* ]] \
      || bad+=("$label: a planted instance was NOT found")
    ! [[ $out_p == "ctl-neg:$label: $label: "* || $out_p == *$'\n'"ctl-neg:$label: $label: "* ]] \
      || bad+=("$label: a line that is not one was reported")
  done <<< "$CONTROL"
  [ ${#bad[@]} -eq 0 ] && return
  echo "$SELF: UNSOUND — this run gives no verdict:" >&2
  printf '  %s\n' "${bad[@]}" >&2
  exit 3
}

scan() { # reader [args] -> $out (the findings) and $rc (0 read whole · 2 could not)
  controls
  local st
  # the scan-scoped git reads: one config + one common-dir probe serve every
  # reader of THIS scan (a local dies with the call, so nothing stale outlives
  # it; a drive outside scan() — the self-test's in-process calls — finds the
  # flags unset and reads fresh)
  local sc_pub_set= sc_published= sc_common=
  if sc_published=$(g config privacy.published 2>/dev/null); then sc_pub_set=1; fi
  sc_common=$(cd "$ROOT" && g rev-parse --git-common-dir 2>/dev/null)
  out=$("$@" | scan_lines; printf '\n%s' "${PIPESTATUS[*]}")
  st=${out##*$'\n'}; out=${out%$'\n'*}
  case "$st" in
    "0 0") rc=0 ;;
    "0 2") rc=2 ;;
    *)     fail "a reading ended with status $st"; rc=2 ;;
  esac
}

# Non-vacuity: every rule above has an arm here that fails when the rule is
# removed — each shape's every alternative on its own line, compared as the
# exact finding it prints; the public shapes beside them; every reading the
# header names, run as the hooks and CI run it; and every way a scan can fail
# to read what it was asked to. Isolated from this machine and from any hook
# that runs it: no local lists, no global or system git config or attributes,
# no repository inherited, and git never looks above the test's directory.
st_tree() { # repository; "mode oid path" lines on stdin -> a tree holding them, paths nested as written
  local idx mode oid path
  idx=$(mktemp "$WORK/index.XXXXXX") && rm -f "$idx" || return 1
  while read -r mode oid path; do
    GIT_INDEX_FILE=$idx git -C "$1" update-index --add --cacheinfo "$mode,$oid,$path" || return 1
  done
  GIT_INDEX_FILE=$idx git -C "$1" write-tree
  rm -f "$idx"
}


# The self-test is a file of its own. The engine keeps --self-test (the
# dispatcher below) and sources the test here; self_test expects the whole
# engine environment. The source is CONDITIONAL: a copy of the engine without
# it (a fixture, a deployment that ships less) must still scan — the
# self-test is what needs that file, and it says so when it is asked for
# and missing.
# shellcheck source=privacy_scan_selftest.sh
if [ -f "$ROOT/privacy_scan_selftest.sh" ]; then
  . "$ROOT/privacy_scan_selftest.sh"
fi
case "${1:-}" in
  --self-test)
    if ! type self_test >/dev/null 2>&1; then
      echo "privacy_scan: --self-test needs privacy_scan_selftest.sh beside privacy_scan.sh" >&2
      exit 2
    fi
    self_test; exit $? ;;
  --staged)
    g rev-parse --git-dir > /dev/null 2>&1 || { echo "privacy_scan: not a git repository" >&2; exit 2; }
    scan staged_reader ;;
  --message)
    [ -f "${2:-}" ] && [ -r "${2:-}" ] || { echo "privacy_scan: --message needs a readable file" >&2; exit 2; }
    scan message_lines "$2" ;;
  --message-lines)
    [ -f "${2:-}" ] && [ -r "${2:-}" ] || { echo "privacy_scan: --message-lines needs a readable file" >&2; exit 2; }
    # a printer, not a scan: no findings block runs here — but a read fault
    # is still a refusal, never a partial message
    kept_lines "$2"; krc=$?
    if [ -s "$FAILED" ]; then
      awk '!seen[$0]++ { print "  " $0 }' "$FAILED" >&2 2>/dev/null
      exit 2
    fi
    exit $krc ;;
  --commits)
    shift
    [ $# -ge 1 ] || { echo "privacy_scan: --commits needs rev-list arguments" >&2; exit 2; }
    g rev-list "$@" > /dev/null 2>&1 || { echo "privacy_scan: --commits: git rev-list $* failed" >&2; exit 2; }
    scan commit_lines "$@" ;;
  --tags)
    shift
    g rev-parse --git-dir > /dev/null 2>&1 || { echo "privacy_scan: not a git repository" >&2; exit 2; }
    objs=()
    if [ $# -ge 1 ]; then
      for t in "$@"; do
        o=$(g rev-parse -q --verify "refs/tags/$t" 2>/dev/null) || o=$(g rev-parse -q --verify "$t" 2>/dev/null) \
          || { echo "privacy_scan: --tags: no such object '$t'" >&2; exit 2; }
        objs+=("$o")
      done
    else
      # for-each-ref passes over a refs directory it cannot read, and says
      # nothing; the common dir g prints is relative to where g runs
      refs=$(g_top && cd "$G_TOP" && cd "$(g rev-parse --git-common-dir)" && pwd -P)/refs
      bad=$(unreadable_under "$refs"); [ -z "$bad" ] || fail "cannot read $bad"
      while IFS= read -r o; do objs+=("$o"); done < <(g for-each-ref --format='%(objectname)' refs/tags || fail "git for-each-ref failed")
    fi
    scan tag_lines ${objs[@]+"${objs[@]}"} ;;
  --push)
    [ -n "${2:-}" ] || { echo "privacy_scan: --push needs the remote name (pre-push's first argument)" >&2; exit 2; }
    scan push_lines "$2" ;;
  --all)
    # the CALLER's checkout, from any directory of it (the contract above) —
    # never the engine's home: an engine kept in privacy/ listed privacy/
    # alone from there (measured), and CI's whole-checkout sweep read that
    git rev-parse --git-dir > /dev/null 2>&1 || { echo "privacy_scan: --all: not a git repository" >&2; exit 2; }
    top=$(git rev-parse --show-toplevel 2>/dev/null) && [ -n "$top" ] \
      || { echo "privacy_scan: --all: a bare repository holds no checkout" >&2; exit 2; }   # a git before 2.25 prints nothing there, and succeeds
    cd "$top" || exit 2
    scan all_lines ;;
  -h|--help|'')
    awk 'NR == 1 { next } !/^#/ { exit } { sub(/^# ?/, ""); print }' "${BASH_SOURCE[0]}"
    [ -n "${1:-}" ] && exit 0 || exit 2 ;;
  -*)
    echo "privacy_scan: unknown option '$1'" >&2; exit 2 ;;
  *)
    scan files_to_lines "$@" ;;
esac

[ -n "$(list_files denylist)$(list_files repos)" ] \
  || echo "privacy_scan: note — no local denylist or private-repository list was found; built-in shapes only" >&2
[ -n "$out" ] && out=$(printf '%s\n' "$out" | awk '!seen[$0]++') && printf '%s\n' "$out"
# A machinery failure is recorded in `$FAILED` before the reading runs, so
# the two tests cover one case; the rc test stays for a failure arriving
# mid-reading, which leaves `$FAILED` empty and rc 2.
if [ "$rc" -eq 2 ] || [ -s "$FAILED" ]; then
  echo "privacy_scan: the scan did not read everything it was asked to — refusing:" >&2
  awk '!seen[$0]++ { print "  " $0 }' "$FAILED" >&2 2>/dev/null
  exit 2
fi
if [ -n "$out" ]; then
  echo "privacy_scan: $(printf '%s\n' "$out" | command grep -c .) finding(s) — rewrite them in mechanism terms (a topic alias, a neutral path), or mark a deliberate fixture line with '$ALLOW_MARK'." >&2
  exit 1
fi
# THE CENSUS, on the clean verdict and nowhere else: `0 over 0 files` and
# `0 over the whole tree` are the same sentence without it, and a reader
# blinded at run time gives this very exit with the controls green (measured).
# One line, what the hooks will print per clean commit. The counts are what
# crossed the sink's mouth (see scan_lines): an empty corpus and an unread one
# still print the same `0 place(s), 0 line(s)` here, and what tells them apart
# is the corpus the CALLER knows it handed in — the census makes the reading
# say its range, it cannot make the caller honest.
if read -r c_np c_nl < "$WORK/scan.census" 2>/dev/null; then
  echo "privacy_scan: read $c_np place(s), $c_nl line(s) — the census this clean verdict stands on" >&2
fi
exit 0
