#!/usr/bin/env bash
# report.sh <topic>: writes <topic>/report.html once the topic ends: its key numbers, as figures
# and as key=value data, and one timeline of planning, delivery and the times the owner was
# needed. Nothing updates it, no program reads it. --self-test: numbers worked out by hand.
set -uo pipefail
export LC_ALL=C

page() { # <topic> -> the page
  perl - "$1" <<'PERL'
use strict; use warnings; use POSIX 'strftime'; use File::Glob ':bsd_glob'; use Cwd 'abs_path';
my $T = shift; my (@bar, %n);   # a mark on the timeline: lane, from, to (undef: unfinished), class, what, phase
sub slurp { open(my $h, '<', shift) or return ''; local $/; <$h> }
sub kv { my ($v) = slurp($_[0]) =~ /^\Q$_[1]\E=(.*?)\s*$/m; $v }
sub rows { map { [split /\t/] } slurp(shift) =~ /^(.*)\n/mg }   # whole lines: one still being written is not read
sub f { my ($r, $k) = @_; for (@$r[5 .. $#$r]) { return $1 if /^\Q$k\E=(.*)/ } '' }
sub add { push @bar, [@_]; $bar[-1] }
my %lane = (verify => 0, review => 1, reread => 2, execution => 3);
for my $d (bsd_glob("$T/planning/sessions/*/dispatch.kv")) {
  (my $o = $d) =~ s/dispatch\.kv$/outcome.kv/; my ($t, $l) = (kv($d, 't'), $lane{kv($d, 'kind') // ''});
  add($l, $t, kv($o, 't'), '', $d =~ m{([^/]+)/dispatch}) if defined $t && defined $l;
}
add(8, (stat)[9], (stat)[9], '', 'brief ' . (m{([^/]+)$})[0]) for bsd_glob("$T/planning/briefs/*.md");   # a point
# a step's attempt: its session's first begin row to its end row that is not a hand-back, or, with none, to the first generation
# cut after its last row, where it was set aside; a park: to the next launch; the owner's park: to the row of his answer, and a
# plan_amend park he answered with a ruling is his, not planning's; an approval: to the first row that is not a launch. A redo
# or a plan_amend unpark begins a generation.
my @order = split ' ', slurp("$T/plan/order"); my %pos; @pos{@order} = 0 .. $#order;
my (%open, %done, %com, %sfirst, %sdat, $park, $last, $ask, $wait, $landed); my ($gen, $rn) = (1, 0);
for my $r (rows("$T/delivery/ledger.tsv")) {
  $rn++;
  my ($t, $k, $s) = @$r; my $why = f($r, 'reason');
  $sfirst{$s} = $rn if $k ne 'redo' && $s ne '-' && $s ne 'land' && !exists $sfirst{$s};
  ($wait->[2], $wait) = ($t, undef) if $wait && $k ne 'launch';
  ($park->[2], $park) = ($t, undef) if $park && $k eq 'launch';
  ($ask->[2], $ask) = ($t, undef) if $ask && $k =~ /^(ruling|unpark)$/;
  if ($k eq 'redo' || $k eq 'unpark' && $why eq 'plan_amend') { $gen++; $_->[6] //= $t for values %open }
  if ($k eq 'session') {
    my ($d, $o, $rv) = (f($r, 'dir'), f($r, 'outcome'), f($r, 'role') eq 'reviewer');
    $open{$d}[6] = undef if $open{$d};   # it went on past any cut before this row
    if ($o eq 'running') { $open{$d} //= add($rv ? 5 : 4, $t, undef, $rv ? 'review' : 'first', "$d " . f($r, 'op')) }
    elsif ($open{$d} && $o !~ /^(overloaded|operator|limit_unknown)$/) { $open{$d}[2] = $t; delete $open{$d} }
  }
  $park = $last = add(6, $t, undef, $why eq 'plan_amend' ? 'change' : 'other', "parked: $why") if $k eq 'park';
  if ($k eq 'ruling' && $last && $last->[3] eq 'change') { $last->[3] = 'other'; add(7, $last->[1], $t, 'owner', 'your ruling: a cause outside the topic') }
  $ask = add(7, $t, undef, 'owner', "your ruling: $why") if $k eq 'park' && $why =~ /^(blocked|review_findings|branch_moved|land_conflict|rebase_findings)$/;
  $wait = add(7, $t, undef, 'owner', 'your approval') if $k eq 'await_approval';
  $landed = $t if $k eq 'landed';
  if ($k eq 'slice_done') { $done{$s} = 1; $sdat{$s} = $rn }
  $com{$s}{f($r, 'commit')} = 1 if $k eq 'commit';   # a commit once: a restart in a later generation may write its row again
  if ($k eq 'redo') {
    my $cut = $sfirst{$s};
    for my $id (keys %done, keys %com) {
      if (defined $cut ? (($sdat{$id} // $sfirst{$id} // 0) >= $cut) : (defined $pos{$s} && defined $pos{$id} && $pos{$id} >= $pos{$s})) {
        delete $done{$id}; delete $com{$id}; delete $sdat{$id};
      }
    }
    delete $sfirst{$_} for grep { defined $cut && $sfirst{$_} >= $cut } keys %sfirst;
  }
  $n{f($r, 'round')}++, $n{f($r, 'round') . f($r, 'verdict')}++ if $k eq 'review';
}
$_->[2] = $_->[6] for grep { defined $_->[6] } values %open;   # set aside, never ended
my @P = in(0 .. 3); my @D = in(4, 5); my @K = in(6); my @O = in(7); my @H = grep { $_->[3] eq 'change' } @K;
# planning's work after a plan_amend park is the amendment that park opened (phase k; 0 the first plan)
for my $m (grep { $_->[0] <= 3 || $_->[0] == 8 } @bar) { $m->[5] = grep { $_->[1] <= $m->[1] } @H; $m->[3] = $m->[5] ? 'change' : 'first' }
my @G = grep { @$_ == 12 } rows("$T/delivery/gates.tsv");
sub sum { my ($s, $o) = (0, 0); defined $_->[2] ? ($s += $_->[2] - $_->[1]) : $o++ for @_; ($s, $o) }   # what ended, and how many did not
sub wall { my ($w, $e) = (0, 0); for (sort { $a->[1] <=> $b->[1] } grep { defined $_->[2] } @_) {   # the length of their union
    next if $_->[2] <= $e; $w += $_->[2] - ($_->[1] > $e ? $_->[1] : $e); $e = $_->[2] } $w }
sub in { my %l = map { $_ => 1 } @_; grep { $l{$_->[0]} } @bar }
sub of { my $k = shift; scalar grep { $_->[5] == $k } @_ }
my ($first) = sort { $a <=> $b } map { $_->[1] } @P; my $appr = grep { $_->[4] eq 'your approval' } @O;
my @num = (span => defined $landed && defined $first ? $landed - $first : 'open', 'planning.wall' => wall(@P), 'planning.sessions' => scalar @P,
  'planning.secs' => (sum(@P))[0], 'planning.open' => (sum(@P))[1], 'first.sessions' => of(0, @P), 'first.briefs' => of(0, in(8)), amendments => scalar @H,
  (map { ("amend.$_.sessions" => of($_, @P), "amend.$_.briefs" => of($_, in(8)), "amend.$_.park" => defined $H[$_ - 1][2] ? $H[$_ - 1][2] - $H[$_ - 1][1] : 'open') } 1 .. @H),
  'delivery.wall' => wall(@D), 'delivery.open' => (sum(@D))[1], 'delivery.slices' => scalar keys %done, 'delivery.commits' => scalar(map { keys %$_ } values %com),
  generations => $gen, 'implementer.secs' => (sum(in(4)))[0], 'reviewer.secs' => (sum(in(5)))[0],
  'reviews.first' => $n{1} // 0, 'reviews.first.blocking' => $n{'1findings'} // 0, 'reviews.second' => $n{2} // 0, 'reviews.second.pass' => $n{'2conforms'} // 0,
  'reviews.third' => $n{3} // 0, 'reviews.third.pass' => $n{'3conforms'} // 0,
  'gates.runs' => scalar @G, 'gates.secs' => eval { my $s = 0; $s += $_->[3] for @G; $s }, 'gates.red' => scalar(grep { $_->[2] ne '0' } @G),
  parks => scalar @K, 'parks.secs' => (sum(@K))[0], 'parks.open' => (sum(@K))[1], 'parks.plan' => scalar @H, 'parks.plan.secs' => (sum(@H))[0],
  'owner.parks' => @O - $appr, 'owner.approvals' => $appr, 'owner.secs' => (sum(@O))[0], 'owner.open' => (sum(@O))[1]);
my %v = @num;
sub hrs { $_[0] eq 'open' ? 'unfinished' : $_[0] < 3600 ? sprintf('%d min', $_[0] / 60 + .5) : sprintf('%.1f h', $_[0] / 3600) }
sub left { $_[0] ? ", $_[0] unfinished" : '' }
sub pct { $_[1] ? sprintf('%d%%', 100 * $_[0] / $_[1] + .5) : '–' }
my @fig = ([hrs($v{span}), defined $landed ? 'from the first planning session to landing' : 'unfinished: not landed'],
  [hrs($v{'planning.wall'}) . ' · ' . hrs($v{'delivery.wall'}), 'wall clock of planning and of delivery: while a session of theirs ran'],
  ["$v{'planning.sessions'} sessions", join '; ', 'planning, ' . hrs($v{'planning.secs'}) . left($v{'planning.open'}) . ": $v{'first.sessions'} sessions and $v{'first.briefs'} briefs to the first signature",
    map { "amendment $_: " . $v{"amend.$_.sessions"} . ' sessions, ' . $v{"amend.$_.briefs"} . ' briefs, delivery stopped ' . hrs($v{"amend.$_.park"}) } 1 .. @H],
  ["$v{'delivery.slices'} slices", "$v{'delivery.commits'} commits; sessions: implementer " . hrs($v{'implementer.secs'}) . ', reviewer ' . hrs($v{'reviewer.secs'}) . left($v{'delivery.open'}) . "; $v{generations} generations"],
  [pct(@v{qw(reviews.first.blocking reviews.first)}) . ' → ' . pct(@v{qw(reviews.second.pass reviews.second)}) . ($v{'reviews.third'} ? ' → ' . pct(@v{qw(reviews.third.pass reviews.third)}) : ''),
    "first reviews that blocked ($v{'reviews.first.blocking'}/$v{'reviews.first'}); passed on round 2 ($v{'reviews.second.pass'}/$v{'reviews.second'})" . ($v{'reviews.third'} ? "; on round 3 ($v{'reviews.third.pass'}/$v{'reviews.third'})" : '')],
  ["$v{'gates.runs'} gate runs", hrs($v{'gates.secs'}) . " in all, $v{'gates.red'} red"],
  ["$v{parks} parks · " . hrs($v{'parks.secs'}), "handed back to planning: $v{'parks.plan'}, " . hrs($v{'parks.plan.secs'}) . left($v{'parks.open'}) . '; waiting on you: '
    . hrs($v{'owner.secs'}) . left($v{'owner.open'}) . ", rulings $v{'owner.parks'}, approvals $v{'owner.approvals'}"]);
die "report.sh: $T holds no planning session and no ledger row\n" unless grep { $_->[0] != 8 } @bar;   # briefs alone are not
my ($a0, $a1) = (sort { $a <=> $b } grep { defined } map { @$_[1, 2] } @bar)[0, -1];
my ($W, $X0, $span) = (960, 130, ($a1 - $a0) || 1);
sub px { sprintf '%.1f', $X0 + ($W - $X0 - 12) * ($_[0] - $a0) / $span }
sub py { 30 + 22 * ($_[0] + ($_[0] >= 4) + ($_[0] >= 7)) }   # a lane's top: three bands, a gap before each
my ($ht, $svg, @name) = (py(9) + 30, '', 'verify', 'review', 're-read', 'execution read', 'implement, fix', 'review', 'parks', 'rulings, approvals', 'briefs');
$svg .= sprintf '<line class="grid" x1="%s" x2="%1$s" y1="24" y2="%s"/><text x="%1$s" y="%s" text-anchor="middle">%s</text>',
  px($_), py(9) - 4, $ht - 8, strftime('%m-%d %H:%M', localtime $_) for map { $a0 + $_ * $span / 6 } 1 .. 5;
$svg .= sprintf '<text class="band" x="0" y="%s">%s</text>', py($_->[0]) - 6, $_->[1] for [0, 'Planning'], [4, 'Delivery'], [7, 'You'];
$svg .= sprintf '<text x="%s" y="%s" text-anchor="end">%s</text>', $X0 - 10, py($_) + 15, $name[$_] for 0 .. 8;
for (@bar) {
  my ($l, $t0, $t1, $c, $what) = @$_; my $w = px($t1 // $a1) - px($t0);
  $svg .= sprintf '<rect class="%s" x="%s" y="%s" width="%.1f" height="14" rx="1"><title>%s, %s, %s</title></rect>', $c . (defined $t1 ? '' : ' open'),
    px($t0), py($l) + 4, $w < 2.5 ? 2.5 : $w, $what, strftime('%m-%d %H:%M', localtime $t0), defined $t1 ? hrs($t1 - $t0) : 'unfinished';
}
(my $topic = abs_path($T) // $T) =~ s{/*$}{}; $topic =~ s{.*/}{};
my $figs = join '', map { "<div><b>$_->[0]</b><span>$_->[1]</span></div>" } @fig;
my $data = join '', map { "$num[2 * $_]=$num[2 * $_ + 1]\n" } 0 .. $#num / 2;
my $dates = join ' to ', map { strftime('%Y-%m-%d', localtime $_) } $a0, $a1;
print <<HTML;
<!doctype html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>$topic: completion report</title>
<style>
:root{color-scheme:light dark;--bg:#f5f8fb;--ink:#13202d;--mute:#566577;--rule:#d6dee7;--first:#257de0;--change:#f47230;--review:#00b894;--other:#97a3b0}
\@media (prefers-color-scheme:dark){:root{--bg:#0c1a2b;--ink:#e6eef7;--mute:#a2b4c7;--rule:#23384f;--first:#338ced;--change:#e76624;--review:#00a888;--other:#5f7186}}
body{max-width:1180px;margin:0 auto;padding:clamp(24px,4vw,48px) max(16px,4vw);background:var(--bg);color:var(--ink);font:16px/1.6 system-ui,-apple-system,"Segoe UI",sans-serif}
h1{font-weight:300;font-size:clamp(30px,5vw,48px);line-height:1.1;margin:0 0 8px}
.figs{display:grid;grid-template-columns:repeat(auto-fit,minmax(16em,1fr));gap:16px 24px;margin:20px 0 24px;padding:18px 0;border-block:1px solid var(--rule)}
.figs b{display:block;font-size:clamp(22px,2.6vw,30px);font-weight:600;line-height:1.15}
.figs span,p,.key{display:block;font-size:13.5px;line-height:1.45;color:var(--mute);margin-top:4px}
.scroll{overflow-x:auto} svg{display:block;width:100%;min-width:840px;height:auto;font-size:13px}
text{fill:var(--mute)} .band{fill:var(--ink);font-weight:600} .grid{stroke:var(--rule)} rect{fill:currentColor;stroke:var(--bg)}
.open{fill:none;stroke:currentColor;stroke-dasharray:4 3;stroke-width:1.5} .first{color:var(--first)} .change{color:var(--change)} .review{color:var(--review)} .other{color:var(--other)} .owner{color:var(--ink)}
.key span{display:inline-block;margin:12px 20px 0 0} .key i{display:inline-block;width:14px;height:10px;margin-right:6px;border-radius:2px}
</style>
<h1>$topic</h1>
<p>Completion report, $dates, in this machine's time.</p>
<div class="figs">$figs</div>
<div class="scroll"><svg viewBox="0 0 $W $ht" role="img" aria-label="Timeline of planning sessions, delivery steps and parks, and the times you were needed">$svg</svg></div>
<div class="key"><span><i style="background:var(--first)"></i>the first plan; implementing</span><span><i style="background:var(--change)"></i>amendments; handed back to planning</span><span><i style="background:var(--review)"></i>reviews in delivery</span>
<span><i style="background:var(--other)"></i>other parks</span><span><i style="background:var(--ink)"></i>your rulings and approvals</span><span><i style="border:1.5px dashed"></i>unfinished: no end in the records, counted apart</span></div>
<script type="text/plain" id="numbers">
$data</script>
</html>
HTML
PERL
}

self_test() {
  local F B=1794996000 w a p fails=0 passed=0
  T=$(mktemp -d "${TMPDIR:-/tmp}/report.XXXXXX") || return 2
  trap 'rm -rf "$T"' EXIT
  at() { echo $((B + $1 * 60)); }   # minutes into the topic
  row() { local m=$1 k=$2 s=$3; shift 3; { printf '%s\t%s\t%s\tsha\tplan' "$(at "$m")" "$k" "$s"; printf '\t%s' "$@"; echo; } >> "$F/delivery/ledger.tsv"; }
  # topic <name> <slices>: a topic of that plan order, its records read one per line: p <session> <from> [<to>] · b <minute> <brief>
  # · g <minute> <rc> <secs> · s <from> <to> <slice> <session> <how> <outcome>: a step's begin and end rows · k <from> <to> <slice>
  # <reason> [<ruling>]: a park, then the next start's launch, ruling, unpark · else <minute> <kind> <slice> ...
  topic() {
    F=$T/$1; mkdir -p "$F/plan" "$F/planning/briefs" "$F/delivery"; tr ' ' '\n' <<< "$2" > "$F/plan/order"
    while read -r w a; do
      set -- $a
      case $w in
        p) mkdir -p "$F/planning/sessions/$1"; printf 'kind=%s\nt=%s\n' "${1%%-*}" "$(at "$2")" > "$F/planning/sessions/$1/dispatch.kv"
           [ -z "${3:-}" ] || printf 't=%s\n' "$(at "$3")" > "$F/planning/sessions/$1/outcome.kv" ;;
        b) : > "$F/planning/briefs/$2.md"; perl -e 'utime $ARGV[0], $ARGV[0], $ARGV[1]' "$(at "$1")" "$F/planning/briefs/$2.md" ;;
        g) printf '%s\tslice.test\t%s\t%s\tb\th\th\t1\t1\tco\tlog\tfp\n' "$(at "$1")" "$2" "$3" >> "$F/delivery/gates.tsv" ;;
        s) a=${4#*-}; row "$1" session "$3" "role=${a%-*}" "dir=$4" "how=$5" outcome=running; row "$2" session "$3" "role=${a%-*}" "dir=$4" "how=$5" "outcome=$6" ;;
        k) row "$1" park "$3" "reason=$4"; row "$2" launch -; [ -z "${5:-}" ] || row "$2" ruling "$3" "file=$5"; row "$2" unpark "$3" "reason=$4" ;;
        *) row "$w" "$@" ;;
      esac
    done
  }
  topic topic 'S1 S2' <<'EOF'
p verify-1 0 20
p review-meta-1 30 60
p review-red-1 30 60
b 50 1
70 launch -
s 71 80 S1 S1-implementer-1 start done
s 81 90 S1 S1-reviewer-1 start done
90 review S1 round=1 verdict=findings
100 review S1 round=2 verdict=findings
100 park S1 reason=review_findings
115 launch -
116 launch -
116 ruling S1 file=S1.1.md
116 unpark S1 reason=review_findings
116 review S1 round=3 verdict=conforms
116 commit S1 commit=c1
116 slice_done S1
s 120 130 S2 S2-implementer-1 start overloaded
k 130 140 S2 overloaded
s 140 145 S2 S2-implementer-1 wait operator
k 145 150 S2 operator
s 150 160 S2 S2-implementer-1 wait done
k 160 200 S2 plan_amend
p execution-1 170
p review-diff-1 170 190
b 195 2
210 review S2 round=1 verdict=conforms
211 commit S2 commit=c2
211 slice_done S2
212 await_approval -
300 launch -
300 redo S2
s 301 310 S2 S2-implementer-2 start failed
s 311 320 S2 S2-implementer-3 start done
330 review S2 round=1 verdict=findings
331 review S2 round=2 verdict=conforms
332 commit S2 commit=c3
332 slice_done S2
333 await_approval -
340 launch -
k 340 390 - plan_amend
p review-diff-2 345 355
b 360 3
391 await_approval -
400 launch -
401 landed -
g 80 1 20
g 334 0 150
EOF
  numbers() { page "$F" | sed -n '/id="numbers"/,/<\/script>/p' | sed '1d;$d'; }
  has() { local x out; out=$(numbers) || return 1; for x in $1; do grep -qxF "$x" <<< "$out" || { echo "       wanted $x, got $(grep "^${x%%=*}=" <<< "$out")"; return 1; }; done; }   # every one of these
  verdict() { if [ "$2" -eq 0 ]; then echo "  ok   $1"; passed=$((passed + 1)); else echo "  FAIL $1"; fails=$((fails + 1)); fi; }
  tr ' ' '\n' <<< "span=24060 planning.wall=4800 planning.sessions=6 planning.secs=6600 planning.open=1 first.sessions=3 first.briefs=1
    amendments=2 amend.1.sessions=2 amend.1.briefs=1 amend.1.park=2400 amend.2.sessions=1 amend.2.briefs=1 amend.2.park=3000
    delivery.wall=4560 delivery.open=0 delivery.slices=2 delivery.commits=2 generations=4 implementer.secs=4020 reviewer.secs=540
    reviews.first=3 reviews.first.blocking=2 reviews.second=2 reviews.second.pass=1 reviews.third=1 reviews.third.pass=1 gates.runs=2 gates.secs=170 gates.red=1
    parks=5 parks.secs=7200 parks.open=0 parks.plan=2 parks.plan.secs=5400 owner.parks=1 owner.approvals=3 owner.secs=7260 owner.open=0" | grep . > "$T/want"
  numbers | diff "$T/want" - | sed 's/^/       /'; verdict "a landed topic: every number as worked out by hand" "${PIPESTATUS[1]}"
  p=$(page "$F") && grep -qF '; on round 3 (1/1)' <<< "$p"; verdict "round-3 review figure appears when round 3 ran" $?
  grep -v $'\tlanded\t' "$F/delivery/ledger.tsv" > "$T/ledger" && mv "$T/ledger" "$F/delivery/ledger.tsv"
  has 'span=open owner.secs=6660 owner.open=1'; verdict "not landed: the span and the last approval are unfinished, not 0" $?
  p=$(cd "$F" && page .) && grep -qxF '<h1>topic</h1>' <<< "$p"; verdict "run from inside the topic as ., the page still bears its name" $?
  topic cut 'S1 S2' <<'EOF'
10 launch -
s 11 20 S9 S9-implementer-1 start overloaded
k 20 30 S9 overloaded
k 30 60 - plan_amend
s 61 70 S1 S1-implementer-1 start done
71 commit S1 commit=c1
k 72 80 - plan_amend
86 commit S1 commit=c1
86 slice_done S1
s 100 110 S2 S2-implementer-1 start limit_unknown
k 110 115 - plan_amend
s 116 118 S2 S2-implementer-1 wait limit_unknown
k 118 130 S2 limit_unknown
130 redo S2
s 131 140 S2 S2-implementer-2 start done
141 commit S2 commit=c2
141 slice_done S2
142 await_approval -
150 launch -
150 landed -
EOF
  has 'delivery.open=0 implementer.secs=5820 delivery.commits=2'
  verdict "a step set aside by an amendment that drops its slice, or by a redo, ends there, not at a cut it outlived; a commit written again after a cut counts once" $?
  topic dropped 'S1 S2a' <<'EOF'
10 launch -
s 11 20 S1 S1-implementer-1 start done
21 commit S1 commit=c1
21 slice_done S1
s 22 30 S2 S2-implementer-1 start done
31 commit S2 commit=c2
31 slice_done S2
32 redo S2
s 33 40 S2a S2a-implementer-1 start done
41 commit S2a commit=c3
41 slice_done S2a
42 await_approval -
50 launch -
50 landed -
EOF
  has 'delivery.slices=2 delivery.commits=2'
  verdict "a redone slice replaced in plan/order drops its earlier slice_done and commits without losing prior slices" $?
  topic reordered 'S1 S1b S2' <<'EOF'
10 launch -
s 11 20 S1 S1-implementer-1 start done
21 commit S1 commit=c1
21 slice_done S1
s 22 30 S2 S2-implementer-1 start done
31 commit S2 commit=c2
31 slice_done S2
32 redo S2
s 33 40 S1b S1b-implementer-1 start done
41 commit S1b commit=c3
41 slice_done S1b
s 42 50 S2 S2-implementer-2 start done
51 commit S2 commit=c4
52 redo S2
s 53 60 S2 S2-implementer-3 start done
61 commit S2 commit=c5
61 slice_done S2
62 await_approval -
70 launch -
70 landed -
EOF
  has 'delivery.slices=3 delivery.commits=3'
  verdict "a second redo after inserting a slice before it keeps the inserted slice and drops the unfinished retry commit" $?
  topic outside S1 <<'EOF'
10 launch -
s 11 20 S1 S1-implementer-1 start done
21 slice_done S1
22 final_gate - result=red
s 23 30 land land-implementer-1 start done
31 final_gate - result=repaired
32 final_gate - result=red
k 33 131 - plan_amend topic.1.md
132 final_gate - result=green
133 await_approval -
233 launch -
233 landed -
EOF
  has 'amendments=0 parks.plan=0 owner.parks=1 owner.secs=11880'
  verdict "a final gate red for a cause outside the topic, put right and ruled on: the owner's wait, not a hand-back to planning" $?
  mkdir -p "$T/briefs-only/planning/briefs" "$T/empty"; : > "$T/briefs-only/planning/briefs/1.md"
  for w in briefs-only empty; do
    bash "${BASH_SOURCE[0]}" "$T/$w" > /dev/null 2>&1; [ $? -eq 1 ] && [ ! -e "$T/$w/report.html" ]; verdict "$w: no planning session and no ledger row, refused with nothing written" $?
  done
  echo "summary: $passed passed, $fails failed"
  [ "$fails" -eq 0 ]
}

case ${1:-} in
  --self-test) self_test ;;
  ''|-*) echo "usage: report.sh <topic> | --self-test" >&2; exit 2 ;;
  *) page "$1" > "$1/report.html.tmp" && mv "$1/report.html.tmp" "$1/report.html" || { rm -f "$1/report.html.tmp"; exit 1; }
     echo "$1/report.html" ;;
esac
