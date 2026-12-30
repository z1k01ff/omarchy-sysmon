#!/bin/sh
# The machines named in ~/.ssh/config and the files it includes, one per line.
# Patterns are skipped, and so are git servers, which give no shell.
cd ~/.ssh 2>/dev/null && [ -r config ] || exit 0
files=config
for f in $(awk 'tolower($1) == "include" { $1 = ""; print }' config); do
  case $f in "~/"*) f=$HOME/${f#"~/"} ;; esac
  [ -f "$f" ] && files="$files $f"
done
# shellcheck disable=SC2086
awk '
  function flush(   i) { if (!git) for (i = 1; i <= n; i++) if (!seen[name[i]]++) print name[i]; n = 0; git = 0 }
  { sub(/=/, " "); key = tolower($1) }
  key == "host" || key == "match" { flush() }
  key == "host" {
    for (i = 2; i <= NF; i++) if ($i ~ /^[A-Za-z0-9][A-Za-z0-9._-]*$/ && length($i) <= 64) name[++n] = $i
  }
  key == "user" && $2 == "git" { git = 1 }
  (key == "host" || key == "hostname") && /github\.com|gitlab\.com|bitbucket\.org|codeberg\.org/ { git = 1 }
  END { flush() }' $files | head -n 32
