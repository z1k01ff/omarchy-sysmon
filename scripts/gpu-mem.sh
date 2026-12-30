#!/bin/sh
# Video memory per program in KiB, biggest first: "<KiB> <name>".
# Counts dedicated memory, or RAM lent to graphics on cards without their own.
# A program holds one DRM client through several descriptors, so each counts once.
cat /proc/[0-9]*/fdinfo/* 2>/dev/null | grep -qa '^drm-resident-vram' && region=vram || region='system0?'
grep -aHE "^drm-(client-id|pdev|resident-$region):" /proc/[0-9]*/fdinfo/* 2>/dev/null | awk -v region="$region" '
  {
    i = index($0, ":"); file = substr($0, 1, i - 1); $0 = substr($0, i + 1)
    split(file, p, "/"); pid[file] = p[3]
    if ($1 == "drm-client-id:") client[file] = $2
    else if ($1 == "drm-pdev:") card[file] = $2
    else size[file] = $2 * ($3 == "MiB" ? 1024 : $3 == "GiB" ? 1048576 : $3 == "KiB" ? 1 : 1 / 1024)
  }
  END {
    for (f in size) {
      key = card[f] " " client[f]
      if (key in seen) continue
      seen[key] = 1
      comm = "/proc/" pid[f] "/comm"; name = "?"
      if ((getline name < comm) < 0) continue
      close(comm)
      sum[name] += size[f]
    }
    for (n in sum) if (sum[n] >= 1) printf "%d %s\n", sum[n], n
  }' | sort -rn
