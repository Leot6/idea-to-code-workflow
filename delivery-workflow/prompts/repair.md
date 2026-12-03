The checks on your commits of {ITEM} failed:

{PROBLEMS}

Every commit of the slice passes these checks on its own, so fix the commit
at fault itself: amend it when it is the last one; otherwise rewrite it in
place, the slice's commits from `{BASE}` on being yours and pushed nowhere.
Run the slice gates on each commit you change, then write your result as
before.
