Set up a persistent cross-session memory system for me called a second brain. It is a git-backed markdown wiki that Claude Code reads at the start of every session and updates after every session, so context compounds instead of resetting each conversation. Conceptual reference: Andrej Karpathy's LLM wiki pattern (https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f). Follow these steps precisely; every step is idempotent, so skip anything already in place.

How it works once installed:
- `~/brain` is a private GitHub repo of markdown files: INDEX.md (one line per page, injected into every session), LOG.md (append-only session journal), lessons.md (global rules learned from mistakes), profile.md (who I am), and projects/ (one page per project holding stack, decisions, current state, gotchas).
- A SessionStart hook pulls the repo and injects INDEX.md into context. Claude opens other pages only when relevant.
- After substantive work, Claude updates the relevant project page and appends one line to LOG.md. A Stop hook blocks the session from ending if files were edited but the brain was never updated; a second Stop hook auto-commits and pushes. Nothing is manual.
- It syncs across machines through git.

## Step 0: prerequisites

Check that `git`, `jq`, and GitHub auth work (`gh auth status` or an ssh key). If `gh` is missing, install it with `brew install gh` (or the platform equivalent) and run `gh auth login`. If `jq` is missing, install it too. Do not continue until auth works.

## Step 1: create the repo

```
gh repo create second-brain --private --clone=false
git clone git@github.com:<MY_USERNAME>/second-brain.git ~/brain
```

If ssh fails, use `gh repo clone <MY_USERNAME>/second-brain ~/brain`. The repo must be private: it will hold work context.

## Step 2: scaffold the files

Create these files in ~/brain with exactly this content, then fill in profile.md by interviewing me (ask my name, what I do, my machines, and my 2-3 main current projects; keep answers terse).

`INDEX.md`:
```markdown
# Index

Loaded at the start of every Claude session. One line per page. Open pages only when relevant.

- [profile.md](profile.md) - who I am, machines, standing facts
- [lessons.md](lessons.md) - global rules from past sessions (read before implementation work; project lessons live in their project page)
- [LOG.md](LOG.md) - append-only session journal
- projects/ - one page per project
```

`LOG.md`:
```markdown
# Log

Append-only. One line per session that did real work: date - what happened - which page has details.
```

`lessons.md`:
```markdown
# Lessons

Global rules only, one per line. Append new lessons at the bottom with a date. Project-specific lessons go in that project's projects/ page, not here.
```

`profile.md`: fill from the interview. Name, role, machines, current focus. Facts only.

`projects/README.md`:
```markdown
One markdown page per project, filename kebab-case.
Each page holds: stack, key decisions, current state, gotchas.
Near the top of every page, three plain lines (no frontmatter):
Status: active / paused / outdated / archived
Last checked: YYYY-MM-DD
Verified by: human / AI
Add them if missing, update them on every touch.
Keep entries terse. Facts and decisions only.
When two pages share a real dependency (client, infra, framework, applicable lesson), add a `Related:` line linking them with a few words on why.
```

`scripts/stop-brain-check.sh` (make it executable with chmod +x):
```bash
#!/bin/bash
# Stop hook: if this session edited files but never touched ~/brain,
# block the stop once and tell the model to update the second brain.
# Fail-open on any parsing problem so it can never wedge a session.

IN=$(cat)

# Already blocked once this stop: let it end.
ACTIVE=$(printf '%s' "$IN" | jq -r '.stop_hook_active // false' 2>/dev/null)
[ "$ACTIVE" = "true" ] && exit 0

TP=$(printf '%s' "$IN" | jq -r '.transcript_path // empty' 2>/dev/null)
{ [ -n "$TP" ] && [ -f "$TP" ]; } || exit 0

BRAIN="$HOME/brain"

# Any file writes outside the brain this session? If not, nothing to remember.
WORK=$(grep -o '"file_path": *"[^"]*"' "$TP" 2>/dev/null | grep -v "$BRAIN" | head -1)
[ -z "$WORK" ] && exit 0

# Brain already written this session: fine.
grep -q "\"file_path\": *\"$BRAIN" "$TP" 2>/dev/null && exit 0

# Brain committed since this session started (covers Bash-based updates): fine.
BORN=$(stat -f %B "$TP" 2>/dev/null)
LAST=$(git -C "$BRAIN" log -1 --format=%ct 2>/dev/null)
[ -n "$BORN" ] && [ -n "$LAST" ] && [ "$LAST" -ge "$BORN" ] && exit 0

cat <<'EOF'
{"decision":"block","reason":"SECOND BRAIN CHECK: this session edited files but ~/brain was not updated. If the work was substantive (project progress, a decision, a gotcha), update the relevant ~/brain/projects/ page and append one line to ~/brain/LOG.md now - the Stop hook will push it. If nothing memory-worthy happened, state that briefly and stop again; this check fires only once per stop."}
EOF
exit 0
```

Note for Linux: `stat -f %B` is macOS syntax. On Linux replace that line with `BORN=$(stat -c %W "$TP" 2>/dev/null); [ "$BORN" = "0" ] && BORN=$(stat -c %Y "$TP" 2>/dev/null)`.

Commit and push everything: `git -C ~/brain add -A && git -C ~/brain commit -m "brain: initial scaffold" && git -C ~/brain push`.

## Step 3: hooks in ~/.claude/settings.json

Merge these into the existing file. Do not replace other hooks or settings; if a hooks key already exists, append these entries to its array.

Add to `hooks.SessionStart`:
```json
{
  "hooks": [
    {
      "type": "command",
      "command": "git -C ~/brain pull --rebase --quiet 2>/dev/null; echo \"SECOND BRAIN INDEX (~/brain, open other pages on demand):\"; cat ~/brain/INDEX.md 2>/dev/null",
      "timeout": 30,
      "statusMessage": "Syncing second brain"
    }
  ]
}
```

Add to `hooks.Stop` (two hooks, in this order):
```json
{
  "hooks": [
    {
      "type": "command",
      "command": "bash ~/brain/scripts/stop-brain-check.sh",
      "timeout": 15
    },
    {
      "type": "command",
      "command": "if [ -n \"$(git -C ~/brain status --porcelain 2>/dev/null)\" ]; then git -C ~/brain add -A && git -C ~/brain commit -qm \"brain: auto-sync\" && git -C ~/brain push -q; fi 2>/dev/null; true",
      "timeout": 60,
      "async": true
    }
  ]
}
```

Validate with `jq .hooks ~/.claude/settings.json`.

## Step 4: sections in ~/.claude/CLAUDE.md

Add these sections (create the file if missing, keep anything already there):

```markdown
## On Every Session
- Read `~/brain/lessons.md` before implementation or deliverable work. Skip it for quick questions and pure discussion.
- If you make a mistake that the user corrects, append it to `~/brain/lessons.md` immediately. One short rule per line, no essays.

## Second Brain (persistent memory)
- `~/brain` is a clone of my private second-brain repo. It is the single source of truth for cross-session memory and syncs across machines.
- A SessionStart hook pulls the repo and injects INDEX.md into context. Before working on a known project, read its page in `~/brain/projects/`.
- After substantive work (new project, milestone, decision, gotcha discovered): update or create the relevant `projects/` page, append one line to LOG.md, update INDEX.md if a page was added. The Stop hook auto-commits and pushes ~/brain; just update the files. Do not wait to be asked.
- Project-specific lessons live in that project's `projects/` page, not in lessons.md. lessons.md is global rules only.
- When creating or updating a `projects/` page, keep these three fields near the top of the file (add them if missing, update them on every touch): `Status: active / paused / outdated / archived`, `Last checked: YYYY-MM-DD`, `Verified by: human / AI`. Plain lines, no frontmatter, no file renames.
- When creating or updating a `projects/` page, add or update a `Related:` line linking pages with a real shared dependency (client, infra, framework, applicable lesson), with a few words on why. No links without a concrete reason. When a `Related:` line points at a page, open that page too before working.
- Keep entries terse. Facts and decisions only. Never store secrets or credentials in ~/brain.
```

## Step 5: verify

1. `cat ~/brain/INDEX.md` works.
2. `jq .hooks ~/.claude/settings.json` shows the SessionStart hook and both Stop hooks.
3. `git -C ~/brain log --oneline` shows the initial commit and the push succeeded.
4. Tell me to restart Claude Code. The next session should open with the second brain index in context.

Then, as a first real test, ask me about one project I am working on and create its page in ~/brain/projects/ from my answers, adding it to INDEX.md.
