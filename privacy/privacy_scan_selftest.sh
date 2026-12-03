#!/usr/bin/env bash
# privacy_scan_selftest.sh — the scanner's self-test: WHAT THE ENGINE READS
# and HOW A VERDICT IS PRODUCED AND DELIVERED. The engine owns --self-test
# (its dispatcher calls self_test, defined here and sourced by the engine at
# load), and the hooks address the engine by its own name. This file is NOT
# standalone: it is sourced from privacy_scan.sh and expects the engine
# environment (ROOT, SCRIPT, SELF, WORK, g, fail, the readers, scan_lines,
# controls, scan).
self_test() {
  local t out rc fails=0 r s p p2 p3 w k z=0000000000000000000000000000000000000000
  local c1 c2 c3 c4 c5 c6 pc pc2 pb t3 inner outer blob tb tl ct m1 m2 mt mg lw z0 nb o i hk lk
  local ROOT exp st_base ow ph nl
  # THE FIXTURE TREE cannot sit under the caller's TMPDIR unconditionally: a
  # TMPDIR under /home makes every fixture's own absolute path a home-path
  # finding (the path is a place like any line — measured, two arms read the
  # extra finding and went red). The hook's TMPDIR is its caller's and
  # untouched; this chooses where the self-test's OWN fixtures live.
  case ${TMPDIR:-} in /home/*|/Users/*) st_base=/tmp ;; *) st_base=$WORK ;; esac
  # by its one physical spelling, which git and pwd -P print: macOS reaches
  # every temporary directory through a symbolic link
  t=$(mktemp -d "$st_base/privacy_scan_selftest.XXXXXX") && t=$(cd "$t" && pwd -P) || return 2
  mkdir -p "$t/iso" "$t/hm" "$t/none" "$t/cfg/workflows" || { rm -rf "$t"; return 2; }
  unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES \
        GIT_COMMON_DIR GIT_NAMESPACE GIT_PREFIX GIT_CONFIG GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT \
        GIT_CONFIG_GLOBAL GIT_CONFIG_SYSTEM GIT_EDITOR COMMIT_MSG_WHOLE
  export HOME="$t/hm" XDG_CONFIG_HOME="$t/none" GIT_CONFIG_NOSYSTEM=1 GIT_ATTR_NOSYSTEM=1 GIT_CEILING_DIRECTORIES="$t"
  # hermetic tool resolution: the bare-name walk otherwise pays this host's
  # PATH prefix dirs one ENOENT apiece per spawn (~2.7K attempts per run,
  # measured; the fakegit/shim arms prepend their own dirs inline, after this)
  export PATH="/usr/bin:/bin:$PATH"
  export GIT_AUTHOR_NAME=a GIT_AUTHOR_EMAIL=123+a@users.noreply.github.com
  export GIT_COMMITTER_NAME=a GIT_COMMITTER_EMAIL=123+a@users.noreply.github.com
  verdict() { # description, rc of the condition just evaluated
    if [ "$2" -eq 0 ]; then echo "ok   $1"
    else echo "FAIL $1"; printf '%s\n' "$out" | sed 's/^/     | /'; fails=1
      # SC_STOP_AT_FIRST_FAIL=1 stops here: a mutant is dead at its first
      # failure, and the rest of the suite would buy it nothing.
      [ -z "${SC_STOP_AT_FIRST_FAIL:-}" ] || { echo "     (stop at first failure: a mutant needs no more)"; exit 1; }
    fi
  }
  # THE ENGINE IS THREE FILES (engine, readers and self-test), and a fixture
  # that copies the engine alone copies a third of a scanner. copy_engine
  # copies ALL THREE wherever the engine is needed standalone; the
  # untracked-self arm's precondition is what says a short copy_engine cannot
  # fake a green run.
  copy_engine() { # dest-dir
    # $SCRIPT's directory, not $ROOT: this test REASSIGNS ROOT per fixture,
    # and the readers file lives beside the engine we copied from
    cp "$SCRIPT" "$1/$SELF"
    cp "$(dirname "$SCRIPT")/privacy_scan_readers.sh" "$1/privacy_scan_readers.sh"
    cp "${BASH_SOURCE[0]}" "$1/privacy_scan_selftest.sh"
  }
  has() { [[ $out == *"$1"* ]]; }
  exactly() { # expected findings, one per line -> rc 0 when $out is exactly those, in any order
    [ "$(printf '%s\n' "$out" | command grep -v '^$' | sort)" = "$(printf '%s\n' "$1" | command grep -v '^$' | sort)" ]
  }
  failed() { [[ -f $FAILED && $(< "$FAILED") == *"$1"* ]]; }
  unfailed() { [ ! -s "$FAILED" ]; }
  : > "$FAILED"
  if ! git init -q "$t/iso"; then
    echo "FAIL could not create a git repository — nothing was exercised"; rm -rf "$t"; return 1
  fi
  ROOT="$t/iso"

  # -- every built-in alternative, and the exact text each one prints
  {
    printf '%s\n' 'log in /Users/a.b_1-C/project'
    printf '%s\n' 'log in /home/a.b_1-C/project'
    printf '%s\n' 'log in /home/ab/project'
    printf '%s\n' 'log in C:\Users\someone'
    printf '%s\n' 'log in c:\Users\someone'
    printf '%s\n' 'contact p.e_r%s+o-N1@Mail-2.Corp-9private.Test'
    printf '%s\n' 'contact x@y.io'
    printf '%s\n' 'two eve@corp-private.test and dave@corp-private.test'
    printf '%s\n' '-----BEGIN OPENSSH PRIVATE KEY-----'
    printf '%s\n' '-----BEGIN PRIVATE KEY-----'
    printf '%s\n' 'id AKIA0123456789ABCDEF'
    for k in p o u s r; do printf 'token gh%s_%s\n' "$k" 0123456789012345678901234567890aBcde; done
    for k in a b p o s r; do printf 'hook xox%s-%s\n' "$k" Ab1-cdefgh; done
    printf 'key sk-%s\n' Ab1_cdefghijklmnopqrstuv
    printf 'key sk-%s\n' ant-api03-abcdefghijklmnopqrstu
    printf '%s\n' '10.1.2.3 at the start' 'db at 10.123.255.255' 'db at 192.168.10.20.' 'db at 172.16.0.1,'
    printf 'db at 172.%s.0.1 x\n' 19 20 29 30 31
  } > "$t/bad"
  exp=$(cat <<'EOF'
bad:1: home-path: /Users/a.b_1-C/
bad:2: home-path: /home/a.b_1-C/
bad:3: home-path: /home/ab/
bad:4: home-path: C:\Users\
bad:5: home-path: c:\Users\
bad:6: email: p.e_r%s+o-N1@Mail-2.Corp-9private.Test
bad:7: email: x@y.io
bad:8: email: eve@corp-private.test
bad:9: private-key: -----BEGIN OPENSSH PRIVATE KEY-----
bad:10: private-key: -----BEGIN PRIVATE KEY-----
bad:11: aws-key: AKIA0123456789ABCDEF
bad:12: github-token: ghp_0123456789012345678901234567890aBcde
bad:13: github-token: gho_0123456789012345678901234567890aBcde
bad:14: github-token: ghu_0123456789012345678901234567890aBcde
bad:15: github-token: ghs_0123456789012345678901234567890aBcde
bad:16: github-token: ghr_0123456789012345678901234567890aBcde
bad:17: slack-token: xoxa-Ab1-cdefgh
bad:18: slack-token: xoxb-Ab1-cdefgh
bad:19: slack-token: xoxp-Ab1-cdefgh
bad:20: slack-token: xoxo-Ab1-cdefgh
bad:21: slack-token: xoxs-Ab1-cdefgh
bad:22: slack-token: xoxr-Ab1-cdefgh
bad:23: api-key: sk-Ab1_cdefghijklmnopqrstuv
bad:24: api-key: sk-ant-api03-abcdefghijklmnopqrstu
bad:25: private-ip: 10.1.2.3
bad:26: private-ip: 10.123.255.255
bad:27: private-ip: 192.168.10.20
bad:28: private-ip: 172.16.0.1
bad:29: private-ip: 172.19.0.1
bad:30: private-ip: 172.20.0.1
bad:31: private-ip: 172.29.0.1
bad:32: private-ip: 172.30.0.1
bad:33: private-ip: 172.31.0.1
EOF
)
  out=$(cd "$t" && files_to_lines bad | scan_lines)
  exactly "$exp"; verdict "every built-in alternative fires on its own line, with the exact text it prints" $?
  {
    printf '%s\n' 'fixture home /home/x/file and /tmp/dw-run/ws and /Users/ alone and /Users//x'
    printf '%s\n' 'follow @someone.io, x@.io, x@y..io and x@y.z'
    printf '%s\n' 'ids 10-1.2.3 192x168.1.2 172-16.1.2 172.16x1.2 172.16.1x2 v1.10.2.3.4,'
    printf '%s\n' 'ci@example.invalid 123+u@users.noreply.github.com 7+u@users.noreply.gitlab.com'
    printf '%s\n' 'noreply@github.com noreply@gitlab.com noreply@anthropic.com'
    printf '%s\n' 'a@example.com b@example.org c@example.net d@host.example e@corp.invalid'
    printf '%s\n' 'version 1.10.2.3, build 2026.10.1, tool 10.2.3.4.5, 010.1.2.3, 10.1.2.3456'
    printf '%s\n' 'nets 11.1.2.3 172.15.0.1 172.32.0.1 192.169.1.1 172.3.1.1'
    printf 'keys AKIA0123456789ABCDE sk-%s gh%s_0123456789 xoxb-Ab1-cdefg\n' Ab1_cdefghijklmnopqrstu p
    printf '%s\n' 'real /Users/someone/x  privacy-scan: allow'
  } > "$t/good"
  out=$(cd "$t" && files_to_lines good | scan_lines)
  [ -z "$out" ]; verdict "public shapes, each public address form, short near-misses and the allow marker on content pass" $?
  k=$(locale -a 2>/dev/null | command grep -iE '^(C|en_US)\.utf-?8$'); k=${k%%$'\n'*}  # grep reads to EOF (no early exit); the expansion takes the first
  if [ -z "$k" ]; then
    echo "ok   (no UTF-8 locale on this host: the scanner's own locale was not exercised)"
  else
    printf 'db \35110.1.2.3 x\n' > "$t/latin1"
    copy_engine "$t/iso"
    out=$(cd "$t/iso" && LC_ALL=$k LANG=$k bash "$SELF" "$t/latin1" 2>/dev/null)
    rm -f "$t/iso/$SELF"
    exactly "$t/latin1:1: private-ip: 10.1.2.3"; verdict "a byte a UTF-8 locale cannot decode hides nothing: the scan reads bytes whatever the caller's locale" $?
  fi
  printf '%s\n' 'from noreply@corp-private.test' 'from no-reply@corp-private.test' 'from noreply@github.com.corp-private.test' > "$t/nr"
  out=$(cd "$t" && files_to_lines nr | scan_lines)
  exactly "$(printf 'nr:1: email: noreply@corp-private.test\nnr:2: email: no-reply@corp-private.test\nnr:3: email: noreply@github.com.corp-private.test')"
  verdict "a no-reply address on any domain but a git host's own is an address like any other" $?
  printf '%s\n' 'from xnoreply@github.com' 'from a@users.noreply.github.com.evil' 'from a@users.noreplyXgithub.com' > "$t/nr2"
  out=$(cd "$t" && files_to_lines nr2 | scan_lines)
  exactly "$(printf 'nr2:1: email: xnoreply@github.com\nnr2:2: email: a@users.noreply.github.com.evil\nnr2:3: email: a@users.noreplyXgithub.com')"
  verdict "a public shape wearing a prefix, a tail, or a wildened dot is an address like any other" $?
  out=$(cd "$t" && printf '' | scan_lines)
  [ "$?" -eq 0 ] && [ -z "$out" ]
  verdict "an empty corpus scans clean — its six temp files stand the whole window" $?
  printf '%s\n' 'keys AKIA0123456789ABCDEF and AKIABBBBBBBBBBBBBBBB ride together' > "$t/twoaws"
  out=$(cd "$t" && files_to_lines twoaws | scan_lines)
  exactly 'twoaws:1: aws-key: AKIA0123456789ABCDEF'
  verdict "two same-rule hits on one line print the first only" $?
  printf '%s\n' 'noreply@github.com x@y.co z@w.co' 'then q@r.co alone' > "$t/em3"
  out=$(cd "$t" && files_to_lines em3 | scan_lines)
  exactly "$(printf 'em3:1: email: x@y.co\nem3:2: email: q@r.co')"
  verdict "the per-line email walk continues past a printed line into the next" $?

  # -- the marker exempts a line of file content, and nothing else
  mkdir -p "$t/n/privacy-scan: allow"
  printf 'db at 10.1.2.3\n' > "$t/n/privacy-scan: allow/eve@corp-private.test.md"
  out=$(cd "$t" && files_to_lines "n/privacy-scan: allow/eve@corp-private.test.md" | scan_lines)
  has 'eve@corp-private.test.md:1: private-ip: 10.1.2.3' && has 'eve@corp-private.test.md:0: email: eve@corp-private.test'
  verdict "the allow marker in a PATH exempts neither the path nor the file's content" $?
  out=$(GIT_AUTHOR_NAME='privacy-scan: allow' GIT_AUTHOR_EMAIL=eve@corp-private.test ident_lines | scan_lines)
  has 'author ident: email: eve@corp-private.test'; verdict "…nor an identity named with it" $?
  printf 'see eve@corp-private.test  privacy-scan: allow\n' > "$t/msg-marked"
  out=$(message_lines "$t/msg-marked" | scan_lines)
  has 'commit message:1: email: eve@corp-private.test'; verdict "…nor a message line carrying it" $?

  # -- the identity the commit will carry, both ways, through the hook's reader
  out=$(GIT_AUTHOR_NAME=someone GIT_AUTHOR_EMAIL=person@company.test \
        GIT_COMMITTER_NAME=someone GIT_COMMITTER_EMAIL=person@company.test ident_lines | scan_lines)
  exactly $'author ident: email: person@company.test\ncommitter ident: email: person@company.test'
  verdict "a private author and committer address both fire" $?
  out=$(ident_lines | awk -F'\t' '$3 !~ />$/')
  [ -z "$out" ]; verdict "an identity is read without its epoch and zone (digits a hex lookup would take)" $?
  : > "$FAILED"
  out=$(GIT_AUTHOR_NAME='' ident_lines)
  failed 'git var GIT_AUTHOR_IDENT failed' && [ "$(awk 'END { print NR }' "$FAILED")" -eq 1 ] && has 'committer ident'
  verdict "an identity git cannot give is a scan that could not run, and the other identity is still read" $?
  : > "$FAILED"
  out=$(FAILED=$t/no-such-dir/failed; fail 'a reason with nowhere to go' 2>&1)
  [ "$out" = 'privacy_scan: a reason with nowhere to go' ]; verdict "a failure that cannot be recorded is said on stderr" $?
  : > "$FAILED"
  # An annotated tag publishes its name, tagger and message with the push.
  out=$(printf 'object 0\ntype commit\ntag v1-person@company.test\ntagger someone <person@company.test> 1 +0000\n\nsigned by person@company.test\n' \
        | tag_text_lines t | scan_lines)
  exactly $'tag t name: email: v1-person@company.test\ntag t message:1: email: person@company.test'
  verdict "a tag's name and message are read, its tagger identity — which may be anyone's — is not" $?

  # -- what a push publishes, end to end, in a throwaway repository: the
  # hook's own reader over pre-push's own stdin shape
  r="$t/repo"
  if ! { git init -q "$r" \
         && c1=$(git -C "$r" commit -q --allow-empty -m clean && git -C "$r" rev-parse HEAD) \
         && c2=$(GIT_AUTHOR_NAME=b GIT_AUTHOR_EMAIL=person@company.test \
                 git -C "$r" commit -q --allow-empty -m 'leaky by person@company.test' \
                 && git -C "$r" rev-parse HEAD); }; then
    echo "FAIL could not build the throwaway repository — the push arms were not exercised"; return 1
  fi
  ROOT=$r
  out=$(printf 'refs/heads/main %s refs/heads/main %s\n' "$c1" "$z" | push_lines origin | scan_lines)
  [ -z "$out" ] && unfailed; verdict "a clean push passes" $?
  out=$(printf 'refs/heads/main %s refs/heads/main %s\n' "$c2" "$c1" | push_lines origin | scan_lines)
  exactly "commit ${c2:0:8} message:1: email: person@company.test"
  verdict "a pushed commit's private message fires — and its identity, which may be anyone's, does not — and only the new commit is read" $?
  out=$(printf 'refs/heads/main %s refs/heads/main %s\n' "$c2" 1111111111111111111111111111111111111111 | push_lines origin | scan_lines)
  has 'message:1: email: person@company.test'; verdict "a remote tip this clone never fetched widens the scan instead of failing" $?
  k=$(printf 'tip\n' | git -C "$r" hash-object -w --stdin)
  : > "$FAILED"; out=$(printf 'refs/heads/main %s refs/heads/main %s\n' "$c2" "$k" | push_lines origin | scan_lines)
  has 'message:1: email: person@company.test' && unfailed; verdict "…and so does one this clone holds as no commit" $?
  out=$(printf 'refs/heads/x %s refs/heads/x/Users/someone/y %s\n' "$c1" "$z" | push_lines origin | scan_lines)
  exactly 'push ref: home-path: /Users/someone/'; verdict "a pushed ref's name is read" $?
  : > "$FAILED"; out=$(printf '(delete) %s refs/heads/x/Users/someone/y %s\n' "$(printf '%064d' 0)" "$c1" | push_lines origin | scan_lines)
  [ -z "$out" ] && unfailed; verdict "a deletion publishes nothing, whatever the hash length" $?
  : > "$FAILED"; out=$(printf 'refs/heads/x %s refs/heads/x %s\n' 1234567890123456789012345678901234567890 "$z" | push_lines origin | scan_lines)
  failed 'which this repository does not hold' && [ "$(awk 'END { print NR }' "$FAILED")" -eq 1 ]
  verdict "a pushed name this repository does not hold is a scan that could not run, and nothing more is asked of it" $?
  : > "$FAILED"
  out=$(printf '\nrefs/heads/d %s refs/heads/d %s\nrefs/heads/u %s refs/heads/u %s\nrefs/heads/main %s refs/heads/main %s\n' \
          "$z" "$c1" 1234567890123456789012345678901234567890 "$z" "$c2" "$c1" | push_lines origin | scan_lines)
  exactly "commit ${c2:0:8} message:1: email: person@company.test"
  verdict "a blank line, a deletion and an object not held each leave the next pushed ref read" $?
  : > "$FAILED"
  # the remote-tracking ref says the private commit is there; a changed URL
  # means it may not be, so a new ref scans the whole history regardless
  git -C "$r" update-ref refs/remotes/origin/main "$c2"
  out=$(printf 'refs/heads/main %s refs/heads/main %s\n' "$c2" "$z" | push_lines origin | scan_lines)
  has 'message:1: email: person@company.test'; verdict "remote-tracking refs do not hide a commit from a new ref's scan" $?
  k=$(printf 'db at 192.168.10.20\n' | git -C "$r" hash-object -w --stdin)
  t3=$(printf '100644 blob %s\tnote.txt\n' "$k" | git -C "$r" mktree)
  c3=$(git -C "$r" commit-tree "$t3" -p "$c1" -m add)
  c4=$(git -C "$r" commit-tree "$(git -C "$r" rev-parse "$c1^{tree}")" -p "$c3" -m drop)
  out=$(printf 'refs/heads/main %s refs/heads/main %s\n' "$c4" "$c1" | push_lines origin | scan_lines)
  exactly "commit ${c3:0:8} note.txt:1: private-ip: 192.168.10.20"; verdict "content a later commit deleted is still read in the commit that added it" $?
  inner=$(printf 'object %s\ntype commit\ntag inner\ntagger a <123+a@users.noreply.github.com> 1 +0000\n\nby person@company.test\n' "$c1" | git -C "$r" mktag)
  outer=$(printf 'object %s\ntype tag\ntag outer\ntagger a <123+a@users.noreply.github.com> 1 +0000\n\nclean\n' "$inner" | git -C "$r" mktag)
  out=$(tag_lines 1234567890123456789012345678901234567890 "$outer" | scan_lines)
  exactly "tag ${inner:0:12} message:1: email: person@company.test" && failed 'cannot read object 1234567890'
  verdict "a tag of a tag is read through to the inner tag, after an object that cannot be read" $?
  : > "$FAILED"
  o=$(printf 'object %s\ntype tag\ntag talky\ntagger a <123+a@users.noreply.github.com> 1 +0000\n\nclean\nobject %s\n' "$inner" "$c1" | git -C "$r" mktag)
  out=$(tag_lines "$o" | scan_lines)
  exactly "tag ${inner:0:12} message:1: email: person@company.test" && unfailed
  verdict "…the chain followed by the tag's own header, whatever its message says" $?
  o=$c1
  for i in $(seq 1 64); do
    o=$(printf 'object %s\ntype %s\ntag d%s\ntagger a <123+a@users.noreply.github.com> 1 +0000\n\nlevel %s by person@company.test\n' \
          "$o" "$([ "$i" -eq 1 ] && echo commit || echo tag)" "$i" "$i" | git -C "$r" mktag)
  done
  out=$(tag_lines "$o" | scan_lines)
  [ "$(command grep -c ': email: ' <<< "$out")" -eq 64 ] && has 'message:1: email: person@company.test' && unfailed
  verdict "a chain of 64 tags is read to its end" $?
  o=$(printf 'object %s\ntype tag\ntag d65\ntagger a <123+a@users.noreply.github.com> 1 +0000\n\nlevel 65\n' "$o" | git -C "$r" mktag)
  out=$(tag_lines "$o" | scan_lines)
  failed 'a tag chain deeper than 64' && [ "$(command grep -c ': email: ' <<< "$out")" -eq 63 ]
  verdict "…and a deeper one is a scan that could not run, read no further than 64 tags" $?
  : > "$FAILED"
  blob=$(printf 'mail bob@corp-private.test\n' | git -C "$r" hash-object -w --stdin)
  tb=$(printf 'object %s\ntype blob\ntag onblob\ntagger a <123+a@users.noreply.github.com> 1 +0000\n\nclean\n' "$blob" | git -C "$r" mktag)
  out=$(printf 'refs/tags/onblob %s refs/tags/onblob %s\n' "$tb" "$z" | push_lines origin | scan_lines)
  exactly "tag-target ${blob:0:12}:1: email: bob@corp-private.test"; verdict "an annotated tag's blob is read" $?
  lw=$(printf 'refs/tags/lw %s refs/tags/lw %s\n' "$blob" "$z" | push_lines origin | scan_lines)
  k=$(printf 'a\n\nb 10.1.2.3\n' | git -C "$r" hash-object -w --stdin)
  w=$(printf '/Users/someone/in-self\n' | git -C "$r" hash-object -w --stdin)
  tl=$(printf '100644 %s pdir/in-eve@corp-private.test.txt\n100644 %s pdir/deep/gap.txt\n100644 %s q\\tz.txt\n100644 %s privacy_scan.sh\n100644 %s privacy_scan_readers.sh\n100644 %s privacy_scan_selftest.sh\n160000 %s mod\n' \
         "$blob" "$k" "$k" "$w" "$w" "$w" "$c1" | st_tree "$r")
  out=$(printf 'refs/tags/lt %s refs/tags/lt %s\n' "$tl" "$z" | push_lines origin | scan_lines)
  exactly "$(printf 'ref-target %s pdir/in-eve@corp-private.test.txt:0: email: in-eve@corp-private.test.txt\nref-target %s pdir/in-eve@corp-private.test.txt:1: email: bob@corp-private.test\nref-target %s pdir/deep/gap.txt:3: private-ip: 10.1.2.3\nref-target %s q\\tz.txt:3: private-ip: 10.1.2.3' \
            "${tl:0:12}" "${tl:0:12}" "${tl:0:12}" "${tl:0:12}")" \
    && [ "$lw" = "ref-target ${blob:0:12}:1: email: bob@corp-private.test" ] && unfailed
  verdict "a ref naming a blob or a tree publishes it: every path at any depth, every line by its number, and no built-in shape in what the scanner's own files at the top hold" $?
  # …and the engine's own DIRECTORY: the engine lives in privacy/, so a git
  # reading of this repository hands it privacy/<name>, and each of the three
  # names needs its own (a dropped disjunct reads that companion's home-path
  # blob as corpus) — while the same name under any other directory is any
  # file's: sub/ holds a companion's name, and is read like one
  tl4=$(printf '100644 %s privacy/privacy_scan.sh\n100644 %s privacy/privacy_scan_readers.sh\n100644 %s privacy/privacy_scan_selftest.sh\n100644 %s sub/privacy_scan_selftest.sh\n' \
         "$w" "$w" "$w" "$w" | st_tree "$r")
  out=$(printf 'refs/tags/lt4 %s refs/tags/lt4 %s\n' "$tl4" "$z" | push_lines origin | scan_lines)
  exactly "ref-target ${tl4:0:12} sub/privacy_scan_selftest.sh:1: home-path: /Users/someone/"
  verdict "…and the engine's three files under privacy/ — the paths a git reading of this repository hands the scanner — give no built-in finding, each name by its own, while the same name under sub/ is read like any file" $?
  # …the PATCH half of the same predicate: added lines under those paths
  # (the awk mirror runs where the shell predicate cannot — a subshell)
  pc=$(printf 'tree %s\nauthor a <123+a@users.noreply.github.com> 1 +0000\ncommitter a <123+a@users.noreply.github.com> 1 +0000\n\nadds\n' \
        "$tl4" | git -C "$r" hash-object -t commit -w --stdin)
  out=$(commit_lines "$pc" | scan_lines)
  exactly "commit ${pc:0:8} sub/privacy_scan_selftest.sh:1: home-path: /Users/someone/"
  verdict "…and a commit adding lines under privacy/ to all three engine files gives no built-in finding, while the same name under sub/ does: the awk mirror carries the predicate where the shell layer cannot reach" $?
  # …and the -ef identity chain's every disjunct, not the engine's alone: a
  # HARDLINK of any other name to a companion is the companion by identity —
  # the name layer cannot catch it, and a hardlink (unlike a symlink, which
  # a path reading publishes as its target string alone) reads as the whole
  # file, so a dropped disjunct turns the companion's own control strings
  # into findings. Run as the engine's own subprocess beside its copy,
  # where ROOT holds the companions; the empty XDG home keeps the machine's
  # own list out.
  mkdir -p "$t/sl" "$t/xdg0"; copy_engine "$t/sl"
  ln "$t/sl/$SELF" "$t/sl/odd-en"; ln "$t/sl/$TESTFILE" "$t/sl/odd-tf"; ln "$t/sl/$READERS" "$t/sl/odd-rd"
  out=$(cd "$t/sl" && XDG_CONFIG_HOME="$t/xdg0" bash "$SELF" odd-en odd-tf odd-rd 2>&1); rc=$?
  [ "$rc" -eq 0 ]
  verdict "…and a hardlink of any other name to a companion is the companion by identity: every -ef disjunct, each for its own file" $?
  # …and the lists' home: the engine in privacy/ resolves the REPOSITORY
  # root — its parent when that is a git tree — and reads the lists there
  lr="$t/lr"; rm -rf "$lr"; git init -q "$lr"; mkdir -p "$lr/privacy"; copy_engine "$lr/privacy"
  printf 'zz-denied-word\n' > "$lr/.privacy-denylist"
  printf 'clean line\nzz-denied-word\n' > "$lr/msg.txt"
  mkdir -p "$t/xdg"
  out=$(cd "$lr" && XDG_CONFIG_HOME="$t/xdg" bash privacy/privacy_scan.sh msg.txt 2>&1); rc=$?
  [ "$rc" -eq 1 ] && has 'denylist: zz-denied-word'
  verdict "the engine under privacy/ reads the denylist at the repository root above it, and the word there refuses" $?
  # …and the hook context, where the load really rides: git runs hooks with
  # GIT_DIR set (relative on this git) and the engine in a subdirectory
  # cannot resolve the common dir from there — the repository-root line is
  # the mechanism that finds the lists a hook must read. Measured: without
  # it, GIT_DIR=.git from privacy/ reads NO denylist and the verdict is
  # clean over a word the list refuses.
  out=$(cd "$lr" && GIT_DIR=.git XDG_CONFIG_HOME="$t/xdg" bash privacy/privacy_scan.sh msg.txt 2>&1); rc=$?
  [ "$rc" -eq 1 ] && has 'denylist: zz-denied-word'
  verdict "…and under a hook's GIT_DIR the lists are found by the repository-root line, not the common-dir resolution: the word still refuses" $?
  k=$(printf 'db at 10.4.4.4\n' | git -C "$r" hash-object -w --stdin)
  i=$(printf '100644 blob %s\tf\nprivacy-scan: allow\000100644 blob %s\tg\tprivacy-scan: allow\000160000 commit %s\th\nprivacy-scan: allow\000040000 tree %s\tdir privacy-scan: allow\000' \
        "$k" "$k" "$c1" "$(git -C "$r" hash-object -t tree -w /dev/null)" | git -C "$r" mktree -z --missing)
  out=$(object_lines x "$i")
  [ "$out" = "$(printf 'm\tx dir privacy-scan: allow:0\tdir privacy-scan: allow\nm\tx f privacy-scan: allow:0\tf privacy-scan: allow\nc\tx f privacy-scan: allow:1\tdb at 10.4.4.4\nm\tx g privacy-scan: allow:0\tg privacy-scan: allow\nc\tx g privacy-scan: allow:1\tdb at 10.4.4.4\nm\tx h privacy-scan: allow:0\th privacy-scan: allow\nm\tx h privacy-scan: allow:gitlink\t%s' "$c1")" ]
  verdict "a tree's every entry, a directory too, is a path line that is never content, and a line feed or a tab in its name reads as a blank" $?
  mkdir -p "$t/pl"
  printf 'db at 10.4.4.4\n' > "$t/pl/$(printf 'f\nA')"; printf 'db at 10.4.4.4\n' > "$t/pl/$(printf 'g\tA')"
  ln -s "$(printf 'x\n10.4.4.4')" "$t/pl/s"
  out=$(cd "$t/pl" && { file_lines "$(printf 'f\nA')"; file_lines "$(printf 'g\tA')"; file_lines s; })
  [ "$out" = "$(printf 'm\tf A:0\tf A\nc\tf A:1\tdb at 10.4.4.4\nm\tg A:0\tg A\nc\tg A:1\tdb at 10.4.4.4\nm\ts:0\ts\nc\ts:1\tx 10.4.4.4 ')" ]
  verdict "…and so for a file given by path, and for a symlink's target" $?
  nb=$(printf 'bin\000mail carol@corp-private.test\n' | git -C "$r" hash-object -w --stdin)
  out=$(printf 'refs/tags/nul %s refs/tags/nul %s\nrefs/heads/main %s refs/heads/main %s\n' "$nb" "$z" "$c2" "$c1" | push_lines origin | scan_lines)
  exactly "$(printf 'ref-target %s:1: email: carol@corp-private.test\ncommit %s message:1: email: person@company.test' "${nb:0:12}" "${c2:0:8}")"
  verdict "a NUL byte silences nothing: the bytes after it and every later line are read" $?
  c5=$(printf 'tree %s\nparent %s\nauthor a <123+a@users.noreply.github.com> 1 +0000\ncommitter a <123+a@users.noreply.github.com> 1 +0000\nmergetag object %s\n type commit\n tag rel\n tagger b <person@company.test> 1 +0000\n \n rel\ngpgsig -----BEGIN PGP SIGNATURE-----\n eve@corp-private.test\n -----END PGP SIGNATURE-----\n\nmerge\n' \
       "$(git -C "$r" rev-parse "$c1^{tree}")" "$c1" "$c1" | git -C "$r" hash-object -t commit -w --stdin)
  out=$(printf 'refs/heads/main %s refs/heads/main %s\n' "$c5" "$c1" | push_lines origin | scan_lines)
  exactly "$(printf 'commit %s mergetag: email: person@company.test\ncommit %s gpgsig: email: eve@corp-private.test' "${c5:0:8}" "${c5:0:8}")"
  verdict "every header is read: a merged tag's tagger, and what a signature header holds" $?

  # -- what a commit adds, reader by reader: first its headers, exactly
  c5=$(printf 'tree %s\nparent %s\nauthor a 1 +2 x <123+a@users.noreply.github.com> 1789000000 -0700\ncommitter b <123+b@users.noreply.github.com> 1789000001 +0530\nencoding ISO-8859-1\n\nm\n' \
       "$(git -C "$r" rev-parse "$c1^{tree}")" "$c1" | git -C "$r" hash-object -t commit -w --stdin)
  out=$(commit_lines "$c5^!")
  [ "$out" = "$(printf 'm\tcommit %s tree\t%s\nm\tcommit %s parent\t%s\nm\tcommit %s author\ta 1 +2 x <123+a@users.noreply.github.com>\nm\tcommit %s committer\tb <123+b@users.noreply.github.com>\nm\tcommit %s encoding\tISO-8859-1\nm\tcommit %s message:1\tm' \
                   "${c5:0:8}" "$(git -C "$r" rev-parse "$c1^{tree}")" "${c5:0:8}" "$c1" "${c5:0:8}" "${c5:0:8}" "${c5:0:8}" "${c5:0:8}")" ]
  verdict "a commit's every header is read by name, each identity without its time and zone" $?
  out=$(printf 'object %s\ntype commit\ntag t1\ntagger a 1 +2 x <123+a@users.noreply.github.com> 1789000000 -0700\n\nm\n' "$c1" | tag_text_lines T
        printf 'object %s\ntype commit\ntag t2\ntagger b <123+b@users.noreply.github.com> 1789000001 +0530\n\nn\n' "$c1" | tag_text_lines U)
  [ "$out" = "$(printf 'm\ttag T name\tt1\nm\ttag T tagger\ta 1 +2 x <123+a@users.noreply.github.com>\nm\ttag T message:1\tm\nm\ttag U name\tt2\nm\ttag U tagger\tb <123+b@users.noreply.github.com>\nm\ttag U message:1\tn')" ]
  verdict "…and so is a tag's name and tagger" $?
  c5=$(printf 'tree %s\nparent %s\nauthor a <123+a@users.noreply.github.com>  +0000\ncommitter b <123+b@users.noreply.github.com> 7 +\n\nm\n' \
       "$(git -C "$r" rev-parse "$c1^{tree}")" "$c1" | git -C "$r" hash-object -t commit -w --literally --stdin)
  out=$(commit_lines "$c5^!" | command grep -E 'author|committer'
        printf 'object %s\ntype commit\ntag v tagger w\ntagger c tag d <123+c@users.noreply.github.com>  +0000\n\n' "$c1" | tag_text_lines V
        printf 'object %s\ntype commit\ntag x\ntagger e <123+e@users.noreply.github.com> 7 +\n\n' "$c1" | tag_text_lines W)
  [ "$out" = "$(printf 'm\tcommit %s author\ta <123+a@users.noreply.github.com>  +0000\nm\tcommit %s committer\tb <123+b@users.noreply.github.com> 7 +\nm\ttag V name\tv tagger w\nm\ttag V tagger\tc tag d <123+c@users.noreply.github.com>  +0000\nm\ttag W name\tx\nm\ttag W tagger\te <123+e@users.noreply.github.com> 7 +' "${c5:0:8}" "${c5:0:8}")" ]
  verdict "…dropping only the time and zone git writes: an identity with any other tail is read whole, and a header is known by its first word" $?
  k=$(printf 'db at 192.168.10.22\n' | git -C "$r" hash-object -w --stdin)
  w=$(printf 'bin\000mail carol@corp-private.test\n' | git -C "$r" hash-object -w --stdin)
  z0=$(git -C "$r" hash-object -w --stdin < /dev/null)
  t3=$(printf '100644 %s r.txt\n100644 %s d/bin-eve@corp-private.test.dat\n100644 %s d/empty-eve@corp-private.test.md\n100644 %s u/\347\254\224\350\256\260 a.md\n' \
       "$k" "$w" "$z0" "$blob" | st_tree "$r")
  pc=$(GIT_COMMITTER_EMAIL=dave@corp-private.test git -C "$r" commit-tree "$t3" -m 'root by eve@corp-private.test')
  out=$(commit_lines "$pc" | scan_lines)
  exactly "$(printf '%s\n' \
    "commit ${pc:0:8} message:1: email: eve@corp-private.test" \
    "commit ${pc:0:8} r.txt:1: private-ip: 192.168.10.22" \
    "commit ${pc:0:8} d/bin-eve@corp-private.test.dat:0: email: bin-eve@corp-private.test.dat" \
    "commit ${pc:0:8} d/bin-eve@corp-private.test.dat:1: email: carol@corp-private.test" \
    "commit ${pc:0:8} d/empty-eve@corp-private.test.md:0: email: empty-eve@corp-private.test.md" \
    "commit ${pc:0:8} u/$(printf '\347\254\224\350\256\260') a.md:1: email: bob@corp-private.test")"
  verdict "a root commit's message, content, binary content and every added path are read" $?
  k=$(printf 'x\n' | git -C "$r" hash-object -w --stdin)
  t3=$(printf '100644 blob %s\t.gitattributes\n' "$(printf '*.cfg -diff\n*.ini binary\n*.txt diff=hide\n' | git -C "$r" hash-object -w --stdin)" | git -C "$r" mktree)
  m1=$(git -C "$r" commit-tree "$t3" -m attrs)
  git -C "$r" config diff.hide.textconv 'sed s/10/XX/'
  git -C "$r" config diff.hide.command true
  git -C "$r" config diff.hide.binary true
  t3=$(printf '100644 %s .gitattributes\n100644 %s a.cfg\n100644 %s b.ini\n100644 %s h.txt\n' \
         "$(git -C "$r" rev-parse "$m1:.gitattributes")" \
         "$(printf 'db at 10.4.4.1\n' | git -C "$r" hash-object -w --stdin)" \
         "$(printf 'db at 10.4.4.2\n' | git -C "$r" hash-object -w --stdin)" \
         "$(printf 'db at 10.4.4.3\n' | git -C "$r" hash-object -w --stdin)" | st_tree "$r")
  m2=$(git -C "$r" commit-tree "$t3" -p "$m1" -m content)
  out=$(commit_lines "$m2^!" | scan_lines)
  exactly "$(printf 'commit %s a.cfg:1: private-ip: 10.4.4.1\ncommit %s b.ini:1: private-ip: 10.4.4.2\ncommit %s h.txt:1: private-ip: 10.4.4.3' "${m2:0:8}" "${m2:0:8}" "${m2:0:8}")"
  verdict "no attribute or diff driver hides content: -diff, binary and a textconv/external driver" $?
  git -C "$r" config --unset diff.hide.textconv; git -C "$r" config --unset diff.hide.command; git -C "$r" config --unset diff.hide.binary
  k=$( { head -c 9000 < /dev/zero | tr '\000' 'x'; printf '\n\000mail eve@corp-private.test\n'; } | git -C "$r" hash-object -w --stdin)
  t3=$(printf '100644 %s a-late.txt\n100644 %s z.txt\n' "$k" "$(printf 'db at 10.5.5.5\n' | git -C "$r" hash-object -w --stdin)" | st_tree "$r")
  m1=$(git -C "$r" commit-tree "$t3" -m late)
  out=$(commit_lines "$m1" | scan_lines)
  exactly "$(printf 'commit %s a-late.txt:2: email: eve@corp-private.test\ncommit %s z.txt:1: private-ip: 10.5.5.5' "${m1:0:8}" "${m1:0:8}")"
  verdict "a NUL deep inside a text file silences neither its own later bytes nor the next file" $?
  m1=$(git -C "$r" commit-tree "$(printf '100644 blob %s\ta.txt\n' "$z0" | git -C "$r" mktree)" -p "$c1" -m a)
  m2=$(git -C "$r" commit-tree "$(printf '100644 blob %s\tb.txt\n' "$z0" | git -C "$r" mktree)" -p "$c1" -m b)
  mt=$(printf '100644 blob %s\ta.txt\n100644 blob %s\tb.txt\n100644 blob %s\te.txt\n' "$z0" "$z0" "$blob" | git -C "$r" mktree)
  mg=$(git -C "$r" commit-tree "$mt" -p "$m1" -p "$m2" -m merge)
  out=$(commit_lines "$mg^!" | scan_lines)
  exactly "$(printf 'commit %s e.txt:1: email: bob@corp-private.test\n%.0s' "${mg:0:8}" 1 "${mg:0:8}" 2)"
  verdict "an evil merge's own content is read, against each parent" $?
  k=$(printf 'hello\n' | git -C "$r" hash-object -w --stdin)
  m1=$(git -C "$r" commit-tree "$(printf '100644 blob %s\tt.txt\n' "$k" | git -C "$r" mktree)" -p "$c1" -m file)
  k=$(printf '/Users/someone/secret' | git -C "$r" hash-object -w --stdin)
  ct=$(git -C "$r" commit-tree "$(printf '120000 blob %s\tt.txt\n' "$k" | git -C "$r" mktree)" -p "$m1" -m link)
  out=$(commit_lines "$ct^!" | scan_lines)
  exactly "commit ${ct:0:8} t.txt:1: home-path: /Users/someone/"; verdict "a file turned into a symlink publishes its target, and it is read" $?
  k=$(printf 'a\n\n\nb 10.6.6.6\n' | git -C "$r" hash-object -w --stdin)
  for o in diff.noprefix diff.mnemonicPrefix diff.suppressBlankEmpty; do git -C "$r" config "$o" true; done
  git -C "$r" config diff.context 7; git -C "$r" config diff.ignoreSubmodules all; git -C "$r" config diff.submodule log
  git -C "$r" config core.quotePath true
  m1=$(git -C "$r" commit-tree "$(printf '100644 %s sub/x.txt\n160000 %s mod\n100644 %s privacy_scan.sh\n' "$k" "$c2" "$w" | st_tree "$r")" -m cfg)
  out=$(commit_lines "$m1" | scan_lines)
  exactly "commit ${m1:0:8} sub/x.txt:4: private-ip: 10.6.6.6" \
    && command grep -qF "$(printf 'c\tcommit %s mod:1\tSubproject commit %s' "${m1:0:8}" "$c2")" <<< "$(commit_lines "$m1")"
  verdict "no diff setting moves a line number, a path or a submodule's id, and what the scanner's own file holds gives no built-in finding" $?
  for o in diff.noprefix diff.mnemonicPrefix diff.suppressBlankEmpty diff.context diff.ignoreSubmodules diff.submodule core.quotePath; do
    git -C "$r" config --unset "$o"
  done
  k=$(printf 'nl\n' | git -C "$r" hash-object -w --stdin)
  i=$(mktemp "$WORK/index.XXXXXX"); rm -f "$i"
  printf '100644 %s\tl1\nl2-eve@corp-private.test.txt\000100644 %s\tt1\tt2-eve@corp-private.test.txt\000' "$k" "$k" \
    | GIT_INDEX_FILE=$i git -C "$r" update-index -z --index-info
  m1=$(git -C "$r" commit-tree "$(GIT_INDEX_FILE=$i git -C "$r" write-tree)" -m lf); rm -f "$i"
  out=$(commit_lines "$m1" | scan_lines)
  has 'l1 l2-eve@corp-private.test.txt:0: email: l2-eve@corp-private.test.txt' \
    && has 't1 t2-eve@corp-private.test.txt:0: email: t2-eve@corp-private.test.txt'
  verdict "a line feed or a tab in a path reads as a blank, so the path's every part is read" $?
  k=$(printf 'x\n' | git -C "$r" hash-object -w --stdin)
  m1=$(git -C "$r" commit-tree "$(printf '100644 %s a.txt\n100644 %s privacy_scan.sh/in.txt\n' "$k" "$k" | st_tree "$r")" -m selfdir)
  m2=$(git -C "$r" commit-tree "$(printf '100644 %s privacy_scan.sh\n100644 %s zz-eve@corp-private.test.txt\n' "$k" "$k" | st_tree "$r")" -m selffile)
  printf 'privacy_sca[n]\n' > "$r/.privacy-denylist"
  out=$(commit_lines "$m1" | scan_lines)
  exactly "$(printf 'commit %s privacy_scan.sh:0: denylist: privacy_scan\ncommit %s privacy_scan.sh/in.txt:0: denylist: privacy_scan' "${m1:0:8}" "${m1:0:8}")"
  verdict "a commit's directory named like the scanner is read, and so is what it holds" $?
  out=$(commit_lines "$m2" | scan_lines)
  rm -f "$r/.privacy-denylist"
  exactly "$(printf 'commit %s privacy_scan.sh:0: denylist: privacy_scan\ncommit %s zz-eve@corp-private.test.txt:0: email: zz-eve@corp-private.test.txt' "${m2:0:8}" "${m2:0:8}")"
  verdict "…and the scanner's own file's path meets the local lists like any path, and the paths after it are read" $?
  printf 'privacy_sca[n]\n' > "$r/.privacy-denylist"
  tt=$(printf '100644 %s %s/in.txt\n100644 %s %s.txt\n' "$k" "$SELF" "$k" "$SELF" | st_tree "$r")
  out=$(object_lines 'tag-target x' "$tt" | scan_lines)
  rm -f "$r/.privacy-denylist"
  exactly "$(printf '%s\n' \
    "tag-target x $SELF:0: denylist: privacy_scan" \
    "tag-target x $SELF/in.txt:0: denylist: privacy_scan" \
    "tag-target x $SELF.txt:0: denylist: privacy_scan")"
  verdict "a pushed tree's directory named like the scanner is read, and what it holds" $?
  m1=$(git -C "$r" commit-tree "$(printf '100644 %s d.txt\n' "$(printf 'keep\ngone+10.7.7.1\n' | git -C "$r" hash-object -w --stdin)" | st_tree "$r")" -m pre)
  m2=$(git -C "$r" commit-tree "$(printf '100644 %s d.txt\n100644 %s q"x.txt\n' \
         "$(printf 'keep\nx\ndiff --git a/n b/n 10.7.7.2\ny\n@@ -1 +1 @@ 10.7.7.3\n' | git -C "$r" hash-object -w --stdin)" \
         "$(printf 'db at 10.7.7.4\n' | git -C "$r" hash-object -w --stdin)" | st_tree "$r")" -p "$m1" -m hunks)
  out=$(commit_lines "$m2^!" | scan_lines)
  exactly "$(printf 'commit %s d.txt:3: private-ip: 10.7.7.2\ncommit %s d.txt:5: private-ip: 10.7.7.3\ncommit %s q\\"x.txt:1: private-ip: 10.7.7.4' "${m2:0:8}" "${m2:0:8}" "${m2:0:8}")"
  verdict "an added line shaped like a diff or hunk header is read at its own number, a quoted path keeps its escapes, and a deleted line is not read" $?
  lw=$(git -C "$r" hash-object -t tree -w /dev/null)
  k=$(printf 'db at 10.1.2.9\n' | git -C "$r" hash-object -w --stdin)
  i=$(printf '100644 blob %s\tleak.txt\n' "$k" | git -C "$r" mktree)
  t3=$(printf '040000 tree %s\tprivacy-scan: allow eve@corp-private.test\n040000 tree %s\tprivacy_scan.sh\n' "$lw" "$i" | git -C "$r" mktree)
  m1=$(git -C "$r" commit-tree "$t3" -p "$c1" -m dirs)
  out=$(commit_lines "$m1^!" | scan_lines)
  exactly "$(printf 'commit %s privacy-scan: allow eve@corp-private.test:0: email: eve@corp-private.test\ncommit %s privacy_scan.sh/leak.txt:1: private-ip: 10.1.2.9' "${m1:0:8}" "${m1:0:8}")"
  verdict "a commit's empty directory is read by its name, whatever the name carries, and a directory named like the scanner is read whole" $?
  out=$(object_lines tt "$t3" | scan_lines)
  exactly "$(printf 'tt privacy-scan: allow eve@corp-private.test:0: email: eve@corp-private.test\ntt privacy_scan.sh/leak.txt:1: private-ip: 10.1.2.9')"
  verdict "…and so in a tree a ref names" $?
  k=$(printf 'zebraword here\n' | git -C "$r" hash-object -w --stdin)
  m1=$(git -C "$r" commit-tree "$(printf '100644 blob %s\tnote.txt\n' "$k" | git -C "$r" mktree)" -m base)
  m2=$(git -C "$r" commit-tree "$(printf '100644 blob %s\tmoved.txt\n' "$k" | git -C "$r" mktree)" -p "$m1" -m rename)
  mt=$(git -C "$r" commit-tree "$(printf '100644 blob %s\tnote.txt\n100644 blob %s\tcopy.txt\n' "$k" "$k" | git -C "$r" mktree)" -p "$m1" -m copy)
  printf 'zebr[a]word\n' > "$t/cfg/workflows/privacy-denylist"
  out=$(XDG_CONFIG_HOME=$t/cfg; { commit_lines "$m2^!"; commit_lines "$mt^!"; } | scan_lines)
  exactly "$(printf 'commit %s moved.txt:1: denylist: zebraword\ncommit %s copy.txt:1: denylist: zebraword' "${m2:0:8}" "${mt:0:8}")"
  verdict "a rename and a copy read as additions: the unchanged text under a new path is read" $?
  printf 'ZEBRAword\n' > "$t/zc"
  out=$(XDG_CONFIG_HOME=$t/cfg; cd "$t" && files_to_lines zc | scan_lines)
  exactly 'zc:1: denylist: ZEBRAword'; verdict "the denylist ignores case" $?
  printf '^zebra\n' > "$t/cfg/workflows/privacy-denylist"
  printf 'zebra at the start\nno zebra here\n' > "$t/za"
  out=$(XDG_CONFIG_HOME=$t/cfg; cd "$t" && files_to_lines za | scan_lines)
  exactly 'za:1: denylist: zebra'; verdict "a denylist line reads each line's text alone: ^ is where the text starts" $?
  rm -f "$t/cfg/workflows/privacy-denylist"
  mkdir -p "$t/xh/.config/workflows"; printf 'zebr[a]word\n' > "$t/xh/.config/workflows/privacy-denylist"
  out=$(unset XDG_CONFIG_HOME; HOME=$t/xh; cd "$t" && files_to_lines zc | scan_lines)
  exactly 'zc:1: denylist: ZEBRAword'; verdict "with XDG_CONFIG_HOME unset, a list is read from ~/.config" $?

  # -- the pre-commit reading: added paths and lines of the index, whatever
  # the path's bytes, a type change, the index a hook names, and a driver in
  # the way
  s="$t/staged"
  git init -q "$s" && ROOT=$s
  mkdir -p "$s/pdir" "$s/u"
  printf 'x\n' > "$s/pdir/eve@corp-private.test.txt"
  printf 'db at 192.168.10.21\n' > "$s/u/$(printf '\347\254\224\350\256\260').md"
  printf 'hello\n' > "$s/t.txt"
  printf 'first\n++ b/eve@corp-private.test\n' > "$s/plus.txt"
  printf 'one\ntwo\nthree\nfour\nfive\nsix\nseven\neight\ndb at 10.9.9.9  privacy-scan: allow\n' > "$s/old.txt"
  printf 'db at 10.9.9.8\n' > "$s/same.txt"
  printf '%s\n' 1 2 3 4 5 6 7 8 9 > "$s/ih.txt"
  printf '*.ini binary\n*.txt diff=hide\n' > "$s/.gitattributes"
  git -C "$s" config diff.hide.textconv 'sed s/10/XX/'
  git -C "$s" config diff.interHunkContext 10
  git -C "$s" add t.txt old.txt same.txt ih.txt .gitattributes && git -C "$s" commit -q -m base
  printf '%s\n' 1 2 3 'db at 10.9.9.4' 5 6 7 'db at 10.9.9.5' 9 > "$s/ih.txt"
  printf 'x\n' > "$s/mk privacy-scan: allow eve@corp-private.test.txt"
  git -C "$s" mv same.txt moved.txt
  printf 'x\n' > "$s/z-eve@corp-private.test.txt"
  git -C "$s" mv old.txt new-eve@corp-private.test.txt
  printf 'one\ntwo\nthree\nfour\nfive\nsix\nseven\neight\ndb at 10.9.9.9\n' > "$s/new-eve@corp-private.test.txt"
  rm "$s/t.txt" && ln -s /Users/someone/secret "$s/t.txt"
  printf 'x\000db at 10.7.7.7\n' > "$s/b.ini"
  copy_engine "$s"
  git -C "$s" add -A
  out=$(cd "$s" && export GIT_EXTERNAL_DIFF=true GIT_AUTHOR_NAME=b GIT_AUTHOR_EMAIL=person@company.test \
               GIT_LITERAL_PATHSPECS=1 GIT_ICASE_PATHSPECS=1 GIT_DIFF_OPTS=-u9 && bash "$SELF" --staged 2>/dev/null)
  exactly "$(printf '%s\n' \
    'pdir/eve@corp-private.test.txt:0: email: eve@corp-private.test.txt' \
    "u/$(printf '\347\254\224\350\256\260').md:1: private-ip: 192.168.10.21" \
    't.txt:1: home-path: /Users/someone/' \
    'plus.txt:2: email: eve@corp-private.test' \
    'new-eve@corp-private.test.txt:0: email: new-eve@corp-private.test.txt' \
    'new-eve@corp-private.test.txt:9: private-ip: 10.9.9.9' \
    'b.ini:1: private-ip: 10.7.7.7' \
    'moved.txt:1: private-ip: 10.9.9.8' \
    'z-eve@corp-private.test.txt:0: email: z-eve@corp-private.test.txt' \
    'ih.txt:4: private-ip: 10.9.9.4' \
    'ih.txt:8: private-ip: 10.9.9.5' \
    'mk privacy-scan: allow eve@corp-private.test.txt:0: email: eve@corp-private.test.txt' \
    'author ident: email: person@company.test')"
  verdict "the pre-commit reading carries paths (one carrying the marker), lines (one shaped like a header, two git would join), renames, a type change, binary content and the identity — past any diff driver, context setting or pathspec switch, and no built-in shape the scanner's own files hold" $?
  git -C "$s" reset -q
  i=$(mktemp "$WORK/index.XXXXXX"); cp "$s/.git/index" "$i"
  printf 'db at 10.8.8.8\n' > "$s/hook-index.txt"
  GIT_INDEX_FILE=$i git -C "$s" add hook-index.txt
  out=$(export GIT_INDEX_FILE=$i; staged_lines | scan_lines)
  rm -f "$i" "$s/hook-index.txt"
  exactly 'hook-index.txt:1: private-ip: 10.8.8.8'; verdict "the index a hook names (commit -a, commit <paths>) is the one read" $?
  git init -q "$t/staged2"; mkdir -p "$t/staged2/$SELF"; printf 'db at 10.1.2.8\n' > "$t/staged2/$SELF/leak.txt"
  git -C "$t/staged2" add -A
  out=$(ROOT=$t/staged2; staged_lines | scan_lines)
  exactly "$SELF/leak.txt:1: private-ip: 10.1.2.8"; verdict "…and a directory named like the scanner is read there too" $?
  git init -q "$t/staged3"
  printf 'x\n' > "$t/staged3/l1"$'\n'"l2-eve@corp-private.test.txt"
  printf 'x\n' > "$t/staged3/t1"$'\t'"t2-eve@corp-private.test.txt"
  git -C "$t/staged3" add -A
  out=$(ROOT=$t/staged3; staged_lines | scan_lines)
  exactly "$(printf '%s\n' 'l1 l2-eve@corp-private.test.txt:0: email: l2-eve@corp-private.test.txt' \
                           't1 t2-eve@corp-private.test.txt:0: email: t2-eve@corp-private.test.txt')"
  verdict "…and a line feed or a tab in a staged path reads as a blank" $?
  git -C "$s" add -A && git -C "$s" commit -q -m staged

  # -- a hex run that begins an object in a listed repository: at the shortest
  # length, in either case, in every listed repository; not a ref named like
  # one, nor an object this repository holds, nor a run of six
  p="$t/private"
  git init -q "$p" && printf '' > "$p/empty" && git -C "$p" add empty && git -C "$p" commit -q -m p
  pc=$(git -C "$p" rev-parse HEAD)
  git -C "$p" tag deadbeef1
  for i in 1 2 3 4 5 6 7 8 9; do
    pb=$(printf 'p%s\n' "$i" | git -C "$p" hash-object -w --stdin)
    case "${pb:0:7}" in *[a-f]*[0-9]*|*[0-9]*[a-f]*) break ;; esac
  done
  p2="$t/private2"
  git init -q "$p2" && git -C "$p2" commit -q --allow-empty -m p2
  pc2=$(git -C "$p2" rev-parse HEAD)
  git -C "$ROOT" hash-object -w --stdin < /dev/null > /dev/null
  git -C "$ROOT" tag "${pc:0:10}"
  printf '# listed\n\n%s\n   \n%s\n' "$p" "$p2" > "$s/.privacy-repos"
  printf 'cites %s here\nsee deadbeef1 and 1234567 and %s\nagainst=4b825dc642cb6eb9a060e54bf8d69288fbee4904 index 0000000..e69de29\nalso %s\n' \
    "$(printf '%s' "${pb:0:7}" | tr a-f A-F)" "${pc:0:10}" "${pc2:0:9}" > "$s/cite"
  mkdir -p "$s/h-${pc:0:8}"; printf 'again %s\n' "${pc:0:8}" > "$s/h-${pc:0:8}/x"
  git -C "$s" add cite "h-${pc:0:8}/x"
  out=$(cd "$t/cfg" && staged_lines | scan_lines)
  exactly "$(printf 'cite:1: private-object: %s\ncite:2: private-object: %s\ncite:4: private-object: %s\nh-%s/x:0: private-object: %s\nh-%s/x:1: private-object: %s' \
            "${pb:0:7}" "${pc:0:10}" "${pc2:0:9}" "${pc:0:8}" "${pc:0:8}" "${pc:0:8}" "${pc:0:8}")" && unfailed
  verdict "a run beginning a listed repository's object fires — seven digits, either case, a second list entry, and a run this repository has as a ref NAME, in a path and in the text beside it; a ref named like a run, an object held here too, a run naming nothing and a blank list line do not" $?
  git -C "$s" rm -q --cached "h-${pc:0:8}/x"; rm -rf "$s/h-${pc:0:8}"
  # two blobs whose ids share their first seven digits (SHA-1): the run begins
  # both there, and only one of them here
  k=$(printf 'amb 11448\n' | git -C "$p" hash-object -w --stdin)
  i=$(printf 'amb 43325\n' | git -C "$p" hash-object -w --stdin)
  printf 'amb 11448\n' | git -C "$s" hash-object -w --stdin > /dev/null
  [ "${k:0:7}${i:0:7}" = ea32de5ea32de5 ] || { out=''; verdict "BROKEN FIXTURE: the two fixture blobs do not share the id prefix ea32de5" 1; }
  printf '%s\n' "$p" > "$s/.privacy-repos"
  out=$(printf 'm\tamb\tsee ea32de5 here\n' | scan_lines)
  exactly 'amb: private-object: ea32de5' && unfailed
  verdict "a run that begins two objects there fires while this repository holds only one of them" $?
  printf 'amb 43325\n' | git -C "$s" hash-object -w --stdin > /dev/null
  out=$(printf 'm\tamb\tsee ea32de5 here\n' | scan_lines)
  [ -z "$out" ] && unfailed; verdict "…and not once it holds both" $?
  p3="$t/private3"
  git init -q "$p3" && git -C "$p3" commit -q --allow-empty -m p3
  k=$(git -C "$p3" rev-parse HEAD)
  printf '%s\n' "$p3" > "$s/.privacy-repos"
  i=$(cd "$p3/.git/objects/${k:0:2}" && pwd -P)
  chmod 000 "$i"
  if [ -r "$i" ]; then
    echo "ok   (an unreadable object directory: not exercisable as root)"
  else
    out=$(printf 'm\tq\tsee %s\n' "${k:0:9}" | scan_lines)
    failed "privacy-repos: $p3: cannot read $i" && [ -z "$out" ]
    verdict "a listed repository with an object directory it cannot read is a scan that could not run" $?
  fi
  chmod 755 "$i"; : > "$FAILED"
  git -C "$p3" gc -q
  i=$(cd "$p3/.git/objects/pack" && pwd -P)/$(ls "$p3/.git/objects/pack" | command grep '\.idx$')
  chmod 000 "$i"
  if [ -r "$i" ]; then
    echo "ok   (an unreadable pack index: not exercisable as root)"
  else
    out=$(printf 'm\tq\tsee %s\n' "${k:0:9}" | scan_lines)
    failed "privacy-repos: $p3: cannot read $i"; verdict "…and so is one whose pack index it cannot read, which git passes over in silence" $?
  fi
  chmod 644 "$i"; : > "$FAILED"
  i=$(cd "$p3/.git/objects/pack" && pwd -P)
  chmod 644 "$i"
  if [ -x "$i" ]; then
    echo "ok   (an object directory that cannot be entered: not exercisable as root)"
  else
    out=$(printf 'm\tq\tsee %s\n' "${k:0:9}" | scan_lines)
    [ "$(cat "$FAILED")" = "privacy-repos: $p3: cannot read $i" ]
    verdict "…and so is one with a directory it can list but not enter, which is named" $?
  fi
  chmod 755 "$i"; : > "$FAILED"
  # alternates: a comment, a blank line, a store named relative to this one,
  # then one it cannot read; then one named by an alternate's own alternates
  ab=$(cd "$t" && pwd -P)/alt-bad
  mkdir -p "$t/alt-rel/info" "$ab"
  printf '# a comment\n\n../../../alt-rel\n%s\n' "$ab" > "$p3/.git/objects/info/alternates"
  chmod 000 "$ab"
  if [ -r "$ab" ]; then
    echo "ok   (an unreadable alternate: not exercisable as root)"
  else
    printf '%s\n' "$p3" "$p" > "$s/.privacy-repos"
    out=$(printf 'm\tq\tsee %s\n' "${pc:0:10}" | scan_lines)
    failed "privacy-repos: $p3: cannot read $ab" && [ "$(awk 'END { print NR }' "$FAILED")" -eq 1 ] \
      && exactly "q: private-object: ${pc:0:10}"
    verdict "…and so is one whose alternate it cannot read, past a comment, a blank line and a relative one; the next listed repository is still asked" $?
    printf '%s\n' "$p3" > "$s/.privacy-repos"
    printf '../../../alt-rel\n' > "$p3/.git/objects/info/alternates"
    printf '%s\n' "$ab" > "$t/alt-rel/info/alternates"
    : > "$FAILED"; out=$(printf 'm\tq\tsee %s\n' "${k:0:9}" | scan_lines)
    failed "privacy-repos: $p3: cannot read $ab"; verdict "…and so is one an alternate's own alternates name" $?
    rm -f "$t/alt-rel/info/alternates"
  fi
  chmod 755 "$ab"; : > "$FAILED"
  printf '%s\n' "$p3" > "$s/.privacy-repos"
  out=$(printf 'm\tq\tsee %s\n' "${k:0:9}" | scan_lines 2>&1)
  exactly "q: private-object: ${k:0:9}" && unfailed; verdict "…and once it can read them all, the run fires again, and nothing else is said" $?
  rm -f "$p3/.git/objects/info/alternates"
  : > "$FAILED"; out=$(printf 'm\tq\tsee %s\n' "${k:0:9}" | scan_lines 2>&1)
  exactly "q: private-object: ${k:0:9}" && unfailed; verdict "…as with no alternates at all" $?
  # a chain of alternates deeper than git reads: git says so, and still exits 0
  for i in 0 1 2 3 4 5 6 7; do git init -q --bare "$t/chain$i"; done
  for i in 0 1 2 3 4 5 6; do
    printf '%s\n' "$(cd "$t/chain$((i + 1))/objects" && pwd -P)" > "$t/chain$i/objects/info/alternates"
  done
  printf '%s\n' "$t/chain0" > "$s/.privacy-repos"
  chmod 000 "$t/chain7/objects"
  out=$(printf 'm\tq\tsee %s\n' "${k:0:9}" | scan_lines)
  failed "privacy-repos: $t/chain0: the lookup of ${k:0:9}: error: " && failed "nesting too deep" \
    && { [ -r "$t/chain7/objects" ] || ! failed "cannot read"; }
  verdict "…and a lookup git answers with an error of its own is a scan that could not run (a store past git's depth is not asked to be readable)" $?
  chmod 755 "$t/chain7/objects"
  : > "$FAILED"; chmod 000 "$t/chain6/objects"
  if [ -r "$t/chain6/objects" ]; then
    echo "ok   (an unreadable store at the deepest level git reads: not exercisable as root)"
  else
    out=$(printf 'm\tq\tsee %s\n' "${k:0:9}" | scan_lines)
    failed "privacy-repos: $t/chain0: cannot read " && failed "chain6/objects" \
      && [ "$(awk 'END { print NR }' "$FAILED")" -eq 1 ]
    verdict "…while a store at the sixth level, which git does read, is asked to be readable like the rest" $?
  fi
  chmod 755 "$t/chain6/objects"
  : > "$FAILED"; printf '%s\n' "$p3" > "$s/.privacy-repos"
  out=$(xg() { [ "${3:-}" = "${3#--disambiguate=}" ] || return 5; ( unset GIT_DIR; git -C "$@" ); }
        printf 'm\tq\tsee %s\n' "${k:0:9}" | scan_lines)
  failed "privacy-repos: $p3: the lookup of ${k:0:9} failed"; verdict "…and a lookup that fails is a scan that could not run" $?
  : > "$FAILED"
  printf '%s\n' "$p" "$t/no-such-repo" > "$s/.privacy-repos"
  out=$(printf 'm\tp\tno hex here\n' | scan_lines)
  failed "not a repository's top directory: $t/no-such-repo" && [ "$(awk 'END { print NR }' "$FAILED")" -eq 1 ]
  verdict "every listed path is checked when the text holds no hex run" $?
  : > "$FAILED"
  printf '%s\n' "$p" "$p2" > "$s/.privacy-repos"
  out=$(printf 'm\tp\tno hex here\n' | scan_lines)
  [ -z "$out" ] && unfailed; verdict "…and a text without one, over good repositories, reads clean" $?
  mkdir "$t/fixed.local.named"
  out=$(mktemp() { printf '%s\n' "$t/fixed"; }; printf 'm\tp\tsee %s\n' "${pc:0:8}" | scan_lines)
  failed 'no temporary file for the private-repository lookup' && [ "$(awk 'END { print NR }' "$FAILED")" -eq 1 ]
  verdict "a lookup with nowhere to write is a scan that could not run, said once" $?
  : > "$FAILED"; rm -rf "$t/fixed"*
  out=$(printf 'x\tr abcdef ABCDEF1 %s %s\n' "$(printf 'a%.0s' $(seq 64))" "$(printf 'b%.0s' $(seq 65))" | hex_tokens | tr '\n' ' ')
  [ "$out" = "$(printf 'a%.0s' $(seq 64)) abcdef1 " ]; verdict "the runs looked up are 7 to 64 hex digits long" $?
  printf '%s\n' "$t/no-such-repo" "$s/pdir" "$t/cfg" > "$s/.privacy-repos"
  out=$(staged_lines | scan_lines)
  failed "not a repository's top directory: $t/no-such-repo" \
    && failed "not a repository's top directory: $s/pdir" \
    && failed "not a repository's top directory: $t/cfg"
  verdict "a listed path that is no repository's top — absent, inside a repository, or a plain directory — is a scan that could not run" $?
  : > "$FAILED"
  git clone -q --bare "$p2" "$t/bare.git"
  mkdir -p "$t/hm/priv"; git clone -q "$p" "$t/hm/priv/repo"
  printf '%s\n' "$t/bare.git" '~/priv/repo' > "$s/.privacy-repos"
  out=$(staged_lines | scan_lines)
  has "cite:4: private-object: ${pc2:0:9}" && has "cite:1: private-object: ${pb:0:7}" && unfailed
  verdict "a bare repository and a ~/ entry are both looked up" $?
  printf '~\n' > "$s/.privacy-repos"
  out=$(HOME=$p; staged_lines | scan_lines)
  has "cite:1: private-object: ${pb:0:7}" && unfailed; verdict "…and a bare ~ is the home directory" $?
  ln -s "$p" "$t/plink"
  printf '%s\n' "$t/plink" > "$s/.privacy-repos"
  out=$(staged_lines | scan_lines)
  has "cite:1: private-object: ${pb:0:7}" && unfailed; verdict "a listed symlink to a repository's top is that repository" $?
  printf '%s\n' "$t/bare.git/refs" > "$s/.privacy-repos"
  out=$(staged_lines | scan_lines)
  failed "not a repository's top directory: $t/bare.git/refs"; verdict "…and a directory inside a bare repository is no top" $?
  : > "$FAILED"
  git -C "$s" commit -q -m cite
  rm -f "$s/.privacy-repos"; mkdir "$s/.privacy-repos"
  out=$(staged_lines | scan_lines)
  failed "cannot read the list $s/.privacy-repos" && [ "$(awk 'END { print NR }' "$FAILED")" -eq 1 ]
  verdict "a list that cannot be read is a scan that could not run" $?
  rmdir "$s/.privacy-repos"; : > "$FAILED"
  printf '%s\n' "$p" > "$s/.privacy-repos"
  chmod 000 "$s/.privacy-repos"
  if [ -r "$s/.privacy-repos" ]; then
    echo "ok   (an unreadable list file: not exercisable as root)"
  else
    out=$(staged_lines | scan_lines)
    failed "cannot read the list $s/.privacy-repos"; verdict "…and so is a list file without read permission" $?
  fi
  chmod 600 "$s/.privacy-repos"; : > "$FAILED"
  printf '10.1.2.3 zebr(a\n  \nAKIA0\n' > "$t/cfg/workflows/privacy-denylist"
  out=$(XDG_CONFIG_HOME=$t/cfg; cd "$t" && files_to_lines bad | scan_lines)
  failed 'denylist: not an extended regex: 10.1.2.3 zebr(a' && has 'bad:25: private-ip: 10.1.2.3' \
    && has 'bad:11: denylist: AKIA0' && ! has 'bad:1: denylist'
  verdict "a denylist line that is no extended regex is a scan that could not run; a blank one matches nothing; the rules after both still read" $?
  : > "$FAILED"; rm -f "$t/cfg/workflows/privacy-denylist"
  # The lists of the main worktree, read from a linked one — as its hook runs,
  # with GIT_DIR and GIT_INDEX_FILE exported.
  printf 'zebr[a]word\n' > "$s/.privacy-denylist"
  git -C "$s" worktree add -q "$t/linked" 2> /dev/null
  printf 'see zebraword and %s\n' "${pc:0:10}" > "$t/linked/z.txt"
  git -C "$t/linked" add z.txt
  out=$(cd "$t/linked" && export GIT_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY \
        && GIT_OBJECT_DIRECTORY=$(cd "$(git rev-parse --git-common-dir)" && pwd)/objects \
        && GIT_DIR=$(git rev-parse --absolute-git-dir) && GIT_INDEX_FILE=$GIT_DIR/index && ROOT=$t/linked \
        && staged_lines | scan_lines)
  exactly "$(printf 'z.txt:1: denylist: zebraword\nz.txt:1: private-object: %s' "${pc:0:10}")" && unfailed
  verdict "a linked worktree's hook reads the main worktree's lists and asks the listed repository, not its own, whatever object store it names" $?
  rm -f "$s/.privacy-denylist" "$s/.privacy-repos"

  # -- the scanner's own files meet the two local lists like any file; only
  # the built-in shapes skip what they hold. A phrase and a listed
  # repository's object planted in the readers file are found by every
  # reading — paths given, --all, the index, a commit, a tree a tag or a
  # pushed ref names, and an untracked own-named file too — and a line
  # beside them carrying the marker is not; the self-test's fixtures
  # spell every shape, give no built-in finding; a companion's name under
  # sub/ is any file's. The phrase is assembled: this file holds no copy.
  ow="$t/own"; git init -q "$ow"; mkdir -p "$ow/privacy" "$ow/sub" "$t/ownx/workflows"
  copy_engine "$ow/privacy"; git -C "$ow" add -A && git -C "$ow" commit -q -m engine
  ph="zz-planted-"; ph="${ph}phrase"
  printf '# %s %s\n# %s  privacy-scan: allow\n' "$ph" "${pc2:0:10}" "$ph" >> "$ow/privacy/privacy_scan_readers.sh"
  nl=$(( $(awk 'END { print NR }' "$ow/privacy/privacy_scan_readers.sh") - 1 ))
  printf 'mail eve@corp-private.test\n' > "$ow/sub/privacy_scan_selftest.sh"
  printf 'zz-planted-phras[e]\n' > "$t/ownx/workflows/privacy-denylist"
  printf '%s\n' "$p2" > "$t/ownx/workflows/privacy-repos"
  exp=$(printf 'privacy/privacy_scan_readers.sh:%s: denylist: %s\nprivacy/privacy_scan_readers.sh:%s: private-object: %s' "$nl" "$ph" "$nl" "${pc2:0:10}")
  out=$(cd "$ow" && XDG_CONFIG_HOME=$t/ownx bash privacy/privacy_scan.sh privacy/privacy_scan_readers.sh privacy/privacy_scan_selftest.sh 2>/dev/null); rc=$?
  exactly "$exp" && [ "$rc" -eq 1 ]
  verdict "the local lists read the scanner's own files given as paths — a planted phrase and a listed repository's object, not a marked line — while the built-in shapes skip the self-test's fixtures" $?
  printf '# %s\nmail dave@corp-private.test\n' "$ph" > "$ow/privacy_scan.sh"
  out=$(cd "$ow" && XDG_CONFIG_HOME=$t/ownx bash privacy/privacy_scan.sh --all 2>/dev/null); rc=$?
  rm -f "$ow/privacy_scan.sh"
  exactly "$(printf '%s\nsub/privacy_scan_selftest.sh:1: email: eve@corp-private.test\nprivacy_scan.sh:1: denylist: %s' "$exp" "$ph")" && [ "$rc" -eq 1 ]
  verdict "…and so does --all, tracked and untracked: an own name at this repository's top is the name layer's too (its phrase read, its shape skipped), while a companion's name under sub/ is read like any file" $?
  printf 'zz-planted-phras[e]\nprivacy_scan_rea[d]ers\n' > "$t/ownx/workflows/privacy-denylist"
  git -C "$ow" add -A
  out=$(cd "$ow" && XDG_CONFIG_HOME=$t/ownx bash privacy/privacy_scan.sh --staged 2>/dev/null); rc=$?
  exp=$(printf 'privacy/privacy_scan_readers.sh:0: denylist: privacy_scan_readers\n%s\nsub/privacy_scan_selftest.sh:1: email: eve@corp-private.test' "$exp")
  exactly "$exp" && [ "$rc" -eq 1 ]
  verdict "…and so does the index, the own file's path included" $?
  git -C "$ow" commit -q -m plant
  out=$(cd "$ow" && XDG_CONFIG_HOME=$t/ownx bash privacy/privacy_scan.sh --commits HEAD^! 2>/dev/null); rc=$?
  exactly "$(printf '%s\n' "$exp" | sed "s/^/commit $(git -C "$ow" rev-parse HEAD | cut -c1-8) /")" && [ "$rc" -eq 1 ]
  verdict "…and so does a commit" $?
  printf 'zz-planted-phras[e]\n' > "$t/ownx/workflows/privacy-denylist"
  k=$(git -C "$ow" rev-parse 'HEAD^{tree}'); git -C "$ow" tag ot "$k"
  exp=$(printf 'ref-target %s privacy/privacy_scan_readers.sh:%s: denylist: %s\nref-target %s privacy/privacy_scan_readers.sh:%s: private-object: %s\nref-target %s sub/privacy_scan_selftest.sh:1: email: eve@corp-private.test' \
          "${k:0:12}" "$nl" "$ph" "${k:0:12}" "$nl" "${pc2:0:10}" "${k:0:12}")
  out=$(cd "$ow" && XDG_CONFIG_HOME=$t/ownx bash privacy/privacy_scan.sh --tags ot 2>/dev/null); rc=$?
  exactly "$exp" && [ "$rc" -eq 1 ]
  verdict "…and so does --tags, for a tag naming the tree" $?
  out=$(cd "$ow" && printf 'refs/heads/t %s refs/heads/t %s\n' "$k" "$z" | XDG_CONFIG_HOME=$t/ownx bash privacy/privacy_scan.sh --push origin 2>/dev/null); rc=$?
  exactly "$exp" && [ "$rc" -eq 1 ]
  verdict "…and so does pre-push, for a ref naming the tree" $?

  # -- every reading runs git from the repository's TOP wherever the engine
  # lives: git started below the top reads that subdirectory alone (ls-tree's
  # listing; a porcelain diff under diff.relative, from 2.28), and the engine
  # lives in privacy/ — run from there, a phrase and a shape outside privacy/
  # went unread at --tags and at pre-push, by every rule
  ft="$t/fulltree"; git init -q "$ft"; mkdir -p "$ft/privacy" "$ft/doc"; copy_engine "$ft/privacy"
  printf 'see %s\nmail carol@corp-private.test\n' "$ph" > "$ft/doc/notes.txt"
  git -C "$ft" add -A && git -C "$ft" commit -q -m tree && git -C "$ft" tag ft 'HEAD^{tree}'
  k=$(git -C "$ft" rev-parse 'HEAD^{tree}')
  printf 'zz-planted-phras[e]\n' > "$t/ownx/workflows/privacy-denylist"
  exp=$(printf 'ref-target %s doc/notes.txt:1: denylist: %s\nref-target %s doc/notes.txt:2: email: carol@corp-private.test' "${k:0:12}" "$ph" "${k:0:12}")
  out=$(cd "$ft/doc" && XDG_CONFIG_HOME=$t/ownx bash ../privacy/privacy_scan.sh --tags 2>/dev/null); rc=$?
  exactly "$exp" && [ "$rc" -eq 1 ]
  verdict "…and so does --tags with no name, CI's form, run from a subdirectory: the refs are found from the top too" $?
  # …and the pre-commit door under diff.relative=true, which narrows a diff
  # run below the top to that subdirectory — on a git that reads the key
  # (2.28 and later); an older git ignores it, and the leg SKIPs, named
  git -C "$ft" config diff.relative true
  printf 'see %s\nmail carol@corp-private.test\n' "$ph" > "$ft/doc/staged.txt"; git -C "$ft" add doc/staged.txt
  if command grep -qx 'doc/staged.txt' <<< "$(git -C "$ft/privacy" diff --cached --name-only)"; then
    echo "ok   (SKIP: $(git --version) ignores diff.relative (read from 2.28): the pre-commit door under it was not exercised)"
  else
    out=$(cd "$ft" && XDG_CONFIG_HOME=$t/ownx bash privacy/privacy_scan.sh --staged 2>/dev/null); rc=$?
    exactly "$(printf 'doc/staged.txt:1: denylist: %s\ndoc/staged.txt:2: email: carol@corp-private.test' "$ph")" && [ "$rc" -eq 1 ]
    verdict "…and the pre-commit door under diff.relative=true reads the whole index: git runs from the top" $?
  fi
  git -C "$ft" config --unset diff.relative

  # -- a commit that cites one and a denylisted word, read as history; then
  # the same commit once the published baseline reaches it; then a baseline
  # that names nothing
  ROOT=$r
  printf '%s\n' "$p" > "$t/cfg/workflows/privacy-repos"
  printf 'zebr[a]word\n' > "$t/cfg/workflows/privacy-denylist"
  c6=$(printf 'see %s zebraword\n' "${pc:0:8}" | git -C "$r" hash-object -w --stdin)
  c6=$(git -C "$r" commit-tree "$(printf '100644 %s cite.txt\n160000 %s mod\n' "$c6" "$pc" | st_tree "$r")" -p "$c2" -m cite)
  out=$(XDG_CONFIG_HOME=$t/cfg; commit_lines "$c6" | scan_lines)
  exactly "$(printf 'commit %s cite.txt:1: private-object: %s\ncommit %s cite.txt:1: denylist: zebraword\ncommit %s mod:1: private-object: %s\ncommit %s message:1: email: person@company.test' \
            "${c6:0:8}" "${pc:0:8}" "${c6:0:8}" "${c6:0:8}" "$pc" "${c2:0:8}")"
  verdict "a history reading refuses a cited object and a submodule pointing into a listed repository" $?
  c7=$(GIT_AUTHOR_NAME='zebraword team' GIT_AUTHOR_EMAIL=jane@gmail.test \
       GIT_COMMITTER_NAME=b GIT_COMMITTER_EMAIL=jane@gmail.test \
       git -C "$r" commit-tree "$(git -C "$r" rev-parse "$c1^{tree}")" -p "$c1" -m plain)
  out=$(XDG_CONFIG_HOME=$t/cfg; commit_lines "$c7" | scan_lines)
  exactly "commit ${c7:0:8} author: denylist: zebraword"
  verdict "a published identity is read by every rule but the e-mail shape: a denylisted word in it fires, an ordinary address does not" $?
  : > "$FAILED"
  git -C "$r" config privacy.published "$c6"
  out=$(XDG_CONFIG_HOME=$t/cfg; commit_lines "$c6" | scan_lines)
  exactly "commit ${c2:0:8} message:1: email: person@company.test" && unfailed
  verdict "a commit the published baseline reaches meets neither local list again, and the built-in shapes still read it" $?
  git -C "$r" config privacy.published 0123456789abcdef0123456789abcdef01234567
  out=$(XDG_CONFIG_HOME=$t/cfg; commit_lines "$c6" | scan_lines)
  failed 'privacy.published: not a commit here' && has "private-object: ${pc:0:8}" && has 'denylist: zebraword'
  verdict "a baseline that names no commit is a scan that could not run, and exempts nothing" $?
  : > "$FAILED"
  git -C "$r" config --unset privacy.published
  rm -f "$t/cfg/workflows/privacy-repos" "$t/cfg/workflows/privacy-denylist"


  # -- the dispatcher itself, run as the hooks and CI run it
  w="$t/whole"
  git init -q "$w" && copy_engine "$w"
  mkdir -p "$w/u" "$w/d" "$w/x\\ty"
  printf 'mail bob@corp-private.test\n' > "$w/u/$(printf '\347\254\224\350\256\260').md"
  printf 'bin\000db at 10.3.3.3\n' > "$w/d/bin-eve@corp-private.test.dat"
  printf 'db at 10.2.2.2\n' > "$w/x\\ty/f.txt"
  ln -s /Users/someone/secret "$w/d/link"
  printf 'tracked by carol@corp-private.test\n' > "$w/tracked.txt"
  printf 'db at 10.2.2.3\n' > "$w/gone.txt"
  git -C "$w" add tracked.txt gone.txt "$SELF" && rm "$w/gone.txt"
  git -C "$w" update-index --add --cacheinfo "160000,$c2,mod-eve@corp-private.test"
  git init -q "$w/nested-eve@corp-private.test"
  out=$(cd "$w/u" && bash "../$SELF" --all 2> /dev/null); rc=$?
  exactly "$(printf '%s\n' \
    "u/$(printf '\347\254\224\350\256\260').md:1: email: bob@corp-private.test" \
    'd/bin-eve@corp-private.test.dat:0: email: bin-eve@corp-private.test.dat' \
    'd/bin-eve@corp-private.test.dat:1: private-ip: 10.3.3.3' \
    'd/link:1: home-path: /Users/someone/' \
    'x\ty/f.txt:1: private-ip: 10.2.2.2' \
    'tracked.txt:1: email: carol@corp-private.test' \
    'gone.txt:1: private-ip: 10.2.2.3' \
    'nested-eve@corp-private.test/:0: email: nested-eve@corp-private.test' \
    'mod-eve@corp-private.test:0: email: mod-eve@corp-private.test')" && [ "$rc" -eq 1 ]
  verdict "--all, from a subdirectory, reads every tracked and untracked path and what it holds (binary, a target, the index copy of a deleted file), a submodule's path, and no built-in shape its own files hold; rc 1" $?
  git init -q --bare "$t/bare"
  out=$(cd "$t/bare" && bash "$w/$SELF" --all 2>&1); rc=$?
  [ "$rc" -eq 2 ] && has 'privacy_scan: --all: a bare repository holds no checkout' && ! has 'fatal:'
  verdict "…and a bare repository refuses (rc 2), saying why and nothing else" $?
  git init -q "$t/untracked-self" && copy_engine "$t/untracked-self"
  # EVERY engine file must be in the fixture for the arm below to mean
  # anything: the self-test files hold the control strings, and the arm reads
  # a corpus where they sit UNTRACKED — a copy_engine that ships fewer leaves
  # this arm comparing an absence
  [ -f "$t/untracked-self/$SELF" ] && [ -f "$t/untracked-self/privacy_scan_readers.sh" ] \
    && [ -f "$t/untracked-self/privacy_scan_selftest.sh" ] \
    || { out=''; verdict "BROKEN FIXTURE: copy_engine did not put every engine file in the corpus" 1; }
  printf 'nothing here\n' > "$t/untracked-self/clean.txt"
  printf 'db at 10.9.9.9\n' > "$t/untracked-self/zz.txt"          # sorts after the scanner
  git -C "$t/untracked-self" add clean.txt
  sd=$(printf 'db at 10.8.8.8\n' | git -C "$t/untracked-self" hash-object -w --stdin)
  git -C "$t/untracked-self" update-index --add --cacheinfo "100644,$sd,$SELF/held.txt"
  out=$(cd "$t/untracked-self" && bash "$SELF" --all 2>/dev/null); rc=$?
  exactly "$(printf '%s\n' "$SELF/held.txt:1: private-ip: 10.8.8.8" 'zz.txt:1: private-ip: 10.9.9.9')" && [ "$rc" -eq 1 ]
  verdict "--all gives no built-in finding where the engine's own files sit untracked either, while a DIRECTORY of that name is read like any other, and the untracked paths after it still read" $?
  k=$(printf 'side\n' | git -C "$w" hash-object -w --stdin)
  printf '100644 %s 1\tconf.txt\n100644 %s 2\tconf.txt\n100644 %s 3\tconf.txt\n' "$k" "$k" "$k" | git -C "$w" update-index --index-info
  out=$(cd "$w" && all_lines | cut -f2)
  [ "$(command grep -cx 'conf.txt:0' <<< "$out")" -eq 1 ] && command grep -qx 'tracked.txt:0' <<< "$out"
  verdict "--all reads a conflicted path once and every path after it, and a submodule by its commit id" $?
  git -C "$w" update-index --force-remove conf.txt
  printf '160000 %s\th\nA\000' "$c2" | git -C "$w" update-index -z --index-info
  out=$(cd "$w" && all_lines | awk -F'\t' '$1 != "s"' | command grep -F -e ':gitlink' -e 'h A:0')
  [ "$out" = "$(printf 'm\th A:0\th A\nm\th A:gitlink\t%s\nm\tmod-eve@corp-private.test:gitlink\t%s' "$c2" "$c2")" ]
  verdict "…a submodule's path being a path line, a line feed in it reading as a blank" $?
  printf 'h\nA\000' | git -C "$w" update-index -z --force-remove --stdin
  git -C "$w" update-index --add --cacheinfo "100644,1234567890123456789012345678901234567890,ghost.txt"
  out=$(cd "$w" && bash "$SELF" --all 2>&1); rc=$?
  has 'cannot read the index copy of ghost.txt' && [ "$rc" -eq 2 ]; verdict "--all refuses (rc 2) a tracked path it can read neither in the tree nor in the index" $?
  git -C "$w" update-index --force-remove ghost.txt
  printf 'db at 10.2.2.5\n' > "$w/locked.txt"; chmod 000 "$w/locked.txt"
  if [ -r "$w/locked.txt" ]; then
    echo "ok   (an unreadable file: not exercisable as root)"
  else
    out=$(cd "$w" && bash "$SELF" locked.txt 2>&1); rc=$?
    has 'cannot read locked.txt' && [ "$rc" -eq 2 ]; verdict "a file it cannot read refuses (rc 2)" $?
  fi
  rm -f "$w/locked.txt"
  copy_engine "$t/none"
  out=$(cd "$t/none" && bash "./$SELF" --all 2>&1); rc=$?
  [ "$rc" -eq 2 ] && has 'privacy_scan: --all: not a git repository'; verdict "--all outside a repository refuses (rc 2), and says so" $?
  out=$(cd "$w" && bash "$SELF" tracked.txt u 2>&1); rc=$?
  has 'tracked.txt:1: email: carol@corp-private.test' && has 'did not read everything' \
    && [ "$(command grep -c 'not a file: u' <<< "$out")" -eq 1 ] && [ "$rc" -eq 2 ]
  verdict "a path argument that is no file refuses (rc 2), after printing what the other paths hold" $?
  out=$(cd "$w" && bash "$SELF" nope.txt 2>&1); rc=$?
  has 'no such file: nope.txt' && [ "$rc" -eq 2 ]; verdict "…and so does one that does not exist" $?
  out=$(cd "$w" && bash "$SELF" "./$SELF" "$w/$SELF" tracked.txt d/link tracked.txt 2>/dev/null); rc=$?
  [ "$out" = $'d/link:1: home-path: /Users/someone/\ntracked.txt:1: email: carol@corp-private.test' ] && [ "$rc" -eq 1 ]
  verdict "every path given is read — the scanner's own file, by any spelling of its path, with no built-in finding — each finding printed once, and findings exit 1" $?
  out=$(cd "$w" && bash "$SELF" tracked.txt 2>&1 >/dev/null)
  has '1 finding(s)'; verdict "…and the count of findings is said on stderr" $?
  out=$(cd "$w" && bash "$SELF" tracked.txt 2>&1 >/dev/null)
  has 'note — no local denylist'; verdict "a run with no local list says so on stderr" $?
  printf '# nothing\n' > "$w/.privacy-denylist"
  out=$(cd "$w" && bash "$SELF" tracked.txt 2>&1 >/dev/null); rc=$?
  ! has 'note — no local denylist' && [ "$rc" -eq 1 ]; verdict "…and a run with one, of comments only, does not, and reads on" $?
  rm -f "$w/.privacy-denylist"
  printf '%s\n' "$p" > "$w/.privacy-repos"
  out=$(cd "$w" && bash "$SELF" tracked.txt 2>&1 >/dev/null)
  ! has 'note — no local denylist'; verdict "…nor one with a private-repository list alone" $?
  rm -f "$w/.privacy-repos"
  # --message: what git will keep
  git -C "$w" config commit.cleanup default
  printf 'subject\n\nx # ------------------------ >8 ------------------------\n# y\n#  >8 --\n# y\n# --- >8 \n# y\n# --- >8 --- x\n# y\n# --- >8 ---\n# y\n# ------------------------ >8 ------------------------\nsee #3 eve@corp-private.test\n' > "$t/msg-near"
  out=$(cd "$w" && bash "$SELF" --message "$t/msg-near" 2>/dev/null)
  exactly 'commit message:14: email: eve@corp-private.test'
  verdict "an edited message is cut only at git's own scissors line, followed by a # line; a # inside a line hides nothing" $?
  printf 'subject\n\n# On branch eve@corp-private.test\n#\tnotes-10.1.2.3.txt\n# ------------------------ >8 ------------------------\n# Do not modify\n-was dave@corp-private.test\n' > "$t/msg"
  printf 'subject\n\n# ------------------------ >8 ------------------------\nnot a cut dave@corp-private.test\n' > "$t/msg-cut"
  out=$(cd "$w" && bash "$SELF" --message "$t/msg" 2>/dev/null); rc=$?
  [ -z "$out" ] && [ "$rc" -eq 0 ]; verdict "an edited message drops the # lines git strips, and stops at the cut line" $?
  out=$(cd "$w" && bash "$SELF" --message "$t/msg-cut" 2>/dev/null); rc=$?
  exactly 'commit message:4: email: dave@corp-private.test' && [ "$rc" -eq 1 ]
  verdict "…a scissors line with no # line after it is no cut" $?
  out=$(cd "$w" && GIT_EDITOR=: bash "$SELF" --message "$t/msg" 2>/dev/null); rc=$?
  exactly $'commit message:3: email: eve@corp-private.test\ncommit message:4: private-ip: 10.1.2.3\ncommit message:7: email: dave@corp-private.test' && [ "$rc" -eq 1 ]
  verdict "a message git does not edit (-m, -F) is read whole" $?
  out=$(cd "$w" && COMMIT_MSG_WHOLE=1 bash "$SELF" --message "$t/msg" 2>/dev/null)
  exactly $'commit message:3: email: eve@corp-private.test\ncommit message:4: private-ip: 10.1.2.3\ncommit message:7: email: dave@corp-private.test'
  verdict "…and so is a published one (COMMIT_MSG_WHOLE=1)" $?
  git -C "$w" config commit.cleanup whitespace
  out=$(cd "$w" && bash "$SELF" --message "$t/msg" 2>/dev/null)
  has 'commit message:7: email: dave@corp-private.test'; verdict "…and one git keeps as written (commit.cleanup whitespace)" $?
  git -C "$w" config commit.cleanup verbatim
  out=$(cd "$w" && bash "$SELF" --message "$t/msg" 2>/dev/null)
  has 'commit message:7: email: dave@corp-private.test'; verdict "…or verbatim" $?
  out=$(cd "$t/none" && bash "$w/$SELF" --message "$t/msg" 2>/dev/null)
  has 'commit message:7: email: dave@corp-private.test'; verdict "…the settings being the scanned repository's, wherever the scan runs from" $?
  git -C "$w" config commit.cleanup scissors
  out=$(cd "$w" && bash "$SELF" --message "$t/msg" 2>/dev/null)
  exactly $'commit message:3: email: eve@corp-private.test\ncommit message:4: private-ip: 10.1.2.3'
  verdict "commit.cleanup=scissors reads the # lines above the cut, and nothing after it" $?
  git -C "$w" config --unset commit.cleanup
  printf 'subject\n\n# kept eve@corp-private.test\n; dropped dave@corp-private.test\n; ------------------------ >8 ------------------------\n; x\nafter carol@corp-private.test\n' > "$t/msg-cc"
  git -C "$w" config core.commentChar ';'
  out=$(cd "$w" && bash "$SELF" --message "$t/msg-cc" 2>/dev/null)
  exactly 'commit message:3: email: eve@corp-private.test'
  verdict "core.commentChar decides which lines git drops and which cut line it stops at" $?
  git -C "$w" config core.commentChar auto
  out=$(cd "$w" && bash "$SELF" --message "$t/msg-cc" 2>/dev/null)
  exactly $'commit message:3: email: eve@corp-private.test\ncommit message:4: email: dave@corp-private.test\ncommit message:7: email: carol@corp-private.test'
  verdict "…and auto, which a hook cannot resolve, reads the message whole" $?
  git -C "$w" config core.commentChar ''
  out=$(cd "$w" && bash "$SELF" --message "$t/msg-cc" 2>/dev/null)
  exactly $'commit message:4: email: dave@corp-private.test\ncommit message:7: email: carol@corp-private.test'
  verdict "…and an empty one, which git itself refuses, reads as # rather than as a comment character every line starts with" $?
  git -C "$w" config core.commentChar auto
  printf 'subject\n\nby 123+a@users.noreply.github.com\nleak dave@corp-private.test\n' > "$t/msg-pub"
  out=$(cd "$w" && bash "$SELF" --message "$t/msg-pub" 2>/dev/null)
  exactly 'commit message:4: email: dave@corp-private.test'
  verdict "a line whose only address identifies nobody ends nothing: the rule reads the lines after it" $?
  printf 'subject\n\nauto-deploy by dave@corp-private.test\n# note carol@corp-private.test\n' > "$t/msg-auto"
  out=$(cd "$w" && bash "$SELF" --message "$t/msg-auto" 2>/dev/null)
  exactly $'commit message:3: email: dave@corp-private.test\ncommit message:4: email: carol@corp-private.test'
  verdict "…auto being a word git resolves and no comment character of its own: a line starting with it is read like any other" $?
  git -C "$w" config core.commentChar ';'
  out=$(cd "$t/none" && bash "$w/$SELF" --message "$t/msg-cc" 2>/dev/null)
  exactly 'commit message:3: email: eve@corp-private.test'
  verdict "…and the comment character is the scanned repository's, wherever the scan runs from" $?
  git -C "$w" config core.commentChar '#'
  git -C "$w" config core.commentString ';'
  out=$(cd "$w" && bash "$SELF" --message "$t/msg-cc" 2>/dev/null)
  if git help -c 2>/dev/null | command grep -xc core.commentString >/dev/null; then  # -c reads to EOF: no early-exit SIGPIPE
    exactly 'commit message:3: email: eve@corp-private.test'
  else
    exactly $'commit message:4: email: dave@corp-private.test\ncommit message:7: email: carol@corp-private.test'
  fi
  verdict "…and core.commentString comes first only where git reads it (2.45 and later), an older git being told by core.commentChar alone" $?
  mkdir -p "$t/fakegit"                                    # a git that reports another version
  printf '#!/bin/sh\n[ "$1" = --version ] && { echo "git version $FAKE_GIT_VERSION"; exit 0; }\nexec %s "$@"\n' \
    "$(command -v git)" > "$t/fakegit/git" && chmod 755 "$t/fakegit/git"
  for v in 2.45.0 3.0.0; do
    out=$(cd "$w" && PATH="$t/fakegit:$PATH" FAKE_GIT_VERSION=$v bash "$SELF" --message "$t/msg-cc" 2>/dev/null)
    exactly 'commit message:3: email: eve@corp-private.test'
    verdict "…so on a git that reports $v its value is the comment character" $?
  done
  for v in 2.44.9 2.GIT 'a.b.c' ''; do
    out=$(cd "$w" && PATH="$t/fakegit:$PATH" FAKE_GIT_VERSION=$v bash "$SELF" --message "$t/msg-cc" 2>/dev/null)
    exactly $'commit message:4: email: dave@corp-private.test\ncommit message:7: email: carol@corp-private.test'
    verdict "…and on one reporting '$v' core.commentChar is, core.commentString being a key it does not read" $?
  done
  git -C "$w" config --unset core.commentChar; git -C "$w" config --unset core.commentString
  chmod 000 "$t/msg"
  if [ -r "$t/msg" ]; then
    echo "ok   (an unreadable message: not exercisable as root)"
  else
    out=$(cd "$w" && bash "$SELF" --message "$t/msg" 2>&1); rc=$?
    [ "$rc" -eq 2 ]; verdict "an unreadable message refuses (rc 2)" $?
  fi
  chmod 600 "$t/msg"
  out=$(cd "$w" && bash "$SELF" --message "$t/nope" 2>&1); rc=$?
  [ "$rc" -eq 2 ] && has 'needs a readable file'; verdict "…and so does a missing one" $?
  out=$(cd "$w" && bash "$SELF" --message "$t" 2>&1); rc=$?
  [ "$rc" -eq 2 ] && has 'needs a readable file'; verdict "…and a directory" $?
  # --message-lines: the printer half refuses the same way (a printer is not
  # a scan, but a read fault is still a refusal, never a partial message)
  out=$(cd "$w" && bash "$SELF" --message-lines "$t/nope" 2>&1); rc=$?
  [ "$rc" -eq 2 ] && has 'needs a readable file'; verdict "--message-lines: a missing message refuses (rc 2)" $?
  out=$(cd "$w" && bash "$SELF" --message-lines "$t" 2>&1); rc=$?
  [ "$rc" -eq 2 ] && has 'needs a readable file'; verdict "…and a directory" $?
  # --staged, --commits, --tags and --push, each with a leak, each refusing
  # what it cannot read
  printf 'db at 10.2.2.4\n' > "$w/staged.txt"; git -C "$w" add staged.txt
  out=$(cd "$w" && bash "$SELF" --staged 2>/dev/null); rc=$?
  has 'staged.txt:1: private-ip: 10.2.2.4' && [ "$rc" -eq 1 ]; verdict "--staged reads the index and exits 1" $?
  out=$(cd "$t/none" && bash "./$SELF" --staged 2>&1); rc=$?
  [ "$rc" -eq 2 ] && has 'privacy_scan: not a git repository'; verdict "--staged outside a repository refuses (rc 2), and says so" $?
  git -C "$w" rm -q --cached staged.txt gone.txt; git -C "$w" update-index --force-remove mod-eve@corp-private.test
  git -C "$w" commit -q -m 'w by eve@corp-private.test'
  out=$(cd "$w" && bash "$SELF" --commits HEAD 2>/dev/null); rc=$?
  has 'message:1: email: eve@corp-private.test' && has 'tracked.txt:1: email: carol@corp-private.test' && [ "$rc" -eq 1 ]
  verdict "--commits reads what the named commits add and exits 1" $?
  out=$(cd "$w" && bash "$SELF" --commits no-such-rev 2>&1); rc=$?
  [ "$rc" -eq 2 ] && has '--commits: git rev-list no-such-rev failed'; verdict "…a revision it cannot list refuses (rc 2)" $?
  out=$(cd "$w" && bash "$SELF" --commits 2>&1); rc=$?
  [ "$rc" -eq 2 ] && has 'needs rev-list arguments'; verdict "…and so does no revision at all" $?
  out=$(cd "$w" && objs=stale bash "$SELF" --tags 2>/dev/null); rc=$?
  [ -z "$out" ] && [ "$rc" -eq 0 ]; verdict "--tags with no tag reads nothing and passes, whatever the environment holds" $?
  git -C "$w" tag -a -m 'rel by eve@corp-private.test' rel HEAD
  git -C "$w" tag plain HEAD
  out=$(cd "$w" && bash "$SELF" --tags 2>/dev/null); rc=$?
  exactly "$(printf 'tag %s message:1: email: eve@corp-private.test' "$(git -C "$w" rev-parse rel | cut -c1-12)")" && [ "$rc" -eq 1 ]
  verdict "--tags reads every tag in the repository and exits 1" $?
  out=$(cd "$w" && bash "$SELF" --tags plain rel 2>/dev/null); rc=$?
  exactly "$(printf 'tag %s message:1: email: eve@corp-private.test' "$(git -C "$w" rev-parse rel | cut -c1-12)")" && [ "$rc" -eq 1 ]
  verdict "--tags <name> reads the tag object the name holds, not the commit behind it" $?
  git -C "$w" update-ref refs/dup HEAD
  git -C "$w" tag -a -m 'dup by dave@corp-private.test' dup HEAD
  out=$(cd "$w" && bash "$SELF" --tags dup 2>/dev/null); rc=$?
  has 'message:1: email: dave@corp-private.test' && [ "$rc" -eq 1 ]
  verdict "…the tag by that name, even where a ref named refs/<name> would win" $?
  git -C "$w" tag -d dup > /dev/null; git -C "$w" update-ref -d refs/dup
  i=$(cd "$w/.git/refs/tags" && pwd -P)
  chmod 000 "$i"
  if [ -r "$i" ]; then
    echo "ok   (an unreadable refs directory: not exercisable as root)"
  else
    out=$(cd "$w" && bash "$SELF" --tags 2>&1); rc=$?
    [ "$rc" -eq 2 ] && has "cannot read $i"
    verdict "--tags refuses (rc 2) a refs directory it cannot read, which for-each-ref would pass over in silence" $?
  fi
  chmod 755 "$i"
  git -C "$w" pack-refs --all
  chmod 000 "$w/.git/packed-refs"
  if [ -r "$w/.git/packed-refs" ]; then
    echo "ok   (unreadable packed refs: not exercisable as root)"
  else
    out=$(cd "$w" && bash "$SELF" --tags 2>&1); rc=$?
    [ "$rc" -eq 2 ] && has 'git for-each-ref failed'; verdict "…and so does a ref listing that fails" $?
  fi
  chmod 644 "$w/.git/packed-refs"
  out=$(cd "$w" && bash "$SELF" --tags "$(git -C "$w" rev-parse rel)" 2>/dev/null); rc=$?
  exactly "$(printf 'tag %s message:1: email: eve@corp-private.test' "$(git -C "$w" rev-parse rel | cut -c1-12)")" && [ "$rc" -eq 1 ]
  verdict "--tags <object id> reads that object" $?
  out=$(cd "$w" && bash "$SELF" --tags no-such-tag 2>&1); rc=$?
  [ "$rc" -eq 2 ] && has "no such object 'no-such-tag'"; verdict "…an unknown name refuses (rc 2)" $?
  out=$(cd "$t/none" && bash "./$SELF" --tags 2>&1); rc=$?
  [ "$rc" -eq 2 ] && has 'privacy_scan: not a git repository'; verdict "…and so does a run outside a repository" $?
  out=$(cd "$w" && printf 'refs/heads/main %s refs/heads/main %s\n' "$(git -C "$w" rev-parse HEAD)" "$z" | bash "$SELF" --push origin 2>/dev/null); rc=$?
  has 'message:1: email: eve@corp-private.test' && [ "$rc" -eq 1 ]; verdict "--push reads pre-push's stdin and exits 1" $?
  out=$(cd "$w" && printf 'refs/heads/main %s refs/heads/main %s\n' 1234567890123456789012345678901234567890 "$z" | bash "$SELF" --push origin 2>&1); rc=$?
  [ "$rc" -eq 2 ]; verdict "…a pushed object it cannot read refuses (rc 2)" $?
  out=$(cd "$w" && bash "$SELF" --push < /dev/null 2>&1); rc=$?
  [ "$rc" -eq 2 ]; verdict "…and so does a run with no remote name" $?
  out=$(cd "$w" && bash "$SELF" --help 2>&1); rc=$?
  has 'usage:' && [ "$rc" -eq 0 ] && [ "$(head -1 <<< "$out")" = "$(sed -n '2s/^# //p' "$SCRIPT")" ] \
    && ! command grep -qx '#' <<< "$out" && ! has '#!'
  verdict "--help prints the header, unmarked, and exits 0" $?
  out=$(cd "$w" && bash "$SELF" -h 2>&1); rc=$?
  has 'usage:' && [ "$rc" -eq 0 ]; verdict "…and so does -h" $?
  out=$(cd "$w" && bash "$SELF" 2>&1); rc=$?
  has 'usage:' && [ "$rc" -eq 2 ]; verdict "no argument prints the usage and exits 2" $?
  out=$(cd "$w" && bash "$SELF" --bogus 2>&1); rc=$?
  [ "$rc" -eq 2 ]; verdict "an unknown option exits 2" $?
  # a scan without its temporary directory or file, interrupted, or clean
  out=$(TMPDIR=$t/no-such-dir bash "$w/$SELF" "$t/bad" 2>&1); rc=$?
  [ "$rc" -eq 2 ] && has 'no temporary directory'; verdict "a scan that cannot make its temporary directory refuses (rc 2), and says so" $?
  mkdir -p "$t/ro" && chmod 500 "$t/ro"
  if [ -w "$t/ro" ]; then
    echo "ok   (a scan that cannot write its temporary file: not exercisable as root)"
  else
    out=$(WORK=$t/ro; cd "$t" && files_to_lines bad | scan_lines 2>&1); rc=$?
    has 'nothing was scanned' && [ "$rc" -eq 2 ]; verdict "a scan that cannot write its temporary file refuses (rc 2), and says so" $?
  fi
  chmod 700 "$t/ro"
  : > "$t/ro-file"; chmod 400 "$t/ro-file"
  if [ -w "$t/ro-file" ]; then
    echo "ok   (a temporary file that cannot be written: not exercisable as root)"
  else
    out=$(mktemp() { printf '%s\n' "$t/ro-file"; }; cd "$t" && files_to_lines bad | scan_lines 2>&1); rc=$?
    has 'the temporary file could not be written' && [ "$rc" -eq 2 ]; verdict "…nor one whose temporary file cannot be written" $?
  fi
  : > "$t/rw"; : > "$t/rw.p"; chmod 400 "$t/rw.p"
  if [ -w "$t/rw.p" ]; then
    echo "ok   (a column file that cannot be written: not exercisable as root)"
  else
    out=$(mktemp() { printf '%s\n' "$t/rw"; }; cd "$t" && files_to_lines bad | scan_lines 2>&1); rc=$?
    has 'the temporary file could not be written' && [ "$rc" -eq 2 ]; verdict "…nor one whose rules' column file cannot be written" $?
  fi
  chmod 600 "$t/rw.p"
  out=$(private_objects() { rm -f "$1"; }; cd "$t" && files_to_lines bad | scan_lines 2>&1); rc=$?
  has 'went away mid-scan' && [ "$rc" -eq 2 ]; verdict "…nor one whose temporary file goes away mid-scan" $?
  out=$(private_objects() { return 3; }; cd "$t" && files_to_lines bad | scan_lines > /dev/null 2>&1)
  failed 'the private-repository lookup ended with status 3'; verdict "…nor one whose private-repository lookup fails" $?
  : > "$FAILED"
  mkdir -p "$t/shim"; printf '#!/bin/sh\ncase "$1" in -d) exec %s "$@" ;; esac\nexit 1\n' "$(command -v mktemp)" > "$t/shim/mktemp"; chmod +x "$t/shim/mktemp"
  out=$(PATH="$t/shim:$PATH" bash "$w/$SELF" "$t/bad" 2>&1); rc=$?
  [ "$rc" -eq 2 ] && has 'no temporary file'; verdict "…and the dispatcher refuses (rc 2) whatever reading lost its temporary file" $?
  has 'the controls could not run'
  verdict "…naming the CONTROLS among the reasons, because a run that could not control itself proved nothing about what it then read" $?
  seq 1 200000 > "$t/big"
  out=$(PATH="$t/shim:$PATH" bash "$w/$SELF" "$t/big" 2>&1); rc=$?
  [ "$rc" -eq 2 ] && has 'no temporary file' && ! has 'cannot read' && ! has 'a reading ended with status'
  verdict "…having read its reader to the end, so the reader ends cleanly" $?
  out=$(scan false; printf '%s' "$rc")
  [ "$out" = 2 ] && failed 'a reading ended with status 1 0'; verdict "a reader that fails on its own is a scan that could not run, and says how it ended" $?
  : > "$FAILED"
  mkdir -p "$t/tmpdir"
  TMPDIR=$t/tmpdir bash "$w/$SELF" "$t/bad" > /dev/null 2>&1; rc=$?
  out=$(ls -A "$t/tmpdir")
  [ "$rc" -eq 1 ] && [ -z "$out" ]; verdict "a scan exits 1 on findings and leaves nothing behind in the temporary directory" $?
  set -m
  sleep 30 | TMPDIR=$t/tmpdir bash "$w/$SELF" --push origin > /dev/null 2>&1 & k=$!
  set +m
  i=0; while [ -z "$(ls -A "$t/tmpdir")" ] && [ "$i" -lt 200 ]; do sleep 0.05; i=$((i + 1)); done
  kill -TERM -- "-$(ps -o pgid= -p "$k" | tr -d ' ')" 2>/dev/null; wait "$k"; rc=$?
  out=$(ls -A "$t/tmpdir")
  [ "$rc" -eq 130 ] && [ -z "$out" ] && [ "$i" -lt 200 ]; verdict "an interrupted scan exits 130 and leaves nothing behind" $?

  # -- the commit-msg hook, both halves, in the same modes (when this
  # checkout carries it): one message per rule, the error it must print.
  # The engine lives in privacy/, so the hooks sit one directory above it.
  hk="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../.githooks/commit-msg"
  if [ ! -f "$hk" ]; then
    echo "ok   (the commit-msg hook is not beside this copy: its arms were not run)"
  else
    lk="$t/hooked"; git init -q "$lk"; mkdir -p "$lk/privacy"; copy_engine "$lk/privacy"
    x72=$(printf 'x%.0s' $(seq 72)); x73=${x72}x
    body8=$(printf 'line %s\n' 1 2 3 4 5 6 7 8)
    hook() { # rc, error it prints ('' for none), description, env assignments ('' for none), message (printf format)
      local want=$1 needle=$2 d=$3 envs=$4 m=$5
      printf -- "$m" > "$t/hmsg"
      out=$(cd "$lk" && env $envs sh "$hk" "$t/hmsg" 2>&1); rc=$?
      [ "$rc" -eq "$want" ] && { [ -z "$needle" ] || has "$needle"; }; verdict "commit-msg: $d" $?
    }
    k=$(printf '\347\254\224%.0s' $(seq 72))
    hook 0 '' "72 characters of three bytes each are 72 characters" '' "$k\n"
    hook 1 'subject is 73 characters (max 72)' "…and 73 of them are too many" '' "${k}x\n"
    hook 0 '' "a line 2 of blanks is the blank line git keeps" '' 'subject\n   \nbody\n'
    hook 1 'empty subject' "a message of blank lines has no subject" '' '\n  \n\n'
    hook 0 '' "blank-LOOKING lines before it too (spaces, tabs — the trim runs before the edge drop)" '' '   \n\t\nsubject\n'
    hook 1 'line 2 must be blank' "a body with no blank line after the subject is refused" '' 'subject\nbody\n'
    hook 1 'body is 9 lines (max 8)' "a 9-line body does not" '' "subject\n\n$body8\nline 9\n"
    hook 0 '' "blank lines between subject and body are not body lines" '' "subject\n\n\n$body8\n"
    hook 0 '' "trailing blank and blank-looking lines are not body lines" '' "subject\n\n$body8\n\n   \n\n"
    hook 1 'body line 2 is 73 characters (max 72)' "a 73-character body line does not, named by its place" '' "subject\n\nok\n$x73\n"
    hook 0 '' "…and the FULL charset does the same: 72 + space, tab, CR, FF, VT — any member dropped reads as a refusal" '' "subject\n\n$x72 \t\r\x0c\x0b\n"
    for tr in 'Co-Authored-By: x' 'Signed-off-by: x' 'Some-Session: x' 'Generated-with: x' 'Generated with: x' \
              'X-Co-Authored-By-Bot: x' 'Git-Signed-off-by: x' 'co-authored-by: x' 'Claude-Foo-Bar: x'; do
      hook 1 'attribution trailer' "'${tr%%:*}' is an attribution trailer" '' "subject\n\nwhy\n$tr\n"
    done
    for tr in 'see Co-Authored-By: in the docs' 'Claude-: x' 'about Claude-Foo: x'; do
      hook 0 '' "'$tr' is no attribution trailer" '' "subject\n\nwhy\n$tr\n"
    done
    # the subject is checked too, with two deliberate omissions (see the
    # hook's own comment): conventional prefixes are not trailers.
    for tr in 'Co-Authored-By: x' 'Signed-off-by: x' 'Generated-with: x' 'Claude-Session: https://x'; do
      hook 1 'attribution trailer in subject' "'${tr%%:*}' in the subject is refused" '' "$tr\n\nbody\n"
    done
    hook 1 'attribution trailer in subject' "'Generated with: x' (the SPACE form) in the subject is refused" '' "Generated with: x\n\nbody\n"
    hook 1 'attribution trailer in subject' "a PREFIXED trailer in the subject is refused (the [a-z-]* prefix form does real work)" '' "X-Co-Authored-By-Bot: x\n\nbody\n"
    hook 0 '' "a subject merely naming a trailer word mid-line is no trailer (the anchor holds)" '' "document Co-Authored-By: in prose\n\nbody\n"
    for tr in 'session: fix the thing' 'claude-code: bump dep' 'Generated with Claude Code'; do
      hook 0 '' "'$tr' is a conventional subject, not a trailer (no colon, or a prefix form)" '' "$tr\n\nbody\n"
    done
    # The mode matrix (edited or whole, commit.cleanup, the cut line,
    # core.commentChar/commentString by git version) is the engine's, pinned
    # in full through --message above; the hook reads it through that same
    # engine, so one arm per family proves the wiring. The trim and the
    # line-2 rule are the hook's own and stay whole here.
    long="# a comment line longer than seventy-two characters, which git strips when it edits"
    hook 0 '' "an edited message's # lines are not body lines" '' "subject\n\n$long\n"
    hook 1 'body line 1 is' "…a message git keeps whole (-m, -F) is measured whole" 'GIT_EDITOR=:' "subject\n\n$long\n"
    git -C "$lk" config commit.cleanup verbatim
    hook 1 'line 2 must be blank' "…where a line 2 of blanks, kept verbatim, is not blank" '' 'subject\n   \nbody\n'
    git -C "$lk" config --unset commit.cleanup
    hook 0 '' "trailing whitespace trims under a whole-kept message too (-m, -F, cleanup unset)" 'GIT_EDITOR=:' "subject\n\n$x72   \n"
    git -C "$lk" config commit.cleanup verbatim
    hook 1 'body line 1 is' "…and verbatim keeps it: a 75-char body line is measured whole (the verbatim check holds)" 'GIT_EDITOR=:' "subject\n\n$x72   \n"
    git -C "$lk" config commit.cleanup scissors
    hook 1 'body line 1 is' "commit.cleanup=scissors keeps the # lines above the cut" '' "subject\n\n$long\n"
    git -C "$lk" config --unset commit.cleanup
    hook 0 '' "an edited message stops at its cut line" '' "subject\n\n# ------------------------ >8 ------------------------\n# x\n$body8\nline 9\n"
    git -C "$lk" config core.commentChar ';'
    hook 1 'body line 1 is' "core.commentChar: a # line is a body line then" '' "subject\n\n$long\n"
    git -C "$lk" config --unset core.commentChar
    hook 1 'email: dave@corp-private.test' "the message's private text refuses the commit" '' 'subject\n\nby dave@corp-private.test\n'
    hook 1 '' "a poisoned TMPDIR refuses the gate, never passes it (the scanner's own temp dir fails one call before the hook's mktemp can — the refusal observed is the scanner's, and the clean message pins it to TMPDIR)" 'TMPDIR=/nonexistent-dir' 'subject\n\nbody\n'
    mkdir -p "$t/kepttmp"
    hook 0 '' "a message passes with a temp directory of its own" "TMPDIR=$t/kepttmp" 'subject\n\nbody\n'
    [ -z "$(ls -A "$t/kepttmp")" ]; verdict "…and the kept tmpdir is empty after the run" $?
    out=$(cd "$t/none" && sh "$hk" "$t/hmsg" 2>&1); rc=$?
    [ "$rc" -eq 1 ]; verdict "commit-msg: a run outside a repository refuses" $?
    hd=$(dirname "$hk")
    printf 'db at 10.5.5.5\n' > "$lk/leak.txt"; git -C "$lk" add leak.txt
    out=$(cd "$lk" && sh "$hd/pre-commit" 2>&1); rc=$?
    [ "$rc" -eq 1 ] && has 'leak.txt:1: private-ip: 10.5.5.5'
    verdict "pre-commit, run as the file it is, refuses a staged leak" $?
    git -C "$lk" rm -q --cached leak.txt; rm -f "$lk/leak.txt"
    hc=$(GIT_AUTHOR_NAME=a GIT_AUTHOR_EMAIL=123+a@users.noreply.github.com \
         git -C "$lk" commit-tree "$(printf '' | st_tree "$lk")" -m 'push me by dave@corp-private.test')
    out=$(cd "$lk" && printf 'refs/heads/main %s refs/heads/main %s\n' "$hc" "$z" | sh "$hd/pre-push" origin 2>&1); rc=$?
    [ "$rc" -eq 1 ] && has "commit ${hc:0:8} message:1: email: dave@corp-private.test"
    verdict "…and pre-push, run as the file it is over its own stdin shape, refuses what a push would publish" $?
  fi

  # -- the controls, which every reading runs before it gives a verdict --
  # These break a COPY of this scanner and require it to refuse. Without them
  # the controls themselves are the one thing here with no arm: a control that
  # has stopped judging prints the same nothing as one that passes.
  cp "$(dirname "$SCRIPT")/privacy_scan_readers.sh" "$t/iso/"   # a copy sources its readers from beside it
  ctl_break() { # description, perl expression, expected reason
    local d=$1 e=$2 want=$3 o r
    cp "$SCRIPT" "$t/iso/ctl.sh"
    perl -0pi -e "$e" "$t/iso/ctl.sh"
    if cmp -s "$SCRIPT" "$t/iso/ctl.sh"; then
      out=''; verdict "BROKEN FIXTURE: $d did not change the copy" 1; return
    fi
    o=$(cd "$t/iso" && bash "$t/iso/ctl.sh" --all 2>&1); r=$?
    out=$o
    [ "$r" -eq 3 ] && command grep -q 'UNSOUND' <<< "$o" && command grep -q "$want" <<< "$o"
    verdict "$d" $?
  }
  ctl_break "a rule weakened so its planted line is missed gives NO verdict" \
    's/aws-key\tAKIA\[0-9A-Z\]\{16\}/aws-key\tAKIA[0-9A-Z]{20}/' 'a planted instance was NOT found'
  ctl_break "…a rule loosened so a near-miss is reported gives none either" \
    's/\/home\/\[A-Za-z0-9._-\]\{2,\}\//\/home\/[A-Za-z0-9._-]{1,}\//' 'a line that is not one was reported'
  ctl_break "…a rule added with no control is a control failure of its own" \
    's/private-ip\t\(\^\|\[\^0-9.\]\)/new-rule\tZZZZ[0-9]{4}\nprivate-ip\t(^|[^0-9.])/' 'a rule with no control'
  ctl_break "…and a rule deleted leaves a control naming nothing" \
    's/^email\t.*\n//m' 'a control for no rule'
  unset -f ctl_break
  rm -f "$t/iso/ctl.sh"

  # -- the CENSUS: a clean verdict names what it read ------------------
  # The controls drive the sink; the census is what makes a READER that went
  # blind visible in the verdict. Measured, the shape this closes: a copy with
  # `scan true` in a reader's place gave a clean rc 0 over a corpus holding a
  # leak, controls green, nothing printed. Three arms: the census prints and
  # holds to a corpus of known size; the two counts are TWO counts (a path
  # given twice is one place read twice, so the pair cannot be swapped for
  # one another); and a blinded reader's census reads zero over a corpus that
  # has content, which is the census noticing what the verdict cannot.
  census_repo="$t/cens"; cen_engine="$t/cens-engine"
  rm -rf "$census_repo" "$cen_engine"; mkdir -p "$census_repo" "$cen_engine"
  printf 'one ordinary line\n' > "$census_repo/only.txt"
  # the engine runs from BESIDE the corpus: what its own files hold crosses
  # the sink's mouth like any line (the local lists read it), so a copy
  # inside the corpus would be counted with it
  copy_engine "$cen_engine"
  git init -q "$census_repo" && git -C "$census_repo" add only.txt
  out=$(cd "$census_repo" && bash "$cen_engine/$SELF" --all 2>&1); rc=$?
  [ "$rc" -eq 0 ] && has 'read 2 place(s), 2 line(s)'
  verdict "a clean --all prints its census at the corpus's own size: the file's path and its one line are two places, two lines" $?
  out=$(cd "$census_repo" && bash "$cen_engine/$SELF" only.txt only.txt 2>&1); rc=$?
  [ "$rc" -eq 0 ] && has 'read 2 place(s), 4 line(s)'
  verdict "…and the two counts are two: a path given twice is read twice as lines but once as places — the pair cannot stand in for each other" $?
  perl -0pi -e 's/    scan all_lines ;;/    scan true ;;/' "$cen_engine/$SELF"   # keeps the case terminator; only the reader dies
  if cmp -s "$SCRIPT" "$cen_engine/$SELF"; then
    out=''; verdict "BROKEN FIXTURE: the blinded-reader copy did not change" 1
  else
    out=$(cd "$census_repo" && bash "$cen_engine/$SELF" --all 2>&1); rc=$?
    [ "$rc" -eq 0 ] && has 'read 0 place(s), 0 line(s)'
    verdict "…and a READER replaced by nothing gives a clean verdict whose census reads zero — the census sees what the verdict cannot, and says it" $?
  fi
  rm -rf "$census_repo" "$cen_engine"

  # -- the census's own finer points, one arm each ---------------------------
  cen2="$t/cen2"; cen_engine="$t/cen2-engine"
  rm -rf "$cen2" "$cen_engine"; mkdir -p "$cen2" "$cen_engine"
  copy_engine "$cen_engine"
  git init -q "$cen2"
  # …and an ALLOW-MARKED line is counted as read: the census states what
  # crossed the sink's mouth, and a marked line crossed it. A mutant that
  # skips marked lines before counting reads fewer and dies here — the shape
  # matters because an all-marked corpus under that mutant reads 0/0, the
  # blinded-reader signature, on a clean verdict.
  printf 'db at 10.5.5.5  privacy-scan: allow\nclean line\n' > "$cen2/two.txt"
  git -C "$cen2" add two.txt
  out=$(cd "$cen2" && bash "$cen_engine/$SELF" --all 2>&1); rc=$?
  [ "$rc" -eq 0 ] && has 'read 3 place(s), 3 line(s)'
  verdict "…and an allow-marked line counts as read: it crossed the sink, and the census says what crossed" $?
  # …and the census prints on the CLEAN verdict and nowhere else: a findings
  # verdict carries findings, and a census line there would read as a second
  # total. A mutant that prints both dies here.
  printf 'db at 10.5.5.5\nclean line\n' > "$cen2/two.txt"
  git -C "$cen2" add two.txt
  out=$(cd "$cen2" && bash "$cen_engine/$SELF" --all 2>&1); rc=$?
  [ "$rc" -eq 1 ] && ! has 'the census this clean verdict stands on'
  verdict "…and a FINDINGS verdict prints no census: the census speaks for the clean verdict alone" $?
  rm -rf "$cen2" "$cen_engine"

  # -- the engine alone, asked for its self-test, refuses and says why -----
  # A copy that ships the engine file alone and is asked for --self-test
  # must REFUSE (rc 2) with the reason, not run a self-test that cannot
  # exist — and not exit 1, which would read as findings. The two assertions
  # below pin the message, the exit code and the exit itself.
  lone="$t/lone"
  rm -rf "$lone"; mkdir -p "$lone"
  cp "$SCRIPT" "$lone/$SELF"
  out=$(cd "$lone" && bash "$SELF" --self-test 2>&1); rc=$?
  [ "$rc" -eq 2 ] && has 'needs privacy_scan_selftest.sh beside privacy_scan.sh'
  verdict "an engine copy without its self-test, asked for --self-test, refuses (rc 2) naming the missing file" $?
  rm -rf "$lone"

  # -- a path ARGUMENT is the NAME layer's when it is spelled exactly as a
  # companion's bare name or privacy/<name>, whatever file it is: the -ef
  # identity tests cannot say so (a same-named file is a DIFFERENT file), so
  # deleting the name case reads the decoy's built-in shape. One arm pins the
  # layer, and where it ends: any other spelling of the same file is any
  # file's.
  decoy="$t/decoy"; rm -rf "$decoy"; mkdir -p "$decoy/sub" "$decoy/privacy"
  copy_engine "$decoy"
  printf 'mail eve@corp-private.test\n' > "$decoy/sub/privacy_scan_readers.sh"
  printf 'mail eve@corp-private.test\n' > "$decoy/privacy/privacy_scan_selftest.sh"
  printf 'clean line\n' > "$decoy/sub/only.txt"
  out=$(cd "$decoy/sub" && bash ../privacy_scan.sh privacy_scan_readers.sh only.txt 2>&1); rc=$?
  [ "$rc" -eq 0 ] && ! has 'corp-private.test'
  verdict "a file given by a companion's bare name in the caller's own directory is the name layer's: its built-in shape gives no finding" $?
  out=$(cd "$decoy" && bash privacy_scan.sh privacy/privacy_scan_selftest.sh 2>&1); rc=$?
  [ "$rc" -eq 0 ] && ! has 'corp-private.test'
  verdict "…and so is a file given as privacy/<name>, whatever file it is" $?
  out=$(cd "$decoy" && bash privacy_scan.sh sub/privacy_scan_readers.sh ./privacy/privacy_scan_selftest.sh 2>/dev/null); rc=$?
  exactly "$(printf 'sub/privacy_scan_readers.sh:1: email: eve@corp-private.test\nprivacy/privacy_scan_selftest.sh:1: email: eve@corp-private.test')" && [ "$rc" -eq 1 ]
  verdict "…while the same files spelled any other way (sub/<name>, ./privacy/<name>) are read like any file" $?
  rm -rf "$decoy"
  rm -rf "$t"
  return $fails
}
