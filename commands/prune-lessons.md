---
description: Prune ~/brain/lessons.md to its caps and report repeat corrections per week
---

Prune the second brain's lessons. Never delete: anything removed from lessons.md is appended to ~/brain/lessons-archive.md with today's date.

1. Run `bash ~/brain/scripts/corrections-report.sh` and keep the output for the report.
2. Read ~/brain/lessons.md in full. Then:
   - Merge rules that say the same thing. Keep the earliest date and the highest [repeated xN].
   - Drop vague rules (no concrete trigger or no concrete action) and rules that ~/.claude/CLAUDE.md already states.
   - Move project-specific rules to that project's page under `## Lessons`.
   - Every line reads "When X, do Y, not Z. (YYYY-MM-DD)", one line, under 200 characters, plain ASCII, no client names or secrets.
3. Promote: run `grep -h -A40 '^## Lessons' ~/brain/projects/*.md` and look for the same lesson on two or more project pages. Add it to lessons.md as a global rule and leave the project copies.
4. Hold the caps: at most 30 rules in lessons.md. If over, archive the least general or least recently relevant and say which.
5. Each project page has at most one lessons heading, exactly `## Lessons`.
6. For every rule marked [repeated xN] or listed as a repeat in the report: propose one concrete hook, script check or CLAUDE.md change that would make the mistake impossible. Propose only; build nothing without the user's approval.
7. Check the result: `echo '{"source":"startup","cwd":"'$HOME'"}' | bash ~/brain/scripts/session-start-brain.sh | jq -r '.hookSpecificOutput.additionalContext' | wc -m` must be under 8000 and print no WARNING about size or rule count.
8. Commit and push ~/brain.

Report, short: rules before and after, what was merged, archived, moved and promoted, the per-week table from step 1 with the repeat column called out, and the proposals from step 6.
