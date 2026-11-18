#!/bin/bash
# Corrections per ISO week from ~/brain/corrections.tsv.
# corrections = new-rule + repeat + missed + unresolved. The number to drive
# to zero is "repeat".
LOG="${BRAIN_DIR:-$HOME/brain}/corrections.tsv"
[ -f "$LOG" ] || { echo "No corrections logged yet."; exit 0; }
awk -F'\t' 'NR>1 && $2!="" {
  w[$2]=1; c[$2","$5]++
} END {
  printf "%-10s %11s %7s %8s %6s %10s %11s\n","week","corrections","repeat","new-rule","missed","unresolved","false-alarm"
  n=0; for (k in w) keys[++n]=k
  for (i=1;i<=n;i++) for (j=i+1;j<=n;j++) if (keys[j]<keys[i]) {t=keys[i];keys[i]=keys[j];keys[j]=t}
  for (i=1;i<=n;i++) { k=keys[i]
    tot=c[k",new-rule"]+c[k",repeat"]+c[k",missed"]+c[k",unresolved"]
    printf "%-10s %11d %7d %8d %6d %10d %11d\n",k,tot,c[k",repeat"],c[k",new-rule"],c[k",missed"],c[k",unresolved"],c[k",false-alarm"]
  }
}' "$LOG"
echo
echo "Repeated rules (candidates to become a hook or check):"
awk -F'\t' 'NR>1 && $5=="repeat" {r[$7]++} END {for (k in r) printf "  x%d  %s\n", r[k], k}' "$LOG" | sort -rn -k1.4
exit 0
