#!/usr/bin/env bash
# self-check.sh — the contract tools, driven against a synthetic repository
# and a synthetic topic. A rule is tested both ways: a case that keeps it
# passes, a case that breaks it is refused. Exit: 0 every case as expected · 1 not.
set -uo pipefail
export LC_ALL=C
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PC="$HERE/plan_check.sh"; AN="$HERE/anchor.sh"

T=$(mktemp -d "${TMPDIR:-/tmp}/contract-check.XXXXXX") || exit 1
T=$(cd "$T" && pwd -P)   # git reports physical paths; the cases compare against them
trap 'chmod -R u+rw "$T" 2>/dev/null; rm -rf "$T"' EXIT
# git reads nothing of this machine's: no user or system configuration
export HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=check GIT_AUTHOR_EMAIL=check@example.invalid
export GIT_COMMITTER_NAME=check GIT_COMMITTER_EMAIL=check@example.invalid
mkdir -p "$HOME"

. "$HERE/../tools/section.sh"
commit() { git -C "$1" commit -q -am "$2" && git -C "$1" rev-parse HEAD; }

# ---- the synthetic product repository, its review checkout, and another repository
P="$T/product"
git init -q "$P" && git -C "$P" checkout -q -b main
mkdir "$P/src"
printf '%s\n' '# product' 'A calculator.' > "$P/README.md"
printf '%s\n' '#!/bin/sh' '# calc' 'add() {' '  a=$1' '  b=$2' '  echo $((a + b))' '}' 'sub() {' '  echo $(($1 - $2))' '}' > "$P/src/calc.sh"
{ for i in 1 2 3 4 5 6 7 8 9 10; do echo "# $i"; done; echo 'mark() {'; echo '}'; } > "$P/src/twin.sh"
printf 'one() {\n  echo 1\n}\ntwo() {\n  echo 2\n}' > "$P/src/tail.sh"   # no final newline
printf '%s\n' 'odd() {' '}' > "$P/!odd.sh"   # a name git would read as a pattern
git -C "$P" add -A && git -C "$P" commit -q -m base
C0=$(git -C "$P" rev-parse HEAD)
git -C "$P" worktree add -q --detach "$T/review" "$C0"
printf '%s\n' 'More words.' >> "$P/README.md"; C_README=$(commit "$P" readme)
{ echo '#!/bin/sh'; echo '. ./lib.sh'; sed 1d "$P/src/calc.sh"; } > "$T/f" && cat "$T/f" > "$P/src/calc.sh"; C_SHIFT=$(commit "$P" include)
git -C "$P" checkout -q -b body
sed 's/echo \$((a + b))/echo $((a + b + 0))/' "$P/src/calc.sh" > "$T/f" && cat "$T/f" > "$P/src/calc.sh"
printf '%s\n' 'own() {' '}' > "$P/src/own.sh"; git -C "$P" mv src/tail.sh src/moved.sh; git -C "$P" add src/own.sh; C_BODY=$(commit "$P" body)
git -C "$P" worktree add -q --detach "$T/tip" "$C_BODY"   # a review checkout on that branch, as an amendment makes one
sed 's/+ 0))/+ 0 + 0))/' "$P/src/calc.sh" > "$T/f" && cat "$T/f" > "$P/src/calc.sh"; C_BODY2=$(commit "$P" "body again")
git -C "$P" checkout -q --orphan rewritten "$C0"   # a target rewritten: no commit of the old one is under it, and add() reads otherwise
sed 's/echo \$((a + b))/echo $((b + a))/' "$P/src/calc.sh" > "$T/f" && cat "$T/f" > "$P/src/calc.sh"; C_REWRITTEN=$(commit "$P" rewritten)
git -C "$P" checkout -q -b gone main && git -C "$P" rm -q src/calc.sh && git -C "$P" commit -q -m gone; C_GONE=$(git -C "$P" rev-parse HEAD)
git -C "$P" checkout -q -b twin main   # the same two lines again above and below the anchored ones
{ echo 'mark() {'; echo '}'; cat "$P/src/twin.sh"; echo 'mark() {'; echo '}'; } > "$T/f" && cat "$T/f" > "$P/src/twin.sh"; C_TWIN=$(commit "$P" twin)
git -C "$P" checkout -q -b tail main
printf '\nthree() {\n  echo 3\n}\n' >> "$P/src/tail.sh"; C_TAIL=$(commit "$P" tail)
git -C "$P" checkout -q -b odd main
printf '%s\n' 'odd() { :' '}' > "$P/!odd.sh"; printf '%s\n' 'Odd words.' >> "$P/README.md"; C_ODD=$(commit "$P" odd)
git -C "$P" checkout -q main
git init -q "$T/other" && printf 'x\n' > "$T/other/x" && git -C "$T/other" add -A && git -C "$T/other" commit -q -m x
printf 'y\n' >> "$T/other/x"; O1=$(commit "$T/other" y); git -C "$T/other" checkout -q --detach HEAD~1

# ---- the synthetic topic
G="$T/good"
mkdir -p "$G/plan/slices"
{
  echo "repo=$P"; echo "target=main"; echo "branch=topic-good"; echo "rules=README.md"
  echo "gate.slice.test=sh test.sh"; echo "gate.final.all=sh all.sh"
  echo "cap.commit_lines=500"; echo "commit.subject_regex=^[a-z]+: .+"
  for r in verifier meta red arch execution implementer reviewer; do
    echo "$r.backend=one"; echo "$r.model=m"; echo "$r.effort=high"
  done
  echo "slice.s2.implementer.model=big"
} > "$G/topic.kv"
printf '%s\n' '## Core need' 'Add must stay correct.' > "$G/plan/context.md"
printf '%s\n' '# Invariants' 'add is total.' > "$G/plan/invariants.md"
slice() { # <id> <after or ''> [<extra header line>...] -> a slice file on stdout
  local id=$1 after=$2 h; shift 2
  [ -z "$after" ] || echo "after: $after"
  for h in "$@"; do echo "$h"; done
  echo "commit: 40 teach add a third operand"; echo "commit: 15 lock it with a case"
  printf '%s\n' '' '## What' 'add takes a third operand.' '' '## Why' 'Callers pass three.' '' '## Self-check' 'case add3: asserts 1+2+3 is 6; red while add ignores the third.'
}
slice s1 "" > "$G/plan/slices/s1.md"; slice s2 s1 > "$G/plan/slices/s2.md"
printf '%s\n' s1 s2 > "$G/plan/order"

echo "anchor.sh pin"
run "$AN" pin "$G" product "$T/review";      expect "a pin records the checkout's commit" 0 "$C0"
run "$AN" pin "$G" product "$T/review";      expect "a second pin of the same name is refused" 2 "exists"
run "$AN" pin "$G" other "$T/other";         expect "a pin of another repository is recorded" 0
run "$AN" pin "$G" bad.name "$T/review";     expect "a pin name that is not an id is refused" 2 "a pin's name is"
run "$AN" pin "$G" sub "$T/review/src";      expect "a pin may be given a subdirectory of its checkout" 0
is "and records the checkout's root" "$(awk -F'\t' '$1 == "sub" { print $2 }' "$G/plan/pins")" "$T/review"
run "$AN" pin "$G" prod "$T/review";         expect "a name that begins another pin's is a name of its own" 0
grep -Ev "^(sub|prod)	" "$G/plan/pins" > "$T/f" && cat "$T/f" > "$G/plan/pins"
echo "edited" >> "$T/review/README.md"
run "$AN" pin "$G" dirty "$T/review";        expect "a pin of a checkout with modified tracked files is refused" 2 "modified tracked files"
git -C "$T/review" checkout -q -- README.md

echo "anchor.sh add"
run "$AN" add "$G" product src/calc.sh 3 7 add;    expect "an anchor is registered and shows its first and last line" 0 "a1 =" "first: add() {" "last:  }"
run "$AN" add "$G" product src/calc.sh 3 7 mul;    expect "a name that is not in the region is refused" 2 "does not occur"
run "$AN" add "$G" product src/calc.sh 9 40 sub;   expect "a region past the end of the file is refused" 2 "has 10 lines"
run "$AN" add "$G" product src/none.sh 1 2 x;      expect "a file absent at the pin is refused" 2 "is not a file"
run "$AN" add "$G" product src 1 1 calc;           expect "a directory is refused" 2 "is not a file"
run "$AN" add "$G" product src/calc.sh 7 3 add;    expect "a region that ends before it starts is refused" 2 "start <= end"
run "$AN" add "$G" product src/calc.sh x 7 add;    expect "a line number that is no number is refused" 2 "start <= end"
run "$AN" add "$G" product src/calc.sh 3 7 "a b";  expect "a name of two words is refused" 2 "one word"
run "$AN" add "$G" other x 1 1 x;                  expect "an anchor outside the product repository is refused" 2 "only there"
run "$AN" add "$G" nopin src/calc.sh 3 7 add;      expect "an unknown pin is refused" 2 "no pin named"

echo "anchor.sh check"
run "$AN" check "$G" "$C0";       expect "the pin itself reads same" 0 "a1 same" "1 anchors · 1 same · 0 moved · 0 changed · 0 missing"
run "$AN" check "$G" "$C_SHIFT";  expect "a line added above the region reads moved and passes" 0 "3-7 -> 4-8" "1 anchors · 0 same · 1 moved · 0 changed · 0 missing"
run "$AN" check "$G" "$C_BODY";   expect "a changed body is refused with the file's diff" 1 "a1 changed" "+  echo \$((a + b + 0))" "1 anchors · 0 same · 0 moved · 1 changed · 0 missing"
run "$AN" check "$G" "$C_GONE";   expect "a deleted file reads missing" 1 "a1 missing" "1 anchors · 0 same · 0 moved · 0 changed · 1 missing"
run "$AN" check "$G" nosuchrev;   expect "an unknown commit is a fault, not a verdict" 2 "is not a commit"
run "$AN" add "$G" product src/twin.sh 11 12 mark; expect "a second anchor is registered" 0 "a2 ="
run "$AN" check "$G" "$C_TWIN";   expect "of three identical runs the one nearest the old position counts" 0 "a2 moved" "11-12 -> 13-14"
run "$AN" rm "$G" a2;             expect "the second anchor is removed" 0 "removed a2"
run "$AN" add "$G" product src/tail.sh 4 6 two;    expect "an anchor on the last lines of a file with no final newline" 0 "a2 ="
run "$AN" check "$G" "$C_TAIL";   expect "lines appended after an unterminated last line leave it same" 0 "a2 same"
run "$AN" rm "$G" a2;             expect "that anchor is removed" 0
run "$AN" add "$G" product '!odd.sh' 1 2 odd;      expect "an anchor on a file whose name git would read as a pattern" 0 "a2 ="
run "$AN" check "$G" "$C_ODD";    expect "reads changed" 1 "a2 changed" "+odd() { :"
is "and comes with the diff of that file alone" "$(printf '%s\n' "$OUT" | grep -c '^    diff --git')" 1
run "$AN" rm "$G" a2;             expect "that anchor is removed too" 0
run "$AN" rm "$G" a9;             expect "removing an unknown anchor is refused" 2 "no anchor a9"
# a topic branch from main (its start $C_SHIFT, its tip $C_BODY) with a pin of its own: a1 is a region on the
# target's side that the branch changed a line of, a2 that line, which the branch wrote
run "$AN" pin "$G" tip "$T/tip";                   expect "the name tip is the topic branch's pin's: with no plan handed back it is refused" 2 "handed the plan back"
printf 'base: nosuchrev\n' > "$G/plan.amend"
run "$AN" pin "$G" tip "$T/tip";                   expect "and recorded once one is" 0 "$C_BODY"
run "$AN" add "$G" tip src/calc.sh 7 7 echo;       expect "an anchor on it is refused while where the branch starts cannot be read" 2
printf 'base: %s\n' "$C_SHIFT" > "$G/plan.amend"
run "$AN" add "$G" tip src/calc.sh 9 11 sub;       expect "an anchor on it of lines the branch left as they were is refused: the target can still change them" 2 "on the target's side"
run "$AN" add "$G" tip src/calc.sh 4 8 add;        expect "and so is a region the branch wrote one line of, with the lines it did not" 2 "lines 4 5 6 8 of"
run "$AN" add "$G" tip src/moved.sh 1 2 one;       expect "and lines of a file the branch only renamed" 2 "lines 1 2 of"
run "$AN" add "$G" tip src/own.sh 1 2 own;         expect "one in a file only the branch has is registered" 0 "a2 ="
run "$AN" rm "$G" a2 > /dev/null
run "$AN" add "$G" tip src/calc.sh 7 7 echo;       expect "and so is the line the branch changed" 0 "a2 ="
run "$AN" check "$G" "$C_SHIFT" "$C_BODY";  expect "with the branch's tip, each anchor is read where its pin's line stands" 0 "a1 moved" "a2 same"
run "$AN" check "$G" "$C_SHIFT" "$C_BODY2"; expect "a region of the branch's pin that the branch changed since reads changed" 1 "a1 moved" "a2 changed" "+  echo \$((a + b + 0 + 0))" "2 anchors · 0 same · 1 moved · 1 changed · 0 missing"
run "$AN" check "$G" "$C_GONE" -;           expect "with - for the tip the branch's pins are left out, the others still read" 1 "a1 missing" "1 anchors · 0 same · 0 moved · 0 changed · 1 missing"
run "$AN" check "$G" "$C_SHIFT";            expect "with no tip every anchor is read against the one commit" 1 "a1 moved" "a2 changed"
run "$AN" check "$G" "$C_REWRITTEN" "$C_README"; expect "a target rewritten since: the other pins' anchors are still read against it, whatever the branch kept" 1 "a1 changed"
run "$AN" check "$G" "$C_REWRITTEN" -;      expect "and are not left out with the branch's" 1 "a1 changed" "1 anchors · 0 same · 0 moved · 1 changed · 0 missing"
run "$AN" check "$G" "$C_SHIFT" nosuchrev;  expect "an unknown tip is a fault, not a verdict" 2 "is not a commit"
run "$AN" check "$G" nosuchrev "$C_BODY";   expect "and so is an unknown commit beside a tip" 2 "is not a commit"
run "$AN" rm "$G" a2;             expect "the branch's anchor is removed" 0
grep -v "^tip	" "$G/plan/pins" > "$T/f" && cat "$T/f" > "$G/plan/pins"; rm "$G/plan.amend"

echo "plan_check.sh check: the good plan, then one broken rule at a time"
run "$PC" check "$G"; expect "the good plan holds" 0 "holds"
broken() { # <label> <expected text> <function that breaks the copy at $B>
  B="$T/case"; rm -rf "$B"; cp -R "$G" "$B"
  "$3"
  run "$PC" check "$B"; expect "$1" 1 "$2"
}
s1() { cat > "$B/plan/slices/s1.md"; }
b_order_extra()   { echo s9 >> "$B/plan/order"; }
b_order_short()   { echo s1 > "$B/plan/order"; }
b_order_twice()   { printf '%s\n' s1 s2 s1 > "$B/plan/order"; }
b_order_blank()   { printf '%s\n' s1 '' s2 > "$B/plan/order"; }
b_order_empty()   { : > "$B/plan/order"; rm "$B"/plan/slices/*.md; }
b_order_gone()    { rm "$B/plan/order"; }
b_after_late()    { printf '%s\n' s2 s1 > "$B/plan/order"; }
b_after_unknown() { slice s2 s7 > "$B/plan/slices/s2.md"; }
b_after_twice()   { slice s2 s1 "after: s1" > "$B/plan/slices/s2.md"; }
b_after_self()    { slice s1 s1 | s1; }
b_no_commit()     { grep -v '^commit: ' "$G/plan/slices/s1.md" | s1; }
b_bad_commit()    { sed 's/^commit: 40 /commit: many /' "$G/plan/slices/s1.md" | s1; }
b_no_section()    { sed '/^## Why$/,/^$/d' "$G/plan/slices/s1.md" | s1; }
b_empty_section() { sed 's/^Callers pass three\.$//' "$G/plan/slices/s1.md" | s1; }
b_risk()          { slice s1 "" "risk: medium" | s1; }
b_risk_twice()    { slice s1 "" "risk: high" "risk: high" | s1; }
b_risk_empty()    { slice s1 "" "risk:" | s1; }
b_header_key()    { slice s1 "" "owner: me" | s1; }
b_header_shape()  { slice s1 "" "just words" | s1; }
b_no_context()    { rm "$B/plan/context.md"; }
b_no_invariants() { rm "$B/plan/invariants.md"; }
b_anchor_pin()    { printf 'a9\tghost\tsrc/calc.sh\t3\t7\tadd\n' >> "$B/plan/anchors"; }
b_anchor_long()   { printf 'a9\tproduct\tsrc/calc.sh\t3\t70\tadd\n' >> "$B/plan/anchors"; }
b_anchor_file()   { printf 'a9\tproduct\tsrc/none.sh\t3\t7\tadd\n' >> "$B/plan/anchors"; }
b_anchor_dir()    { printf 'a9\tproduct\tsrc\t1\t1\tcalc\n' >> "$B/plan/anchors"; }
b_anchor_other()  { printf 'a9\tother\tsrc/calc.sh\t3\t7\tadd\n' >> "$B/plan/anchors"; }
b_anchor_order()  { printf 'a9\tproduct\tsrc/calc.sh\t7\t3\tadd\n' >> "$B/plan/anchors"; }
b_anchor_twice()  { printf 'a1\tproduct\tsrc/calc.sh\t8\t10\tsub\n' >> "$B/plan/anchors"; }
b_anchor_shape()  { echo 'a9 product src/calc.sh 3 7 add' >> "$B/plan/anchors"; }
b_anchor_empty()  { printf 'a9\tproduct\tsrc/calc.sh\t3\t7\t\n' >> "$B/plan/anchors"; }
b_no_pins()       { rm "$B/plan/pins"; }
b_pins_empty()    { : > "$B/plan/pins"; }
b_pins_shape()    { echo "extra $T/review $C0" >> "$B/plan/pins"; }
b_pins_name()     { printf 'p.2\t%s\t%s\n' "$T/review" "$C0" >> "$B/plan/pins"; }
b_pins_twice()    { printf 'product\t%s\t%s\n' "$T/review" "$C0" >> "$B/plan/pins"; }
b_pins_path()     { printf 'lost\t%s\t%s\n' "$T/nowhere" "$C0" >> "$B/plan/pins"; }
numeric()         { rm "$B"/plan/slices/*; slice 01 "" > "$B/plan/slices/01.md"; slice 02 "$1" > "$B/plan/slices/02.md"; printf '%s\n' 01 02 > "$B/plan/order"; }
b_num_after()     { numeric 1; }
b_num_stray()     { numeric 01; slice 1 "" > "$B/plan/slices/1.md"; }
broken "an id in order with no slice file"          "slices/s9.md does not exist"        b_order_extra
broken "a slice file missing from order"            "slices/s2.md is not listed"         b_order_short
broken "an id listed twice"                         "lists s1 more than once"            b_order_twice
broken "a blank line in order"                      "order line 2 is not a slice id"     b_order_blank
broken "an empty order"                             "order is empty"                     b_order_empty
broken "a plan with no order"                       "no order file"                      b_order_gone
broken "an after that comes later in order"         "does not come earlier"              b_after_late
broken "an after that names no slice"               "which is not in order"              b_after_unknown
broken "an after given twice"                       "after appears more than once"       b_after_twice
broken "an after that names its own slice"          "does not come earlier"              b_after_self
broken "a slice with no commit line"                "no commit line"                     b_no_commit
broken "a commit line with no line estimate"        "is not \"<lines> <summary>\""       b_bad_commit
broken "a missing required section"                 "no \"## Why\" section"              b_no_section
broken "an empty required section"                  "\"## Why\" section is empty"        b_empty_section
broken "a risk other than high"                     "the only value is high"             b_risk
broken "a risk given twice"                         "risk appears more than once"        b_risk_twice
broken "a risk with no value"                       "the only value is high"             b_risk_empty
broken "an unknown header key"                      "unknown header key: owner"          b_header_key
broken "a header line that is not key: value"       "is not \"key: value\": just words"  b_header_shape
broken "a plan with no context.md"                  "context.md is missing"              b_no_context
broken "a plan with no invariants.md"               "invariants.md is missing"           b_no_invariants
broken "an anchor on a pin that does not exist"     "no pin named ghost"                 b_anchor_pin
broken "an anchor past the end of its file"         "the region ends at 70"              b_anchor_long
broken "an anchor on a file the pin does not have"  "src/none.sh is not a file"          b_anchor_file
broken "an anchor on a directory"                   "src is not a file"                  b_anchor_dir
broken "an anchor on a file only another pin has"   "is not a file at pin other"         b_anchor_other
broken "an anchor that ends before it starts"       "start <= end"                       b_anchor_order
broken "an anchor id given twice"                   "an id appears twice: a1"            b_anchor_twice
broken "an anchors line that is not TAB-separated"  "anchors line 2 is not"              b_anchor_shape
broken "an anchors line with an empty field"        "anchors line 2 is not"              b_anchor_empty
broken "a plan with no pins"                        "no pins file"                       b_no_pins
broken "an empty pins"                              "pins is empty"                      b_pins_empty
broken "a pins line that is not TAB-separated"      "pins line 3 is not"                 b_pins_shape
broken "a pin name that is not an id"               "pin p.2: a pin's name is"           b_pins_name
broken "a pin name given twice"                     "a name appears twice: product"      b_pins_twice
broken "a pin whose path is no checkout"            "is not a git checkout"              b_pins_path
broken "an after that equals an id only as a number" "after names 1, which is not in order" b_num_after
broken "a slice file that equals a listed id only as a number" "slices/1.md is not listed" b_num_stray
B="$T/case"; rm -rf "$B"; cp -R "$G" "$B"; numeric 01
run "$PC" check "$B";        expect "ids made of digits hold when they match as text" 0
printf '%s\n' 'after: s9' 'risk: low' >> "$B/plan/slices/02.md"
run "$PC" check "$B";        expect "a slice's header ends at its first blank line: what reads like a header below it is text" 0
run "$PC" check "$T/absent"; expect "a topic that does not exist is a fault" 2 "no such topic directory"
[ "$(printf '%s\n' "$OUT" | wc -l)" -eq 1 ] && ok "and says so once" || no "and says so once"
b_anchor_empty; run "$AN" check "$B" "$C0"; expect "anchor.sh does not read a table with a line that is not a row" 2 "not a row"
B="$T/case"; rm -rf "$B"; cp -R "$G" "$B"; printf '%s' "$(cat "$G/plan/anchors")" > "$B/plan/anchors"
run "$AN" check "$B" "$C_BODY"; expect "a last row left without its newline is still compared" 1 "a1 changed"
run "$AN" add "$B" product src/calc.sh 8 10 sub; expect "and a row added after it" 0 "a2 ="
run "$PC" check "$B"; expect "starts on a line of its own" 0
if [ "$(id -u)" -ne 0 ]; then
  chmod 444 "$B/plan/pins" "$B/plan/anchors"
  run "$AN" pin "$B" late "$T/review";             expect "a pin that cannot be written is a fault, not a success" 2 "cannot write"
  run "$AN" add "$B" product src/calc.sh 8 10 sub; expect "and so is an anchor that cannot be written" 2 "cannot write"
  chmod 644 "$B/plan/pins" "$B/plan/anchors"
  chmod 000 "$B/plan/anchors"
  run "$PC" check "$B";           expect "a table that cannot be read is no structure that holds" 1
  run "$AN" check "$B" "$C_BODY"; expect "nor a plan with no anchor to compare" 2
  chmod 644 "$B/plan/anchors"
fi

echo "plan_check.sh check: the pin's checkout"
: > "$T/review/untracked.out"
run "$PC" check "$G"; expect "an untracked file in the review checkout does not break the pin" 0
rm "$T/review/untracked.out"
echo "edited" >> "$T/review/README.md"
run "$PC" check "$G"; expect "a modified tracked file breaks the pin" 1 "modified tracked files"
run "$AN" repin "$G" product "$C_SHIFT"; expect "a repin of a checkout with modified tracked files is refused" 2 "modified tracked files"
git -C "$T/review" checkout -q -- README.md
git -C "$T/review" checkout -q --detach "$C_README"
run "$PC" check "$G"; expect "a checkout moved off the pinned commit breaks the pin" 1 "not at the pinned"
git -C "$T/review" checkout -q --detach "$C0"

echo "plan_check.sh hash and converged"
mkdir -p "$T/hp/plan/slices" "$T/crlf-home"
printf 'alpha\n' > "$T/hp/plan/a.md"; printf 'beta\r\n' > "$T/hp/plan/slices/b.md"
printf '[core]\n\tautocrlf = true\n' > "$T/crlf-home/.gitconfig"
# the expected value was computed outside git: sha1 of "blob <length>\0<content>", per file and then over the listing
HOME="$T/crlf-home" run "$PC" hash "$T/hp"; expect "the hash is PLAN.md's, whatever line-ending conversion git is set to" 0 c6a405c03d252c1395eab470cf1bc6b79a5ef03f
run "$PC" hash "$G"; H1=$OUT; expect "the hash prints" 0
run "$PC" converged "$G"; expect "no plan.converged reads as not converged" 1 "has not converged"
printf 'hash: %s\ntime: 1\nsigned: d1\n' "$H1" > "$G/plan.converged"
run "$PC" converged "$G"; expect "the signed plan reads as converged" 0 "is the one that converged"
echo "One more sentence." >> "$G/plan/slices/s2.md"
run "$PC" converged "$G"; expect "a plan edited after convergence is refused" 1 "changed after it converged"
if [ "$(id -u)" -ne 0 ]; then
  chmod 000 "$G/plan/context.md"
  run "$PC" hash "$G"; expect "a plan with an unreadable file has no hash" 2 "cannot be read"
  chmod 644 "$G/plan/context.md"
  mkdir "$G/plan/shut"; echo x > "$G/plan/shut/x.md"; chmod 000 "$G/plan/shut"
  run "$PC" hash "$G"; expect "nor has one with a directory that cannot be listed" 2 "cannot be read"
  chmod 755 "$G/plan/shut"; rm -r "$G/plan/shut"
fi

echo "anchor.sh repin"
run "$AN" repin "$G" product "$C_BODY";  expect "a repin over a changed anchor is refused" 2 "stays where it is"
is "the refused repin left the checkout on the old pin" "$(git -C "$T/review" rev-parse HEAD)" "$C0"
cp "$G/plan/anchors" "$T/anchors.before"
run "$AN" repin "$G" other "$O1";        expect "a repin of a pin that has no anchors moves that pin" 0 "pin other = $O1"
run cmp "$G/plan/anchors" "$T/anchors.before"; expect "and leaves the other pins' anchors as they were" 0
is "and moved its checkout" "$(git -C "$T/other" rev-parse HEAD)" "$O1"
run "$AN" repin "$G" product "$C_SHIFT"; expect "a repin over a moved anchor moves the pin" 0 "pin product = $C_SHIFT"
is "the repin moved the review checkout" "$(git -C "$T/review" rev-parse HEAD)" "$C_SHIFT"
is "the repin rewrote the anchor's lines" "$(cut -f4,5 "$G/plan/anchors")" "4"$'\t'"8"
is "the repin left the other pin's row alone" "$(grep -c "^other	$T/other	$O1\$" "$G/plan/pins")" 1
run "$AN" check "$G" "$C_SHIFT";         expect "after the repin the new pin reads same" 0 "a1 same"
run "$PC" check "$G";                    expect "after the repin the plan's structure holds" 0
run "$AN" rm "$G" a1;                    expect "the last anchor is removed" 0 "removed a1"
run "$AN" check "$G" "$C_BODY";          expect "with no anchor left every commit passes" 0 "0 anchors"

echo "plan_check.sh topic"
run "$PC" topic "$G" planning; expect "a valid topic.kv holds for planning" 0
run "$PC" topic "$G" delivery; expect "a valid topic.kv holds for delivery" 0
kv_case() { # <label> <stage> <rc> <expected text> <sed program over the good topic.kv, or ''> [<line to append>]
  B="$T/case"; rm -rf "$B"; cp -R "$G" "$B"
  sed "$5" "$G/topic.kv" > "$B/topic.kv"
  [ $# -lt 6 ] || echo "$6" >> "$B/topic.kv"
  run "$PC" topic "$B" "$2"; expect "$1" "$3" "$4"
}
kv_case "an unknown key"                         delivery 1 "unknown key: colour"            '' 'colour=blue'
kv_case "a key set twice"                        delivery 1 "target appears twice"           '' 'target=main'
kv_case "a line that is not key=value"           delivery 1 "is not key=value"               '' 'just words'
kv_case "no repo"                                planning 1 "repo is not set"                '/^repo=/d'
kv_case "no target"                              planning 1 "target is not set"              '/^target=/d'
kv_case "a repo that is no repository"           planning 1 "not the absolute path of a git" 's|^repo=.*|repo=/nonexistent|'
kv_case "a repo given as a relative path"        planning 1 "not the absolute path of a git" 's|^repo=.*|repo=.|'
kv_case "a target that is no branch"             planning 1 "target is not a branch"         's/^target=.*/target=nope/'
kv_case "delivery without a topic branch"        delivery 1 "branch is not set"              '/^branch=/d'
kv_case "planning without a topic branch"        planning 0 "holds"                          '/^branch=/d'
kv_case "a topic branch that is the target"      delivery 1 "branch is the target branch"    's/^branch=.*/branch=main/'
kv_case "a rules file the target does not have"  delivery 1 "rules file does not exist"      's/^rules=.*/rules=RULES.md/'
kv_case "a rules path that is a directory"       delivery 1 "rules file does not exist"      's/^rules=.*/rules=src/'
kv_case "an absolute rules file that is absent"  delivery 1 "rules file does not exist"      "s|^rules=.*|rules=$T/no-rules.md|"
kv_case "an absolute rules file that exists"     delivery 0 "holds"                          "s|^rules=.*|rules=$P/README.md|"
kv_case "a role with no model"                   delivery 1 "reviewer.model is not set"      '/^reviewer.model=/d'
for r in verifier meta red arch execution; do
  kv_case "planning without the role $r"         planning 1 "$r.backend is not set"          "/^$r\\./d"
done
for r in implementer reviewer; do
  kv_case "delivery without the role $r"         delivery 1 "$r.backend is not set"          "/^$r\\./d"
done
kv_case "a role delivery does not need, absent"  delivery 0 "holds"                          '/^meta\./d'
kv_case "an optional role declared in part"      delivery 1 "meta.model is not set"          '/^meta\./d' 'meta.backend=one'
kv_case "a key for a role that does not exist"   delivery 1 "unknown key: pilot.model"       '' 'pilot.model=m'
for k in cap.commit_lines slice.max_commits slice.max_diff_lines slice.max_files; do
  kv_case "a $k that is not a number"            delivery 1 "$k is not a positive number"    "/^$k=/d" "$k=lots"
done
kv_case "a file cap that begins with no number"  delivery 1 "cap.file_lines does not begin"  '/^cap\.file_lines=/d' 'cap.file_lines=test files 900, others 600'
kv_case "a file cap with the project's words"    delivery 0 "holds"                          '' 'cap.file_lines=600; test files 900'
kv_case "an override for a slice the plan lacks" delivery 1 "names slice s9"                 's/^slice\.s2\./slice.s9./'
kv_case "an override for a slice the plan lacks holds in planning" planning 0 "holds"        's/^slice\.s2\./slice.s9./'
kv_case "an override for an unknown role"        delivery 1 "unknown key: slice.s2.pilot"    's/^slice\.s2\.implementer/slice.s2.pilot/'
kv_case "an override of a key roles do not have" delivery 1 "unknown key: slice.s2.implementer.speed" '' 'slice.s2.implementer.speed=9'
kv_case "an override with no value"              delivery 1 "slice.s2.implementer.model has no value" 's/^\(slice\.s2\.implementer\.model\)=.*/\1=/'
kv_case "an override for a role that does not work slice by slice" delivery 1 "unknown key: slice.s2.red.model" '' 'slice.s2.red.model=x'
kv_case "a gate name that is not an id"          delivery 1 "the gate name in gate.slice.a.b" '' 'gate.slice.a.b=true'
kv_case "a gate with no command"                 delivery 1 "gate.slice.lint has no command" '' 'gate.slice.lint='
kv_case "a subject pattern that is no regex"     delivery 1 "not a valid extended regular"   's/^commit.subject_regex=.*/commit.subject_regex=([a-z/'
kv_case "no gate declared is named, not refused" delivery 0 "no gate.final.* is declared"    '/^gate\./d'
B="$T/case"; rm -rf "$B"; cp -R "$G" "$B"; numeric 01
sed 's/^slice\.s2\./slice.2./' "$G/topic.kv" > "$B/topic.kv"
run "$PC" topic "$B" delivery; expect "an override that equals a slice id only as a number" 1 "names slice 2"
rm -rf "$T/bad.name"; cp -R "$G" "$T/bad.name"
run "$PC" topic "$T/bad.name" delivery; expect "a topic directory whose name is not an id" 1 "directory name is not"

echo "workflow.sh"
W="$T/wf"; mkdir -p "$W" "$T/tw" "$T/tx" "$W-tx"; cp -R "$HERE" "$W/contract"
git -C "$W" init -q; git -C "$W" add -A; git -C "$W" commit -q -m "a workflow"; W1=$(git -C "$W" rev-parse HEAD)
git -C "$W" worktree add -q --detach "$T/wf-other" HEAD
run bash "$T/wf-other/contract/workflow.sh" "$T/tw"; expect "the topic's checkout is made the first time" 0 "$W-tw"
is "beside the main checkout, whichever one ran it, detached at the commit of the one that did" \
  "$(git -C "$W-tw" rev-parse HEAD) $(git -C "$W-tw" symbolic-ref -q HEAD || echo detached)$([ -e "$T/wf-other-tw" ] && echo ' other')" "$W1 detached"
git -C "$W" commit -q --allow-empty -m "a later workflow"; W2=$(git -C "$W" rev-parse HEAD)
run bash "$W-tw/contract/workflow.sh" "$T/tw"; expect "run from it, it names itself" 0 "$W-tw"
run bash "$W/contract/workflow.sh" "$T/tw"; expect "run from a newer checkout without --adopt" 0 "$W-tw"
is "it stays where it was, and no second checkout is made" "$(git -C "$W-tw" rev-parse HEAD)$([ -e "$W-tw-tw" ] && echo ' second')" "$W1"
run bash "$W-tw/contract/workflow.sh" "$T/tw" --adopt; expect "it cannot adopt from itself" 2 "has no other version"
run bash "$W/contract/workflow.sh" "$T/tw" --adopt --check; expect "an untagged commit is refused by --adopt --check" 2 "no annotated release tag"
run bash "$W/contract/workflow.sh" "$T/tw" --adopt; expect "an untagged commit is refused by --adopt" 2 "no annotated release tag"
git -C "$W" tag v2 "$W2"
run bash "$W/contract/workflow.sh" "$T/tw" --adopt --check; expect "a lightweight release tag is refused" 2 "no annotated release tag"
git -C "$W" tag -d v2 > /dev/null
git -C "$W" tag -a v2 --cleanup=verbatim -m '   ' "$W2"
run bash "$W/contract/workflow.sh" "$T/tw" --adopt --check; expect "a blank release tag message is refused" 2 "tag message is empty"
git -C "$W" tag -d v2 > /dev/null
git -C "$W" tag -a v1.01 -m "Leading zero." "$W2"
run bash "$W/contract/workflow.sh" "$T/tw" --adopt --check; expect "a malformed dotted tag is refused" 2 "no annotated release tag"
git -C "$W" tag -d v1.01 > /dev/null
git -C "$W" tag -a v1.1 -m "Adopt from v1." "$W2"
run bash "$W/contract/workflow.sh" "$T/tw" --adopt --check; expect "a dotted release tag v1.1 is accepted" 0 "$W-tw"
git -C "$W" tag -d v1.1 > /dev/null
git -C "$W" tag -a v2 -m "Adopt from v1." "$W2"; git -C "$W" tag -a v3 -m "Duplicate." "$W2"
run bash "$W/contract/workflow.sh" "$T/tw" --adopt --check; expect "duplicate release tags on one commit are refused" 2 "more than one release tag"
git -C "$W" tag -d v3 > /dev/null
run bash "$W/contract/workflow.sh" "$T/tw" --adopt --check; expect "a check of the adoption" 0 "$W-tw"
is "changes nothing" "$(git -C "$W-tw" rev-parse HEAD)" "$W1"
touch "$W-tw/stray"; run bash "$W/contract/workflow.sh" "$T/tw" --adopt; expect "a checkout holding changes is not moved" 2 "holds changes"
rm "$W-tw/stray"
out=$(bash "$W/contract/workflow.sh" "$T/tw" --adopt 2>"$T/adopt.err"); rc=$?
is "adopted from the newer release prints only the checkout on stdout and release notes on stderr" \
  "$rc|$out|$(grep -c "adopted v2 (${W2:0:12}) from untagged ${W1:0:12}" "$T/adopt.err")|$(grep -c 'Adopt from v1\.' "$T/adopt.err")" "0|$W-tw|1|1"
is "it moves to that checkout's commit" "$(git -C "$W-tw" rev-parse HEAD)" "$W2"
run bash "$W/contract/workflow.sh" "$T/tx"; expect "a directory in its place that is not a checkout of the workflow" 2 "is not a checkout of this workflow"
run bash "$W/contract/workflow.sh" "$T/bad.name"; expect "a topic whose name is not an id" 2 "is not [A-Za-z0-9_-]+"

echo "lib.sh"
printf 'kk=3\nk=first \r\nk=second\n' > "$T/kv"
is "a key's value: of that key whole, the first, without what trails it" "$(. "$HERE/lib.sh"; kvf "$T/kv" k)" first
git -C "$W" worktree add -q --detach "$T/idx-bad" "$W1"
printf 'broken' > "$(git -C "$T/idx-bad" rev-parse --git-dir)/index"
is "git_clean fails closed when git status fails" "$(. "$HERE/lib.sh"; git_clean "$T/idx-bad" && echo clean || echo bad)" bad
git -C "$W" worktree remove --force "$T/idx-bad"

echo "summary: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
