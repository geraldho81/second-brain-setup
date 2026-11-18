#!/bin/bash
# Stop hook: ONE script, ONE decision. Blocks the turn once when either
#   (a) a correction marker is open for this session (The user's message matched
#       a correction pattern and no rule was written and no reason given), or
#   (b) the session did real work but the second brain was not updated for it.
# Both reasons go out in a single block. Hooks on one event run in parallel,
# so there must never be a second blocking Stop hook.
#
# History: the first version had two holes:
# (1) It only saw work when the transcript carried a
# "file_path" key, so a session editing through Bash (heredocs, python, sed)
# looked idle and the check never fired. (2) ANY commit in ~/brain satisfied
# it, so a lessons.md-only commit passed while projects/ and LOG.md went
# unwritten - precisely the failure it exists to catch.
#
# Now: work = files edited outside ~/brain OR a commit in this session's repo
# since the session began. Satisfied = a commit in ~/brain since the session
# began that actually touches LOG.md (every substantive session gets a log
# line; the project page rides along in the same commit). Writing a lesson
# closes a correction marker; it never satisfies (b).
#
# The marker file is the evidence for (a), not the transcript, which can lag.
#
# Fails open on any parsing problem, and never blocks twice (stop_hook_active).

command -v jq >/dev/null 2>&1 || exit 0
IN=$(cat)

BRAIN="${BRAIN_DIR:-$HOME/brain}"
MARKS="${BRAIN_STATE_DIR:-$HOME/.claude/brain-state}"

SID="${GROK_SESSION_ID:-}"
[ -n "$SID" ] || SID=$(printf '%s' "$IN" | jq -r '.sessionId // .session_id // empty' 2>/dev/null)
SAFE_SID=$(printf '%s' "$SID" | tr -cd 'A-Za-z0-9_-')
MARK=""
[ -n "$SAFE_SID" ] && MARK="${MARKS}/${SAFE_SID}.marker"

ACTIVE=$(printf '%s' "$IN" | jq -r '.stopHookActive // .stop_hook_active // false' 2>/dev/null)
if [ "$ACTIVE" = "true" ]; then
  # Already blocked once this stop. A marker still open now was ignored:
  # log it as unresolved and close it so it cannot block again.
  if [ -n "$MARK" ] && [ -f "$MARK" ]; then
    PHRASE=$(sed -n 's/^phrase=//p' "$MARK" | head -1)
    LOG="${BRAIN}/corrections.tsv"
    if [ -d "$BRAIN" ]; then
      [ -f "$LOG" ] || printf 'date\tweek\tmachine\tsession\toutcome\tphrase\tnote\n' > "$LOG"
      printf '%s\t%s\t%s\t%s\tunresolved\t%s\t%s\n' \
        "$(date +%Y-%m-%d)" "$(date +%G-W%V)" "$(tr -d '\t\n' < "$HOME/.brain-machine" 2>/dev/null)" \
        "$(printf '%s' "$SAFE_SID" | cut -c1-8)" "${PHRASE:--}" "marker ignored after one block" >> "$LOG" 2>/dev/null
    fi
    rm -f "$MARK"
  fi
  exit 0
fi

REASON=$(printf '%s' "$IN" | jq -r '.reason // empty' 2>/dev/null)
if [ -n "$REASON" ] && [ "$REASON" != "end_turn" ]; then
  exit 0
fi

# --- (a) open correction marker ---------------------------------------------
MSG_RULE=""
if [ -n "$MARK" ] && [ -f "$MARK" ]; then
  PHRASE=$(sed -n 's/^phrase=//p' "$MARK" | head -1)
  MSG_RULE="CORRECTION CHECK: The user's message matched a correction pattern (\"${PHRASE}\") and the marker is still open. If it was a correction: write the rule in ~/brain/lessons.md (global) or the project page's \"## Lessons\" as \"When X, do Y, not Z. (YYYY-MM-DD)\", then run: bash ~/brain/scripts/correction-resolve.sh ${SAFE_SID} new-rule \"<the rule>\". If a rule already covers it, do not duplicate: bump it to [repeated xN], sharpen it, propose a hook or check that makes the mistake impossible, and resolve with: repeat \"<which rule>\". If it was not a correction: bash ~/brain/scripts/correction-resolve.sh ${SAFE_SID} false-alarm \"<one-line reason>\". This check fires only once per stop."
fi

# --- (b) work done, brain not updated ----------------------------------------
need_log() {
  [ -d "$BRAIN/.git" ] || return 1

  local STATE CWD TP BORN wrote_work LAST_WORK LAST_LOG
  STATE="${HOME}/.grok/brain-state/${SID}"

  CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty' 2>/dev/null)
  [ -n "$CWD" ] || CWD="$PWD"

  TP=$(printf '%s' "$IN" | jq -r '.transcriptPath // .transcript_path // empty' 2>/dev/null)
  if [ -z "$TP" ] && [ -n "$SID" ]; then
    TP=$(find "${HOME}/.grok/sessions" -path "*/${SID}/updates.jsonl" 2>/dev/null | head -1)
  fi

  # Session start = birth time of the transcript. Without it, fall back to a
  # 12-hour window so the repo-commit signal still works.
  BORN=""
  if [ -n "$TP" ] && [ -f "$TP" ]; then
    BORN=$(stat -f %B "$TP" 2>/dev/null)
  fi
  [ -n "$BORN" ] || BORN=$(( $(date +%s) - 43200 ))

  wrote_work=0

  # Signal 1: tool-reported edits outside the brain.
  if [ -f "$STATE" ] && grep -q '^work$' "$STATE" 2>/dev/null; then
    wrote_work=1
  fi
  if [ -n "$TP" ] && [ -f "$TP" ]; then
    if grep -o '"file_path": *"[^"]*"' "$TP" 2>/dev/null | grep -v "$BRAIN" | grep -q .; then
      wrote_work=1
    fi
    if grep -E '"kind":"edit"|"title":"search_replace"|"title":"write"' "$TP" 2>/dev/null | grep -v "$BRAIN" | grep -q .; then
      wrote_work=1
    fi
  fi

  # Signal 2: a commit landed in this session's repo since the session began.
  # Catches the Bash-driven edits the transcript scan above cannot see.
  case "$CWD" in
    "$BRAIN"|"$BRAIN"/*) ;;
    *)
      if git -C "$CWD" rev-parse --git-dir >/dev/null 2>&1; then
        LAST_WORK=$(git -C "$CWD" log -1 --format=%ct 2>/dev/null)
        if [ -n "$LAST_WORK" ] && [ "$LAST_WORK" -gt "$BORN" ]; then
          wrote_work=1
        fi
      fi
      ;;
  esac

  [ "$wrote_work" -eq 0 ] && return 1

  # Satisfied ONLY by a brain commit since the session began that touches
  # LOG.md. A lessons.md-only commit does not clear this check.
  # Timestamp comparison rather than --since, whose one-second granularity
  # makes a commit made in the same second as the session start ambiguous.
  LAST_LOG=$(git -C "$BRAIN" log -1 --format=%ct -- LOG.md 2>/dev/null)
  [ -n "$LAST_LOG" ] && [ "$LAST_LOG" -gt "$BORN" ] && return 1
  return 0
}

MSG_LOG=""
if need_log; then
  MSG_LOG="SECOND BRAIN CHECK: this session changed files but ~/brain/LOG.md has no entry for it. Standing rule: after substantive work, update the relevant ~/brain/projects/ page, append ONE line to ~/brain/LOG.md, update INDEX.md if a page was added, then commit and push - all in this turn. lessons.md alone does NOT satisfy this; the project page and the log line are separate obligations. If the work genuinely was not memory-worthy (a throwaway experiment, a question answered), say so in one sentence and stop again - this check fires only once per stop."
fi

[ -z "$MSG_RULE" ] && [ -z "$MSG_LOG" ] && exit 0

if [ -n "$MSG_RULE" ] && [ -n "$MSG_LOG" ]; then
  MSG="${MSG_RULE} ALSO: ${MSG_LOG}"
else
  MSG="${MSG_RULE}${MSG_LOG}"
fi
jq -cn --arg r "$MSG" '{decision:"block",reason:$r}' 2>/dev/null
exit 0
