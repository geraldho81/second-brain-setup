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
