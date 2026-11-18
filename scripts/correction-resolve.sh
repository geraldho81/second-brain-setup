#!/bin/bash
# Close a correction marker and log the outcome to ~/brain/corrections.tsv.
#
#   correction-resolve.sh <session_id> <outcome> "<one line>"
#
# outcome:
#   new-rule     a new rule was written (lessons.md or a project page)
#   repeat       an existing rule covered it; rule was sharpened/bumped
#   false-alarm  the match was not a correction (one-line reason required)
#   missed       the user corrected me and the hook did NOT fire; rule written
#                AND his phrase added to correction-patterns.txt
#
# new-rule, repeat and missed are refused unless a rule file actually changed
# since the marker was written, so the log cannot claim a rule that is not
# there. The log holds no message text: date, week, machine, session, outcome,
# matched phrase, note.

BRAIN="${BRAIN_DIR:-$HOME/brain}"
STATE="${BRAIN_STATE_DIR:-$HOME/.claude/brain-state}"
LOG="${BRAIN}/corrections.tsv"
PATTERNS="${BRAIN}/scripts/correction-patterns.txt"

SID=$(printf '%s' "${1:-}" | tr -cd 'A-Za-z0-9_-')
OUTCOME="${2:-}"
NOTE=$(printf '%s' "${3:-}" | tr '\t\n' '  ' | cut -c1-200)

usage() { echo "usage: correction-resolve.sh <session_id> <new-rule|repeat|false-alarm|missed> \"<one line>\"" >&2; exit 1; }
[ -n "$SID" ] && [ -n "$NOTE" ] || usage
case "$OUTCOME" in new-rule|repeat|false-alarm|missed) ;; *) usage ;; esac

MARK="${STATE}/${SID}.marker"
PHRASE="-"
[ -f "$MARK" ] && PHRASE=$(sed -n 's/^phrase=//p' "$MARK" | head -1)

changed_since() {
  # $@ = paths; true if any .md/.txt under them is newer than the marker
  # (or, with no marker, was modified in the last 30 minutes).
  if [ -f "$MARK" ]; then
    find "$@" -type f \( -name '*.md' -o -name '*.txt' \) -newer "$MARK" 2>/dev/null | grep -q .
  else
    find "$@" -type f \( -name '*.md' -o -name '*.txt' \) -mmin -30 2>/dev/null | grep -q .
  fi
}

case "$OUTCOME" in
  new-rule|repeat|missed)
    if ! changed_since "$BRAIN/lessons.md" "$BRAIN/projects"; then
      echo "Refused: no rule written yet. Edit ~/brain/lessons.md or the project page's ## Lessons first, then run this again." >&2
      exit 1
    fi
    ;;
esac
if [ "$OUTCOME" = "missed" ] && ! changed_since "$PATTERNS"; then
  echo "Refused: add the user's phrase to ~/brain/scripts/correction-patterns.txt first, so the hook catches it next time." >&2
  exit 1
fi

MACHINE=$(tr -d '\t\n' < "$HOME/.brain-machine" 2>/dev/null)
[ -f "$LOG" ] || printf 'date\tweek\tmachine\tsession\toutcome\tphrase\tnote\n' > "$LOG"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
  "$(date +%Y-%m-%d)" "$(date +%G-W%V)" "${MACHINE:--}" "$(printf '%s' "$SID" | cut -c1-8)" \
  "$OUTCOME" "$PHRASE" "$NOTE" >> "$LOG"
rm -f "$MARK"

echo "Logged: $OUTCOME"
if [ "$OUTCOME" = "repeat" ]; then
  echo "Repeat correction. Before carrying on: confirm the rule now reads [repeated xN], and tell the user in one line which hook or check would make this mistake impossible."
fi
exit 0
