#!/bin/bash
# Commit and push ~/brain if dirty. Safe to run from Claude or Grok Stop hooks.
# Never commits in the middle of a rebase or merge (that is how conflict
# markers end up committed on a detached HEAD). Pulls before pushing; if the
# pull conflicts, aborts the rebase and keeps the local commit. The next
# SessionStart reports "out of sync", so the failure is visible, not silent.
B="${BRAIN_DIR:-$HOME/brain}"
[ -d "$B/.git" ] || exit 0
if [ -d "$B/.git/rebase-merge" ] || [ -d "$B/.git/rebase-apply" ] || [ -f "$B/.git/MERGE_HEAD" ]; then
  exit 0
fi
if [ -n "$(git -C "$B" status --porcelain 2>/dev/null)" ]; then
  git -C "$B" add -A && git -C "$B" commit -qm "brain: auto-sync"
fi
if [ -n "$(git -C "$B" rev-list '@{u}..HEAD' 2>/dev/null | head -1)" ]; then
  if ! git -C "$B" pull --rebase -q 2>/dev/null; then
    git -C "$B" rebase --abort 2>/dev/null
  fi
  git -C "$B" push -q 2>/dev/null
fi
true
