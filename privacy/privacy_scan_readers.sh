#!/usr/bin/env bash
# privacy_scan_readers.sh — the scanner's READERS: every
# function that turns a corpus into `kind\tplace\ttext` lines — the git
# wrappers, the sink (scan_lines) and every reader that feeds it. This
# file is NOT standalone: it is sourced from privacy_scan.sh and expects
# the engine environment (ROOT, SELF, TESTFILE, SELFIS, WORK,
# g, fail, ALLOW_MARK, FAILED). The engine keeps the verdicts (controls,
# scan, the census, the dispatcher).
# git on this repository, run from its TOP, with paths printed as bytes rather
# than escaped. Started below the top, git narrows what it reads to that
# subdirectory (ls-tree's listing; a porcelain diff under diff.relative, from
# 2.28), and the engine lives in privacy/. A hook's GIT_DIR and GIT_INDEX_FILE
# are kept: they name this repository and the index the commit is being made
# from (while GIT_DIR is set, git takes the directory it runs in as the top).
g_top() { # -> G_TOP: the top of ROOT's repository (ROOT where git names none), asked once per ROOT
  [ "${G_ROOT-}" = "$ROOT" ] && return
  G_ROOT=$ROOT; G_TOP=$(git -C "$ROOT" rev-parse --show-toplevel 2>/dev/null) && [ -n "$G_TOP" ] || G_TOP=$ROOT
}
g() { g_top; git -C "$G_TOP" -c core.quotePath=false "$@"; }

# git on a listed repository, with nothing a hook exported: inherited, those
# would point the question at this repository instead.
xg() {
  local r=$1; shift
  ( unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES \
          GIT_COMMON_DIR GIT_NAMESPACE GIT_PREFIX
    git -C "$r" "$@" )
}

fail() { # reason -> recorded; the scan goes on, and ends refusing (exit 2)
  { printf '%s\n' "$*" >> "$FAILED"; } 2>/dev/null || printf 'privacy_scan: %s\n' "$*" >&2
}

# Every diff this script reads: raw bytes whatever the attributes or drivers
# say, no rename or copy pairing, gitlinks as their commit id, fixed prefixes,
# and no context lines (a context line's shape is configurable), none kept to
# join two hunks either (diff.interHunkContext).
DIFF_OPTS="--no-color --no-ext-diff --no-textconv --text --no-renames --diff-filter=AMT
  --submodule=short --ignore-submodules=none --src-prefix=a/ --dst-prefix=b/ --inter-hunk-context=0"

# E-mail shapes that identify nobody: documentation domains, and the no-reply
# addresses git hosts hand out for exactly this purpose, on their own domains
# only — a no-reply address on any other domain names that domain.
# The identity of a commit or tag that already exists is git's own record of
# who made it, and in a public tree it may be anybody's. The e-mail shape is
# how an address in TEXT is caught; over such an identity it would refuse every
# contributor who does not use a no-reply address, so it does not read one.
# Every other rule still does: a denylisted word or domain, a private
# repository's object, an address the pre-commit door reads before the commit
# exists (`author ident`), all fire as before. BOUNDARY: a `mergetag` header
# carries a whole tag — identity and message together — and keeps the full
# rule, because the message half is content the push publishes.
published_identity() { # place -> rc 0 when it names an identity a commit or tag already carries
  case "$1" in
    'commit '*' author'|'commit '*' committer'|'tag '*' tagger') return 0 ;;
  esac
  return 1
}

email_is_public() { # address -> rc 0 when it identifies nobody
  case "$1" in
    *@example.com|*@example.org|*@example.net|*@*.example|*@*.invalid) return 0 ;;
    *@users.noreply.github.com|*@users.noreply.gitlab.com) return 0 ;;
    noreply@github.com|noreply@gitlab.com|noreply@anthropic.com) return 0 ;;
  esac
  return 1
}

list_files() { # list name -> every copy of that local list that exists, in reading order
  local common f root=$ROOT
  # the lists' documented home is the REPOSITORY root, which is the script
  # directory's parent when it is a git tree (the engine lives in privacy/);
  # a scratch copy with no .git keeps the script directory — the same
  # reading a root-level engine gave it
  [ -e "$ROOT/../.git" ] && root=$(cd "$ROOT/.." && pwd)
  {
    printf '%s\n' "$root/.privacy-$1"
    # a linked worktree's root is not the one holding the lists
    common=$(cd "$root" && cd "${sc_common:-$(g rev-parse --git-common-dir 2>/dev/null)}" 2>/dev/null && pwd)
    case "$common" in */.git) [ "${common%/.git}" = "$root" ] || printf '%s\n' "${common%/.git}/.privacy-$1" ;; esac
    printf '%s\n' "${XDG_CONFIG_HOME:-$HOME/.config}/workflows/privacy-$1"
  } | while IFS= read -r f; do
    if [ -e "$f" ] || [ -L "$f" ]; then printf '%s\n' "$f"; fi
  done
}

list_lines() { # list name -> its entries, comments and blank lines dropped; a list that cannot be read is a failure
  local f
  list_files "$1" | while IFS= read -r f; do
    command grep -vE '^[[:space:]]*(#|$)' "$f" 2>/dev/null || [ $? -eq 1 ] || fail "cannot read the list $f"
  done
}

denylist() { # -> label<TAB>regex per denylist line
  list_lines denylist | while IFS= read -r re; do
    printf 'denylist\t%s\n' "$re"
  done
}

private_repos() { # -> one listed repository path per line
  list_lines repos | while IFS= read -r p; do
    case "$p" in '~') p=$HOME ;; '~/'*) p=$HOME/${p#'~/'} ;; esac
    printf '%s\n' "$p"
  done
}

repo_top() { # path -> rc 0 when it is a repository's top directory, or a bare repository
  local want top
  want=$(cd "$1" 2>/dev/null && pwd -P) || return 1
  case "$(xg "$1" rev-parse --is-bare-repository 2>/dev/null)" in
    true)  top=$(xg "$1" rev-parse --absolute-git-dir 2>/dev/null) ;;
    false) top=$(xg "$1" rev-parse --show-toplevel 2>/dev/null) ;;
    *)     return 1 ;;
  esac
  [ -n "$top" ] && [ "$(cd "$top" 2>/dev/null && pwd -P)" = "$want" ]
}

unreadable_under() { # directories... -> the first path under them that cannot be read (a directory that cannot be listed, a file that cannot be opened)
  local d
  for d in "$@"; do
    find "$d" \( -type d -o -type f \) -exec sh -c '
      for f do
        if [ -d "$f" ]; then [ -r "$f" ] && [ -x "$f" ]; else [ -r "$f" ]; fi || { printf "%s\n" "$f"; exit 0; }
      done' sh {} + 2>/dev/null || printf '%s\n' "$d"
  done | sed -n '1p'   # sed reads to EOF: a producer under pipefail is never SIGPIPEd here
}

object_dirs() { # listed repository -> its object store (a physical path) and every alternate's, one per line
  local od
  od=$(cd "$1" 2>/dev/null && cd "$(xg "$1" rev-parse --git-path objects 2>/dev/null)" 2>/dev/null && pwd -P) \
    || { printf '%s\n' "$1/objects"; return; }
  alternate_dirs "$od" 0
}

alternate_dirs() { # object store, its depth -> it, then each store its alternates name, as deep as git reads them (six)
  local a
  printf '%s\n' "$1"
  [ "$2" -lt 6 ] && [ -f "$1/info/alternates" ] || return 0
  while IFS= read -r a; do
    case "$a" in ''|'#'*) continue ;; /*) ;; *) a=$1/$a ;; esac
    alternate_dirs "$a" $(($2 + 1))
  done < "$1/info/alternates"
}

hex_tokens() { # "place<TAB>text" lines -> every run of 7 to 64 hex digits in the text, lower case, once
  cut -f2- | command grep -aoE '[0-9A-Fa-f]{7,}' | awk 'length($0) <= 64 { print tolower($0) }' | sort -u
}

# "place<TAB>text" file -> "place<TAB>private-object<TAB>run" for every hex run
# that begins an object a listed repository holds and this one does not.
private_objects() {
  local repos toks r t bad
  repos=$(private_repos)
  [ -n "$repos" ] || return 0
  toks=$(hex_tokens < "$1")
  { : > "$1.named"; } 2>/dev/null || { fail "no temporary file for the private-repository lookup"; return; }
  while IFS= read -r r; do
    repo_top "$r" || { fail "privacy-repos: not a repository's top directory: $r"; continue; }
    bad=$(object_dirs "$r" | { ds=(); while IFS= read -r d; do ds+=("$d"); done; unreadable_under ${ds[@]+"${ds[@]}"}; })
    [ -z "$bad" ] || { fail "privacy-repos: $r: cannot read $bad"; continue; }
    while IFS= read -r t; do
      # every object whose id the run begins, never a ref the run happens to name
      xg "$r" rev-parse --disambiguate="$t" 2> "$1.err" | sed "s/^/$t /" >> "$1.named" \
        || fail "privacy-repos: $r: the lookup of $t failed"
      [ ! -s "$1.err" ] || fail "privacy-repos: $r: the lookup of $t: $(head -1 "$1.err")"
    done <<< "$toks"
  done <<< "$repos"
  # what this repository holds, asked by full object id (outside a repository: nothing)
  cut -d' ' -f2 "$1.named" | sort -u | g cat-file --batch-check='%(objectname) %(objecttype)' > "$1.own" 2>/dev/null
  awk -F'\t' '
    FILENAME == ARGV[1] { split($0, f, " "); if (f[2] != "missing") own[f[1]] = 1; next }
    FILENAME == ARGV[2] { split($0, f, " "); if (!(f[2] in own)) h[f[1]] = 1; next }
    { t = $0; sub(/^[^\t]*\t/, "", t)
      while (match(t, /[0-9A-Fa-f]+/)) {
        w = tolower(substr(t, RSTART, RLENGTH)); t = substr(t, RSTART + RLENGTH)
        if (w in h) printf "%s\tprivate-object\t%s\n", $1, w
      } }' "$1.own" "$1.named" "$1"
}

# Scan "kind<TAB>place<TAB>text" lines on stdin (kind c: a line of file
# content; s: a line one of the scanner's own files holds, which spells the
# shapes it refuses — the local lists read it, the built-in rules do not; m:
# anything else) and print a line per finding; rc 2 when it had no temporary
# file to scan from. One grep per rule over the whole stream; only the lines
# that hit are looked at again.
scan_lines() {
  local tmp label re opt place text hit src base rrc
  # a scan that cannot start still reads its input to the end, so no reader
  # upstream dies of a closed pipe
  tmp=$(mktemp "$WORK/scan.XXXXXX" 2>/dev/null) \
    || { echo "privacy_scan: no temporary file — nothing was scanned" >&2; cat > /dev/null; return 2; }
  # NUL bytes go first: grep reads a stream holding one as binary and prints
  # none of it. The marker exempts a line of file content (kind c or s) by
  # its text, and nothing else.
  # THE CENSUS IS COUNTED HERE, at the mouth of the sink: lines read and
  # distinct places read, written to ENVIRON["CENSUS"] at END. What crosses
  # this mouth is what the whole reading stood on, so a reader that went
  # blind (measured: `scan true` in place of a reader) counts ZERO here while
  # the controls pass and the verdict reads clean — and the census line the
  # dispatcher prints on that verdict is what makes the blindness visible.
  # Allow-marked lines count as read: they were read, and exempted on purpose.
  # what the local lists read: every line but those of a published commit
  : > "$tmp.pub"
  # scan() prices the git reads once per scan; a drive outside scan() (the
  # self-test's in-process calls) finds the flag unset and reads fresh —
  # a published-identity rewrite between two of those must show
  if [ -z "${sc_pub_set+x}" ]; then
    if sc_published=$(g config privacy.published 2>/dev/null); then sc_pub_set=1; else sc_pub_set=; fi
  fi
  if [ "$sc_pub_set" = 1 ]; then
    { g rev-list "$sc_published^{commit}" -- 2>/dev/null | cut -c1-8 > "$tmp.pub"; } \
      || { fail "privacy.published: not a commit here: $sc_published"; : > "$tmp.pub"; }
  fi
  # one pass writes the reading, both column halves, the published-filtered
  # threesome, and the census — which counts what was READ, before any filter
  tr -d '\000' | M=$ALLOW_MARK CENSUS="$WORK/scan.census" OUT="$tmp" awk '
    BEGIN { o = ENVIRON["OUT"]; printf "" > o; printf "" > (o ".p"); printf "" > (o ".t"); printf "" > (o ".local"); printf "" > (o ".local.p"); printf "" > (o ".local.t") }
    FILENAME == ARGV[1] { p[$1] = 1; next }
    {
      k = $0; sub(/\t.*/, "", k)
      r = $0; sub(/^[^\t]*\t/, "", r)
      t = r;  sub(/^[^\t]*\t/, "", t)
      pl = r; sub(/\t.*/, "", pl)
      if (!(pl in seen)) { seen[pl] = 1; np++ }
      nin++
      if (k != "m" && index(t, ENVIRON["M"])) next
      if (k != "s") { print r > o; print pl > (o ".p"); print t > (o ".t") }
      split(pl, c, " "); if (!(c[1] == "commit" && (c[2] in p))) {
        print r > (o ".local"); print pl > (o ".local.p"); print t > (o ".local.t") } }
    END { printf "%d %d\n", np, nin > ENVIRON["CENSUS"] }' "$tmp.pub" - \
    || { echo "privacy_scan: the temporary file could not be written — nothing was scanned" >&2; cat > /dev/null; return 2; }
  # each rule reads the text column alone, so `^` is where the text starts; a
  # hit's place comes back by its line number
  syn_probe() { # regex, label -> rc 1 with the refusal recorded when no ERE
    command grep -E -- "$1" < /dev/null > /dev/null 2>&1
    local rrc=$?
    [ "$rrc" -le 1 ] || { fail "$2: not an extended regex: $1"; return 1; }
  }
  while IFS=$'\t' read -r label re; do
    # only a denylist line is probed: a built-in rule that is no regex fails
    # its own control before any verdict
    if [ "$label" = denylist ]; then
      syn_probe "$re" "$label" || continue
    fi
    opt=-E; src=$tmp; [ "$label" = denylist ] && { opt=-iE; src=$tmp.local; }
    # one -ano pass per rule plus one awk: the line number back to its place,
    # the matches per line in order (one per line for a non-email rule; all
    # of them for email — its per-candidate tests are spawn-free functions),
    # and private-ip's refined span. The print loop's per-line walk then reads
    # only shell functions. No interval expressions on purpose: folding all
    # rules into this one awk (the form that wants them, ~4.7s faster) breaks
    # the bwk and Catalina-era awks of the machines the hooks deploy to.
    command grep -ano $opt -- "$re" "$src.t" | awk -v label="$label" '
      FILENAME == ARGV[1] { p[FNR] = $0; next }
      { n = $0; sub(/:.*/, "", n); m = substr($0, length(n) + 2)
        if (label == "private-ip") { if (match(m, /[0-9.]+[0-9]/)) m = substr(m, RSTART, RLENGTH); else m = "" }
        if (m == "") next
        if (label != "email" && (n in got)) next
        got[n] = 1
        # the email walk dedups by LINE NUMBER, not by the place string: a
        # merge read against two parents prints the same place twice
        print n "\t" p[n] "\t" m }' "$src.p" - | while IFS=$'\t' read -r lno place hit; do
      if [ "$label" = email ]; then
        [ "$lno" = "${lastline:-}" ] && continue
        published_identity "$place" && { lastline=$lno; continue; }
        email_is_public "$hit" && continue
        lastline=$lno
      fi
      printf '%s: %s: %s\n' "$place" "$label" "$hit"
    done
  done < <( { printf '%s\n' "$BUILTIN"; denylist; } )
  private_objects "$tmp.local" > "$tmp.objects" || fail "the private-repository lookup ended with status $?"
  while IFS=$'\t' read -r place label text; do
    printf '%s: %s: %s\n' "$place" "$label" "$text"
  done < "$tmp.objects"
  # a temporary file that went away mid-scan read as empty: nothing was proved
  [ -f "$tmp" ] && [ -f "$tmp.local" ] \
    || { echo "privacy_scan: a temporary file went away mid-scan — the scan is incomplete" >&2; return 2; }
}

file_lines() { # path [index blob] [kind of what it holds: c, or s for the scanner's own] -> "m<TAB>path:0<TAB>path", then its content lines
  local f=$1 k=${3:-c} p
  p=${f#./}; p=${p//$'\n'/ }; p=${p//$'\t'/ }
  printf 'm\t%s:0\t%s\n' "$p" "$p"                        # the path itself, whatever the file holds
  if [ -L "$f" ]; then                                     # a symlink publishes its target, a path every rule reads
    printf 'c\t%s:1\t%s\n' "$p" "$(readlink "$f" | tr '\n\t' '  ')"
  elif [ -f "$f" ]; then
    tr -d '\000' < "$f" | K=$k P=$p awk '{ printf "%s\t%s:%d\t%s\n", ENVIRON["K"], ENVIRON["P"], NR, $0 }' \
      || fail "cannot read $p"
  elif [ -n "${2:-}" ]; then                               # tracked, gone from the working tree; the blob is the caller's
    git cat-file blob "$2" | tr -d '\000' | K=$k P=$p awk '{ printf "%s\t%s:%d\t%s\n", ENVIRON["K"], ENVIRON["P"], NR, $0 }' \
      || fail "cannot read the index copy of $p"
  else
    # reached only when the path vanishes after its caller saw it
    fail "not a file: $p"
  fi
}

files_to_lines() { # paths... -> each path and what it holds, the scanner's own files' content as kind s
  local f k
  for f in "$@"; do
    # the scanner's own file by IDENTITY first (-ef: a caller may spell its
    # path any way — ./x, /abs/x, through a symlink, a hardlink — and each
    # file has its own disjunct), then by SELFIS's name
    k=c
    if { [ -e "$ROOT/$SELF" ] && [ "$f" -ef "$ROOT/$SELF" ]; } \
       || { [ -e "$ROOT/$TESTFILE" ] && [ "$f" -ef "$ROOT/$TESTFILE" ]; } \
       || { [ -e "$ROOT/$READERS" ] && [ "$f" -ef "$ROOT/$READERS" ]; } \
       || SELFIS "$f"
    then k=s; fi
    if [ -L "$f" ] || [ -f "$f" ]; then
      file_lines "$f" "" "$k"
    elif [ -e "$f" ]; then
      fail "not a file: $f"
    else
      fail "no such file: $f"
    fi
  done
}

raw_paths_to_lines() { # place prefix; `diff-tree --raw -z` on stdin -> "m<TAB><prefix><path>:0<TAB><path>" per entry, trees included
  local meta f p
  while IFS= read -r -d '' meta && IFS= read -r -d '' f; do
    p=${f//$'\n'/ }; p=${p//$'\t'/ }
    printf 'm\t%s%s:0\t%s\n' "$1" "$p" "$p"
  done
}

paths_to_lines() { # place prefix; NUL-separated paths on stdin -> "m<TAB><prefix><path>:0<TAB><path>"
  local f p
  while IFS= read -r -d '' f; do
    p=${f//$'\n'/ }; p=${p//$'\t'/ }
    printf 'm\t%s%s:0\t%s\n' "$1" "$p" "$p"
  done
}

patch_lines() { # place prefix; a unified diff on stdin -> "c<TAB><prefix><path>:<line><TAB>text" per added line (s for the scanner's own file)
  # Header lines are told from content by position, never by shape: an added
  # line reading `++ b/x` prints as `+++ b/x` inside a hunk. A path git quotes
  # keeps its escapes, and so stays on one line. What the scanner's own file
  # adds is kind s by its exact path, never by a pathspec (which would also
  # take a directory of that name).
  tr -d '\000' | PRE=$1 SELF=$SELF TESTFILE=$TESTFILE READERS=$READERS awk '
    # the SELFIS mirror, where a subshell cannot call it: privacy/<name>, or
    # the bare name at the top of the tree
    function own(f) {
      if (index(f, "privacy/") == 1) f = substr(f, 9)
      return f == ENVIRON["SELF"] || f == ENVIRON["TESTFILE"] \
          || f == ENVIRON["READERS"]
    }
    /^diff --git / { hdr = 1; next }
    hdr && /^\+\+\+ / { f = substr($0, 5); sub(/\t$/, "", f)
                        if (f ~ /^"/) { sub(/^"/, "", f); sub(/"$/, "", f) }
                        sub(/^b\//, "", f); next }
    /^@@/ { hdr = 0; split($3, a, ","); ln = substr(a[1], 2) + 0; next }
    /^\+/ { printf "%s\t%s%s:%d\t%s\n", (own(f) ? "s" : "c"), ENVIRON["PRE"], f, ln, substr($0, 2); ln++ }'
}

staged_lines() { # added paths and lines of the index
  # shellcheck disable=SC2086
  { g diff --cached --name-only -z $DIFF_OPTS || fail "git diff --cached --name-only failed"; } | paths_to_lines ""
  # shellcheck disable=SC2086
  { g diff --cached -U0 $DIFF_OPTS || fail "git diff --cached failed"; } | patch_lines ""
}

ident_lines() { # -> "m<TAB>author ident<TAB>…" and "m<TAB>committer ident<TAB>…" of the commit being made
  local who v
  for who in AUTHOR COMMITTER; do
    v=$(g var "GIT_${who}_IDENT" 2>/dev/null) || { fail "git var GIT_${who}_IDENT failed: no identity to read"; continue; }
    v=${v% * *}                                            # drop epoch and zone
    printf 'm\t%s ident\t%s\n' "$(printf '%s' "$who" | tr 'A-Z' 'a-z')" "${v//$'\t'/ }"
  done
}

commit_lines() { # rev-list args -> one line per header, message line, added path and added line of every commit named
  local c
  { g rev-list "$@" || fail "git rev-list $* failed"; } | while IFS= read -r c; do
    # The raw object, not a formatted view: a merge of a signed tag carries the
    # whole tag (tagger and message) in a `mergetag` header no --format shows.
    { g cat-file commit "$c" || fail "cannot read commit $c"; } | tr -d '\000' | C=${c:0:8} awk '
      body { printf "m\tcommit %s message:%d\t%s\n", ENVIRON["C"], ++n, $0; next }
      /^$/ { body = 1; next }
      /^ / { printf "m\tcommit %s %s\t%s\n", ENVIRON["C"], h, substr($0, 2); next }
      { h = $1
        v = $0; sub(/^[^ ]+ /, "", v); sub(/ [0-9]+ [-+][0-9]+$/, "", v)
        printf "m\tcommit %s %s\t%s\n", ENVIRON["C"], h, v }'
    # What the commit adds — a commit built outside `git commit` never met
    # pre-commit, and a line deleted later is still published by this one. A
    # merge is read against each parent (-m), the root against nothing.
    # shellcheck disable=SC2086
    { g diff-tree -r -t -m --root --no-commit-id --raw -z $DIFF_OPTS "$c" || fail "git diff-tree $c failed"; } \
      | raw_paths_to_lines "commit ${c:0:8} "
    # shellcheck disable=SC2086
    { g diff-tree -r -m -U0 --root --no-commit-id $DIFF_OPTS "$c" || fail "git diff-tree -p $c failed"; } \
      | patch_lines "commit ${c:0:8} "
  done
}

object_lines() { # label object -> the paths and bytes an object publishes (a blob; a tree's every entry)
  local t e mode typ oid path p k
  t=$(g cat-file -t "$2" 2>/dev/null) || { fail "cannot read object $2"; return; }
  case "$t" in
    blob)
      { g cat-file blob "$2" || fail "cannot read blob $2"; } | tr -d '\000' \
        | L=$1 awk '{ printf "c\t%s:%d\t%s\n", ENVIRON["L"], NR, $0 }' ;;
    tree)
      { g ls-tree -r -t -z "$2" || fail "cannot list tree $2"; } | while IFS= read -r -d '' e; do
        path=${e#*$'\t'}; e=${e%%$'\t'*}
        read -r mode typ oid <<< "$e"
        # a blob of one of the scanner's own names holds kind s: its fixtures
        # spell the built-in shapes (a tree of that name holds any content)
        k=c; SELFIS "$path" && k=s
        p=${path//$'\n'/ }; p=${p//$'\t'/ }
        printf 'm\t%s %s:0\t%s\n' "$1" "$p" "$p"
        case "$typ" in
          blob)   { g cat-file blob "$oid" || fail "cannot read blob $oid"; } | tr -d '\000' \
                    | K=$k L="$1 $p" awk '{ printf "%s\t%s:%d\t%s\n", ENVIRON["K"], ENVIRON["L"], NR, $0 }' ;;
          commit) printf 'm\t%s %s:gitlink\t%s\n' "$1" "$p" "$oid" ;;
        esac
      done ;;
  esac
}

staged_reader() { # the pre-commit reading: the index's added paths and lines, and the identity the commit will carry
  staged_lines
  ident_lines
}

tag_text_lines() { # label; a raw tag object on stdin -> "m<TAB>tag <label> name|tagger|message:<n><TAB>…"
  tr -d '\000' | T=$1 awk '
    body { printf "m\ttag %s message:%d\t%s\n", ENVIRON["T"], ++n, $0; next }
    /^$/ { body = 1; next }
    /^tagger / { v = $0; sub(/^tagger /, "", v); sub(/ [0-9]+ [-+][0-9]+$/, "", v); printf "m\ttag %s tagger\t%s\n", ENVIRON["T"], v }
    /^tag / { v = $0; sub(/^tag /, "", v); printf "m\ttag %s name\t%s\n", ENVIRON["T"], v }'
}

tag_lines() { # object names... -> every annotated tag in each one's chain, and the blob or tree a chain ends in
  local o t n
  for o in "$@"; do
    n=0
    t=$(g cat-file -t "$o" 2>/dev/null) || { fail "cannot read object $o"; continue; }
    while [ "$t" = tag ]; do
      [ "$n" -lt 64 ] || { fail "a tag chain deeper than 64 was not read to its end (at ${o:0:12})"; break; }
      { g cat-file tag "$o" || fail "cannot read tag $o"; } | tag_text_lines "${o:0:12}"
      o=$(g cat-file tag "$o" | sed -n '1s/^object //p')
      t=$(g cat-file -t "$o" 2>/dev/null) || { fail "cannot read object ${o:-?} a tag names"; t=; }
      n=$((n + 1))
    done
    # a ref, or a tag, can name a blob or a tree, and the push publishes that too
    case "$t" in
      blob|tree) if [ "$n" -gt 0 ]; then object_lines "tag-target ${o:0:12}" "$o"; else object_lines "ref-target ${o:0:12}" "$o"; fi ;;
    esac
  done
}

push_lines() { # remote name (unused); pre-push stdin -> lines for every object and name the push publishes
  local lref lsha rref rsha
  while read -r lref lsha rref rsha; do
    case "$lsha" in *[!0]*) : ;; *) continue ;; esac          # a deletion (any hash length), or no line, publishes nothing
    printf 'm\tpush ref\t%s\n' "$rref"
    g cat-file -e "$lsha" 2>/dev/null || { fail "push: $lref names $lsha, which this repository does not hold"; continue; }
    tag_lines "$lsha"
    # a ref naming a blob or a tree lists no commit here
    if case "$rsha" in *[!0]*) true ;; *) false ;; esac && g cat-file -e "$rsha^{commit}" 2>/dev/null; then
      commit_lines "$rsha..$lsha"
    else
      # A new ref, or a remote tip this clone never fetched: the whole history.
      # Remote-tracking refs are NOT trusted to say what the remote holds — a
      # changed remote URL leaves them describing another server.
      commit_lines "$lsha"
    fi
  done
}

commentstring_git() { # rc 0 when this git reads core.commentString (2.45 and later)
  local v ma mi
  v=$(git --version 2>/dev/null); v=${v#git version }; v=${v%%[!0-9.]*}
  ma=${v%%.*}; mi=${v#*.}; mi=${mi%%.*}
  case "$ma" in ''|*[!0-9]*) return 1 ;; esac
  case "$mi" in ''|*[!0-9]*) return 1 ;; esac
  [ "$ma" -gt 2 ] || { [ "$ma" -eq 2 ] && [ "$mi" -ge 45 ]; }
}

_msg_mode_cc() { # -> "mode<TAB>cc<TAB>trim" — how git will keep a commit message
  # (commit.cleanup, the comment character git resolves, its scissors cut, and
  # the trailing-whitespace trim). The ONE home of the rule: message_lines
  # reads through it for the scan, kept_lines for the commit-msg hook.
  local mode=strip cc='#' trim=1
  if [ "${COMMIT_MSG_WHOLE:-}" = 1 ] || [ "${GIT_EDITOR-}" = : ]; then
    mode=whole
    [ "$(g config commit.cleanup 2>/dev/null)" = verbatim ] && trim=0
  else
    case "$(g config commit.cleanup 2>/dev/null)" in
      verbatim) mode=whole; trim=0 ;;
      whitespace) mode=whole ;;
      scissors) mode=scissors ;;
    esac
    cc=$(commentstring_git && g config core.commentString 2>/dev/null) \
      || cc=$(g config core.commentChar 2>/dev/null) || cc='#'
    case "$cc" in auto) mode=whole ;; '') cc='#' ;; esac
  fi
  printf '%s\t%s\t%s\n' "$mode" "$cc" "$trim"
}

_msg_read() { # message file -> bytes without NULs, or a named refusal
  { tr -d '\000' < "$1" || fail "cannot read the message $1"; }
}

_msg_kept() { # <mode> <cc> <trim> <edges> <prefix> — the ONE kept-set
  # computation. Callers: kept_lines (TRIM/EDGES on, no prefix — the
  # commit-msg hook's exact kept set), message_lines (both off, m-prefixed
  # original numbering — the scan's reporting form).
  MODE=$1 CC=$2 TRIM=$3 EDGES=$4 PREFIX=$5 awk '
    { l[NR] = $0 }
    END {
      m = ENVIRON["MODE"]; c = ENVIRON["CC"]; t = ENVIRON["TRIM"] + 0; e = ENVIRON["EDGES"] + 0
      cut = c " ------------------------ >8 ------------------------"
      n = 0
      for (i = 1; i <= NR; i++) {
        if (m != "whole" && l[i] == cut && index(l[i + 1], c) == 1) break
        if (m == "strip" && index(l[i], c) == 1) continue
        if (t) sub(/[ \t\r\f\x0b]+$/, "", l[i])
        n++; k[n] = l[i]; num[n] = i
      }
      lo = 1; hi = n
      if (e) {
        while (lo <= hi && k[lo] ~ /^[ \t]*$/) lo++
        while (hi >= lo && k[hi] ~ /^[ \t]*$/) hi--
      }
      for (i = lo; i <= hi; i++) {
        if (ENVIRON["PREFIX"] != "") printf "%s%d\t%s\n", ENVIRON["PREFIX"], num[i], k[i]
        else print k[i]
      }
    }'
}

kept_lines() { # message file -> the exact lines git will keep, one per line:
  # the scissors cut, the comment drop, the trailing-whitespace trim, and the
  # leading/trailing blank drop — the commit-msg hook's kept set. Whitespace
  # here is git's own isspace — ASCII [ \t\r\f\v]: an NBSP-only line is KEPT
  # (git keeps it).
  local mode cc trim
  IFS=$'\t' read -r mode cc trim < <(_msg_mode_cc)
  _msg_read "$1" | _msg_kept "$mode" "$cc" "$trim" 1 ''
}

message_lines() { # message file -> "m<TAB>commit message:<n><TAB>line" for every line git will keep
  local mode cc trim
  IFS=$'\t' read -r mode cc trim < <(_msg_mode_cc)
  _msg_read "$1" | _msg_kept "$mode" "$cc" 0 0 $'m\tcommit message:'
}

all_lines() { # -> every tracked and unignored path, and what each holds (a gitlink: its commit id)
  # the CALLER's checkout: --all's dispatcher cd'd to its top, and plain git
  # rides that cwd — g would pin the engine's own directory (measured: an
  # engine kept in privacy/ listed privacy/ alone, and CI's sweep read that)
  local e mode oid path p k last=
  { git ls-files -z -s || fail "git ls-files failed"; } | while IFS= read -r -d '' e; do
    path=${e#*$'\t'}; e=${e%%$'\t'*}
    [ "$path" = "$last" ] && continue                      # a conflicted path lists once per stage
    last=$path
    k=c; SELFIS "$path" && k=s                             # the scanner's own file holds kind s
    read -r mode oid _ <<< "$e"
    if [ "$mode" = 160000 ]; then
      p=${path//$'\n'/ }; p=${p//$'\t'/ }
      printf 'm\t%s:0\t%s\n' "$p" "$p"
      printf 'm\t%s:gitlink\t%s\n' "$p" "$oid"
    else
      file_lines "$path" "$oid" "$k"
    fi
  done
  { git ls-files -z -o --exclude-standard || fail "git ls-files -o failed"; } | while IFS= read -r -d '' path; do
    k=c; SELFIS "$path" && k=s
    case "$path" in
      */) p=${path//$'\n'/ }; p=${p//$'\t'/ }; printf 'm\t%s:0\t%s\n' "$p" "$p" ;;   # a repository nested here: its path only
      *)  file_lines "$path" "" "$k" ;;
    esac
  done
}
