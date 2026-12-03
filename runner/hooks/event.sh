#!/usr/bin/env bash
# event.sh <session directory> <kind> [--json] — the hook the CLI runs for each
# event it reports (README.md, `events`); --json prints an empty JSON object,
# for a CLI that wants one from its hooks. Before a compaction, `compact`, it
# reports nothing and prints what the summary is to keep.
dir=${1:-}; kind=${2:-}
[ -d "$dir" ] || exit 0
case $kind in
  stop|stopfail|prompt)      # these read the payload; a hook's standard input can stay open, so reading it is bounded
    # a turn's end whose payload names a sub-agent (agent_id) is that agent's own, not the session's: nothing is written
    line=$({ [ -t 0 ] || perl -e 'alarm 5; local $/; my $in = <STDIN>; print $in if defined $in'; } 2>/dev/null \
      | perl -MJSON::PP -MDigest::MD5=md5_hex -e 'local $/; my ($k) = @ARGV; my $d = eval { JSON::PP->new->decode(<STDIN> // "") }; $d = {} unless ref $d eq "HASH"; exit if $k ne "prompt" && length($d->{agent_id} // "");
          if ($k eq "prompt") { my $p = $d->{prompt} // ""; print "event=prompt sum=", (length $p ? eval { substr(md5_hex($p), 0, 8) } : undef) // "-" }
          elsif ($k eq "stopfail") { (my $e = $d->{error} // "unknown") =~ s/[^A-Za-z0-9_.-]/_/g; print "event=stopfail error=$e" }
          else { my $b = $d->{background_tasks}; print "event=stop running=", ref $b eq "ARRAY" ? scalar(grep { ref $_ eq "HASH" && ($_->{status} // "") eq "running" } @$b) : "-" }' "$kind" 2>/dev/null) ;;
  tool|interrupt) line="event=$kind" ;;
  compact) line=""           # the CLI takes what this prints as instructions for the summary
    printf '%s %s\n' "Keep in the summary, word for word, each specific detail this conversation read or produced that later work may need:" \
      "error codes, test names, configuration names with their values, file paths, identifiers and measured numbers, each with the log, file, test run or attempt it came from. Drop general description before you drop any of these." ;;
  *) line="" ;;
esac
if [ -n "$line" ]; then
  printf 't=%s %s\n' "$(date +%s)" "$line" >> "$dir/events" 2>/dev/null
  case $kind in stop|stopfail|interrupt) [ -z "${TMUX:-}" ] || tmux -S "${TMUX%%,*}" wait-for -S "$dir" > /dev/null 2>&1 ;; esac
fi
[ "${3:-}" != --json ] || printf '{}\n'
exit 0
