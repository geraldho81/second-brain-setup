#!/bin/bash
# UserPromptSubmit: cheap pattern match for "the user is correcting me".
# grep and jq only. No network, no model. Fails open: any problem = exit 0
# with no output, and the prompt goes through untouched.
#
# On a match: write a marker for the session and inject a reminder. The Stop
# hook (stop-brain-check.sh) blocks once if the marker is still open.
# Patterns: correction-patterns.txt, one case-insensitive ERE per line.

command -v jq >/dev/null 2>&1 || exit 0
BRAIN="${BRAIN_DIR:-$HOME/brain}"
PATTERNS="${BRAIN}/scripts/correction-patterns.txt"
STATE="${BRAIN_STATE_DIR:-$HOME/.claude/brain-state}"
[ -f "$PATTERNS" ] || exit 0

IN=$(cat 2>/dev/null)
PROMPT=$(printf '%s' "$IN" | jq -r '.prompt // empty' 2>/dev/null | head -c 1500)
SID=$(printf '%s' "$IN" | jq -r '.session_id // .sessionId // empty' 2>/dev/null | tr -cd 'A-Za-z0-9_-')
[ -n "$PROMPT" ] && [ -n "$SID" ] || exit 0

# Slash commands, pasted hook output and system wrappers are not corrections.
case "$PROMPT" in /*|\<*) exit 0 ;; esac

HIT=$(printf '%s' "$PROMPT" | grep -oiE -f "$PATTERNS" 2>/dev/null | head -1 | tr 'A-Z' 'a-z' | tr -d '\t\n')
[ -n "$HIT" ] || exit 0

mkdir -p "$STATE" 2>/dev/null || exit 0
MARK="${STATE}/${SID}.marker"
[ -f "$MARK" ] || printf 'ts=%s\nphrase=%s\n' "$(date +%Y-%m-%dT%H:%M:%S)" "$HIT" > "$MARK" 2>/dev/null

cat <<EOF
Possible correction (matched "${HIT}"). If it is one, add or sharpen a rule now, then carry on. If not, clear the marker with a one-line reason.
- New mistake: write the rule in ~/brain/lessons.md (global) or the project page's "## Lessons", format "When X, do Y, not Z. (YYYY-MM-DD)", then run: bash ~/brain/scripts/correction-resolve.sh ${SID} new-rule "<the rule>"
- A rule already covers it: do NOT add a duplicate. Bump it to [repeated xN], sharpen the wording, propose to the user a hook or check that makes the mistake impossible, then run: bash ~/brain/scripts/correction-resolve.sh ${SID} repeat "<which rule>"
- Not a correction: bash ~/brain/scripts/correction-resolve.sh ${SID} false-alarm "<one-line reason>"
Do this first, briefly, then do what the user asked. No client names or secrets in rules or reasons.
EOF
exit 0
