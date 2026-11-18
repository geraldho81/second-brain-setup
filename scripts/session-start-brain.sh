#!/bin/bash
# SessionStart (every source: startup, resume, clear, compact, fork).
# Prints the standing lessons, the current project's lessons and a compact
# index, under CAP characters, and warns when the brain repo is not clean and
# in sync. Also refreshes the Grok auto-loaded copies.
#
# Fails open: no set -e, every step tolerates a missing tool or file, and the
# network pull has its own watchdog so a dead connection cannot eat the hook
# timeout and lose the lessons.

BRAIN="${BRAIN_DIR:-$HOME/brain}"
RULES="${HOME}/.grok/rules"
INDEX="${BRAIN}/INDEX.md"
LESSONS="${BRAIN}/lessons.md"
CAP=8000
MAX_RULES=30
NL=$'\n'

# Read stdin with a 2s limit: a caller that never closes stdin must not hang us.
IN=""
[ -t 0 ] || IFS= read -r -t 2 -d '' IN
SRC=""; CWD=""
if command -v jq >/dev/null 2>&1 && [ -n "$IN" ]; then
  SRC=$(printf '%s' "$IN" | jq -r '.source // empty' 2>/dev/null)
  CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty' 2>/dev/null)
fi
[ -n "$CWD" ] || CWD="$PWD"

WARN=""
warn() { WARN="${WARN}WARNING: $1${NL}"; }

in_rebase() { [ -d "$BRAIN/.git/rebase-merge" ] || [ -d "$BRAIN/.git/rebase-apply" ]; }

# --- sync -------------------------------------------------------------------
if [ -d "$BRAIN/.git" ]; then
  if in_rebase; then
    warn "~/brain is stuck mid-rebase, nothing is syncing. Tell the user and fix it now: cd ~/brain && git status"
  else
    case "$SRC" in
      compact|clear) ;;
      *)
        git -C "$BRAIN" pull --rebase --quiet >/dev/null 2>&1 &
        P=$!
        ( sleep 15; kill "$P" 2>/dev/null ) >/dev/null 2>&1 &
        W=$!
        wait "$P" 2>/dev/null; RC=$?
        kill "$W" 2>/dev/null; wait "$W" 2>/dev/null
        if [ "$RC" -ne 0 ]; then
          if in_rebase; then
            git -C "$BRAIN" rebase --abort >/dev/null 2>&1
            warn "~/brain pull hit a conflict (rebase aborted, local copy kept). Tell the user and resolve it now: cd ~/brain && git pull --rebase"
          else
            warn "~/brain pull failed (offline, auth, or uncommitted changes). Lessons below may be out of date."
          fi
        fi
        ;;
    esac
  fi
  if [ -n "$(git -C "$BRAIN" status --porcelain 2>/dev/null | head -1)" ]; then
    warn "~/brain has uncommitted changes (another session may be mid-write; if not, commit and push)."
  fi
  AB=$(git -C "$BRAIN" rev-list --left-right --count 'HEAD...@{u}' 2>/dev/null)
  AHEAD=$(printf '%s' "$AB" | awk '{print $1}')
  BEHIND=$(printf '%s' "$AB" | awk '{print $2}')
  if [ -z "$AB" ]; then
    warn "~/brain has no upstream branch (detached HEAD?). Nothing is syncing."
  elif [ "${AHEAD:-0}" != "0" ] || [ "${BEHIND:-0}" != "0" ]; then
    warn "~/brain is out of sync with origin (ahead ${AHEAD}, behind ${BEHIND}). Fix: cd ~/brain && git pull --rebase && git push"
  fi
fi

# --- Grok auto-loaded copies (unchanged behaviour, plus lessons) -------------
if [ -d "$HOME/.grok" ] && mkdir -p "$RULES" 2>/dev/null; then
  if [ -f "$INDEX" ]; then
    { echo "# Second brain index (auto-copied from ~/brain/INDEX.md on session start)"; echo; cat "$INDEX"; } \
      > "${RULES}/01-second-brain-index.md" 2>/dev/null
  fi
  if [ -f "$LESSONS" ]; then
    { echo "# Second brain lessons (auto-copied from ~/brain/lessons.md on session start)"; echo; cat "$LESSONS"; } \
      > "${RULES}/02-second-brain-lessons.md" 2>/dev/null
  fi
fi

# --- lessons ----------------------------------------------------------------
RULE_TXT=""
if [ -f "$LESSONS" ]; then
  RULE_TXT=$(grep '^- ' "$LESSONS" 2>/dev/null)
  N=$(printf '%s\n' "$RULE_TXT" | grep -c '^- ')
  [ "${N:-0}" -gt "$MAX_RULES" ] && warn "lessons.md has ${N} rules (cap ${MAX_RULES}). Run /prune-lessons."
else
  warn "~/brain/lessons.md is missing."
fi

# --- current project's lessons ----------------------------------------------
# Match 1: a page with a "Folder: <path>" line that is a prefix of the cwd.
# Match 2: walk up from the cwd; first folder whose name equals a page name.
match_page() {
  local f p d s
  for f in "$BRAIN"/projects/*.md; do
    [ -f "$f" ] || continue
    p=$(grep -m1 '^Folder: ' "$f" 2>/dev/null | sed 's/^Folder: *//; s/[[:space:]]*$//')
    [ -n "$p" ] || continue
    p="${p/#\~/$HOME}"; p="${p%/}"
    case "$CWD/" in "$p"/*) printf '%s' "$f"; return ;; esac
  done
  d="$CWD"
  while [ -n "$d" ] && [ "$d" != "/" ] && [ "$d" != "$HOME" ] && [ "$d" != "." ]; do
    s=$(basename "$d" | tr 'A-Z _' 'a-z--')
    if [ -f "$BRAIN/projects/$s.md" ]; then printf '%s' "$BRAIN/projects/$s.md"; return; fi
    d=$(dirname "$d")
  done
}
PAGE=$(match_page 2>/dev/null)
PROJ=""
if [ -n "$PAGE" ]; then
  PL=$(awk '/^## Lessons[[:space:]]*$/{on=1; next} /^## /{on=0} on && NF' "$PAGE" 2>/dev/null | head -c 1500)
  PN=$(basename "$PAGE")
  if [ -n "$PL" ]; then
    if [ "${#PL}" -ge 1500 ]; then PL="${PL}${NL}(cut at 1500 characters; read the page for the rest)"; fi
    PROJ="== PROJECT LESSONS: projects/${PN} (matched this folder; read the full page before working) ==${NL}${PL}${NL}"
  else
    PROJ="== PROJECT PAGE: projects/${PN} matches this folder (no Lessons section yet; read the page before working) ==${NL}"
  fi
fi

# --- compact index ----------------------------------------------------------
IDX=""
if [ -f "$INDEX" ]; then
  TOP=$(grep '^- \[' "$INDEX" 2>/dev/null | grep -v '](projects/' | sed -E 's/^- \[([^]]*)\]\([^)]*\)/- \1/' | cut -c1-100)
  NAMES=$(ls "$BRAIN/projects" 2>/dev/null | sed -n 's/\.md$//p' | grep -vx README | tr '\n' ' ' | sed 's/ $//; s/ /, /g')
  IDX="== INDEX (compact; one line per page in ~/brain/INDEX.md) ==${NL}${TOP}${NL}Project pages, open ~/brain/projects/<name>.md before working on one: ${NAMES}${NL}"
fi

HEAD="SECOND BRAIN (~/brain). The lessons below are standing corrections from the user. Follow them; they outrank your defaults.${NL}"
CORE="${HEAD}${WARN}== LESSONS (~/brain/lessons.md) ==${NL}${RULE_TXT}${NL}${PROJ}"
ROOM=$(( CAP - ${#CORE} - 110 ))
if [ "${#IDX}" -gt "$ROOM" ]; then
  if [ "$ROOM" -gt 200 ]; then
    IDX="${IDX:0:$ROOM}${NL}"
  else
    IDX=""
  fi
  CORE="${HEAD}${WARN}WARNING: brain context is over ${CAP} characters, index was cut. Run /prune-lessons.${NL}== LESSONS (~/brain/lessons.md) ==${NL}${RULE_TXT}${NL}${PROJ}"
fi
OUT="${CORE}${IDX}"

if command -v jq >/dev/null 2>&1; then
  jq -n --arg ctx "$OUT" '{hookSpecificOutput:{hookEventName:"SessionStart",additionalContext:$ctx}}' 2>/dev/null \
    || printf '%s' "$OUT"
else
  printf '%s' "$OUT"
fi
exit 0
