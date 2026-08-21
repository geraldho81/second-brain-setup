# Second Brain Setup

Give Claude Code a persistent memory that survives across sessions and machines.

Out of the box, Claude Code forgets everything between conversations. This setup fixes that with a git-backed markdown wiki (`~/brain`) that Claude reads at the start of every session and updates at the end of every session, automatically. Context compounds instead of resetting.

Based on [Andrej Karpathy's LLM wiki pattern](https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f): instead of re-deriving knowledge every time, the model maintains a small structured wiki that grows richer with use.

## What you get

- `~/brain`, a private GitHub repo of markdown files:
  - `INDEX.md` - one line per page, injected into every session
  - `LOG.md` - append-only session journal
  - `lessons.md` - global rules Claude learns from its own mistakes
  - `profile.md` - who you are
  - `projects/` - one page per project: stack, decisions, current state, gotchas. Each page carries three status lines near the top (`Status`, `Last checked`, `Verified by`) that Claude keeps current on every touch
- A SessionStart hook that pulls the repo and loads the index into context
- A Stop hook that blocks a session from ending if work happened but memory was never updated
- A second Stop hook that auto-commits and pushes, so nothing is manual
- Cross-machine sync through git

## Install

Requirements: Claude Code, git, [gh](https://cli.github.com/), jq.

Open Claude Code and paste this one line:

```
Fetch https://raw.githubusercontent.com/geraldho81/second-brain-setup/main/PROMPT.md and follow it exactly.
```

Claude does the rest: creates your private repo, scaffolds the files, wires the hooks, interviews you for your profile, and verifies the install. Restart Claude Code when it tells you to.

Prefer not to fetch? Copy the contents of [PROMPT.md](PROMPT.md) and paste it in directly. Same result.

## How it behaves after install

- Every session opens with your brain index already in context. Claude opens project pages only when relevant.
- When a session does real work, Claude updates the project page and logs one line before the session can end. The hook pushes it.
- When you correct a mistake, Claude appends the rule to `lessons.md` so it is not repeated.
- Clone your brain repo on a second machine, run the same install, and both stay in sync.

## Notes

- Your brain repo must be private. It will hold work context. Never store secrets or credentials in it.
- Entries stay terse: facts and decisions only. The index is the whole trick; keep it one line per page.
- The stop-check script is macOS-flavored; PROMPT.md includes the Linux variant.
