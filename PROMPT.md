Set up a persistent cross-session memory system for me called a second brain. It is a git-backed markdown wiki that Claude Code reads at the start of every session and updates after every session, so context compounds instead of resetting each conversation. Conceptual reference: Andrej Karpathy's LLM wiki pattern (https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f). Follow these steps precisely; every step is idempotent, so skip anything already in place.

How it works once installed:
- `~/brain` is a private GitHub repo of markdown files: INDEX.md (one line per page), LOG.md (append-only session journal), lessons.md (at most 30 one-line global rules learned from my corrections), profile.md (who I am), and projects/ (one page per project holding stack, decisions, current state, and a `## Lessons` section).
- A SessionStart hook pulls the repo and injects lessons.md, the current project's lessons and a compact index into context, under 8,000 characters (hook output over 10,000 is cut to a preview). It fires at startup, on resume, after /clear and after compaction, and warns if the repo is not clean and in sync.
- After substantive work, Claude updates the relevant project page and appends one line to LOG.md. A Stop hook blocks the session from ending if files were edited but the brain was never updated; a second Stop hook auto-commits and pushes. Nothing is manual.
- When I correct Claude, a UserPromptSubmit hook spots it with a cheap pattern match and sets a marker. Claude must write a rule (or sharpen the one that already covers it, or give a one-line reason it was a false alarm) before the turn can end. Every outcome is logged, so repeat corrections per week can be counted.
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
- [lessons.md](lessons.md) - global rules, max 30, loaded every session (project lessons live in their project page under "## Lessons")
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

Global rules only. Max 30. One line each: "When X, do Y, not Z. (YYYY-MM-DD)". Project lessons go in that project's page under "## Lessons". Retired rules: lessons-archive.md. A rule the user has had to repeat is marked [repeated xN] and should become a hook or check.
```

`profile.md`: fill from the interview. Name, role, machines, current focus. Facts only.

`projects/README.md`:
```markdown
One markdown page per project, filename kebab-case.
Each page holds: stack, key decisions, current state, and one `## Lessons` section (exactly that heading) for project-specific lessons.
If the project's folder name differs from the page name, add a line `Folder: ~/path/to/folder` so the SessionStart hook can match it.
Near the top of every page, three plain lines (no frontmatter):
Status: active / paused / outdated / archived
Last checked: YYYY-MM-DD
Verified by: human / AI
Add them if missing, update them on every touch.
Keep entries terse. Facts and decisions only.
When two pages share a real dependency (client, infra, framework, applicable lesson), add a `Related:` line linking them with a few words on why.
```

Scripts: download these into `~/brain/scripts/` and `chmod +x` the `.sh` files. Read each one before installing it; they are short shell scripts that use only git, grep and jq.

```
mkdir -p ~/brain/scripts ~/brain/commands ~/.claude/commands
BASE=https://raw.githubusercontent.com/geraldho81/second-brain-setup/main
for f in session-start-brain.sh correction-check.sh correction-resolve.sh corrections-report.sh stop-brain-check.sh auto-sync-brain.sh correction-patterns.txt; do
  curl -fsSL "$BASE/scripts/$f" -o ~/brain/scripts/$f
done
curl -fsSL "$BASE/commands/prune-lessons.md" -o ~/brain/commands/prune-lessons.md
chmod +x ~/brain/scripts/*.sh
ln -sfn ~/brain/commands/prune-lessons.md ~/.claude/commands/prune-lessons.md
printf 'LOG.md merge=union\ncorrections.tsv merge=union\n' > ~/brain/.gitattributes
```

- `session-start-brain.sh` - SessionStart: pull, sync check, print lessons + project lessons + compact index.
- `correction-check.sh` - UserPromptSubmit: match my message against `correction-patterns.txt`, set a marker, inject a reminder. No network or model calls.
- `correction-resolve.sh` - closes a marker and logs the outcome (new-rule, repeat, false-alarm, missed) to `corrections.tsv`.
- `stop-brain-check.sh` - Stop: one script, one decision. Blocks once if a correction marker is open or if work was done with no LOG.md entry.
- `auto-sync-brain.sh` - Stop: commit, pull, push. Never commits mid-rebase.
- `corrections-report.sh` and `/prune-lessons` - weekly counts and lesson pruning.

`correction-patterns.txt` ships with a generic seed. Ask me for the words I actually use when I am correcting you and add them, one case-insensitive pattern per line.

Note for Linux: `stat -f %B` in `stop-brain-check.sh` is macOS syntax. On Linux replace that line with `BORN=$(stat -c %W "$TP" 2>/dev/null); [ "$BORN" = "0" ] && BORN=$(stat -c %Y "$TP" 2>/dev/null)`.

Commit and push everything: `git -C ~/brain add -A && git -C ~/brain commit -m "brain: initial scaffold" && git -C ~/brain push`.

## Step 3: hooks in ~/.claude/settings.json

Merge these into the existing file. Do not replace other hooks or settings; if a hooks key already exists, append these entries to its array.

Add to `hooks.SessionStart` (no matcher, so it also fires after /clear and compaction):
```json
{
  "hooks": [
    {
      "type": "command",
      "command": "bash ~/brain/scripts/session-start-brain.sh",
      "timeout": 30,
      "statusMessage": "Syncing second brain"
    }
  ]
}
```

Add to `hooks.UserPromptSubmit`:
```json
{
  "hooks": [
    {
      "type": "command",
      "command": "bash ~/brain/scripts/correction-check.sh",
      "timeout": 5
    }
  ]
}
```

Add to `hooks.Stop` (two hooks; only the first may ever block, because hooks on one event run in parallel):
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
      "command": "bash ~/brain/scripts/auto-sync-brain.sh",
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
- The SessionStart hook prints `~/brain/lessons.md`, the current project's `## Lessons` and a compact index at startup, resume, /clear and after compaction. Those lessons are standing corrections: follow them. If that block is missing from context, read `~/brain/lessons.md` yourself before any work. Act on any WARNING line it prints before other work.
- Correction loop. When I correct you (the UserPromptSubmit hook injects "Possible correction" when my message matches a pattern, and sets a marker):
  - New mistake: write one rule, "When X, do Y, not Z. (YYYY-MM-DD)", in `~/brain/lessons.md` if global or in the project page's `## Lessons` if project-specific, then run `bash ~/brain/scripts/correction-resolve.sh <session_id> new-rule "<rule>"`.
  - A rule already covers it: never add a duplicate. Bump it to `[repeated xN]`, sharpen it, propose a hook or check that makes the mistake impossible, then resolve with `repeat`. A rule I have to repeat should become code.
  - Not a correction: resolve with `false-alarm "<one-line reason>"`.
  - I corrected you and no "Possible correction" appeared: write the rule anyway, add my phrase to `~/brain/scripts/correction-patterns.txt`, then resolve with `missed`.
  - Do it first and briefly, then carry on with the task. The Stop hook blocks once while a marker is open. No client names or secrets in rules.
- lessons.md holds at most 30 one-line global rules. Never delete a rule: retire it to `~/brain/lessons-archive.md`. `/prune-lessons` holds the caps and reports repeat corrections per week from `~/brain/corrections.tsv`.

## Second Brain (persistent memory)
- `~/brain` is a clone of my private second-brain repo. It is the single source of truth for cross-session memory and syncs across machines.
- The SessionStart hook pulls the repo and injects the lessons plus a compact index (the full one-line-per-page list is `~/brain/INDEX.md`). Before working on a known project, read its page in `~/brain/projects/`. The hook finds the current project by folder name matching the page name, or by a `Folder: <path>` line on the page.
- After substantive work (new project, milestone, decision, gotcha discovered): update or create the relevant `projects/` page, append one line to LOG.md, update INDEX.md if a page was added. The Stop hook auto-commits and pushes ~/brain; just update the files. Do not wait to be asked.
- Project-specific lessons live in that project's `projects/` page under the heading `## Lessons`, not in lessons.md. lessons.md is global rules only. The Stop check requires a LOG.md entry; writing a lesson does not satisfy it.
- When creating or updating a `projects/` page, keep these three fields near the top of the file (add them if missing, update them on every touch): `Status: active / paused / outdated / archived`, `Last checked: YYYY-MM-DD`, `Verified by: human / AI`. Plain lines, no frontmatter, no file renames.
- When creating or updating a `projects/` page, add or update a `Related:` line linking pages with a real shared dependency (client, infra, framework, applicable lesson), with a few words on why. No links without a concrete reason. When a `Related:` line points at a page, open that page too before working.
- Keep entries terse. Facts and decisions only. Never store secrets or credentials in ~/brain.
```

## Step 5: verify

1. `cat ~/brain/INDEX.md` works.
2. `jq .hooks ~/.claude/settings.json` shows the SessionStart hook, the UserPromptSubmit hook and both Stop hooks.
   - `echo '{"source":"startup","cwd":"'$HOME'"}' | bash ~/brain/scripts/session-start-brain.sh | jq -r .hookSpecificOutput.additionalContext | wc -m` prints a number under 8000.
   - `echo '{"session_id":"t","prompt":"i told you not to do that"}' | bash ~/brain/scripts/correction-check.sh` prints "Possible correction"; then `bash ~/brain/scripts/correction-resolve.sh t false-alarm "install test"` clears it.
3. `git -C ~/brain log --oneline` shows the initial commit and the push succeeded.
4. Tell me to restart Claude Code. The next session should open with the lessons and the second brain index in context.

Then, as a first real test, ask me about one project I am working on and create its page in ~/brain/projects/ from my answers, adding it to INDEX.md.
