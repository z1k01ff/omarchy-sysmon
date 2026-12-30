#!/bin/sh
# Hungriest programs, processes of the same name together:
# "pc <% of one core> <processes> <name>" and "pm <KiB> <processes> <name>".
# CPU is the second round of top, a reading of now rather than since start.
LC_ALL=C top -b -n 2 -d 1 -w 512 | awk '
  /^top -/ { n++ }
  n == 2 && $1 ~ /^[0-9]+$/ && $9 + 0 > 0 {
    name = $12; for (i = 13; i <= NF; i++) name = name " " $i
    c[name] += $9; k[name]++
  }
  END { for (x in c) printf "pc %.1f %d %s\n", c[x], k[x], x }' | sort -k2 -rn | head -5
ps -eo rss=,comm= | awk '
  { r = $1; $1 = ""; sub(/^ /, ""); a[$0] += r; c[$0]++ }
  END { for (x in a) printf "pm %d %d %s\n", a[x], c[x], x }' | sort -k2 -rn | head -5
