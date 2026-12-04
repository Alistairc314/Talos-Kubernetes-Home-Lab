#!/usr/bin/env bash
# Fails if any staged added line contains a term from the private blocklist.
f="$HOME/Homelab/private/blocklist.txt"
if [ ! -f "$f" ]; then
  echo "blocklist missing at $f"
  exit 1
fi
if git diff --cached -U0 | grep -E '^\+' | grep -vE '^\+\+\+' | grep -iF -f "$f"; then
  echo "BLOCKED - private term in staged changes"
  exit 1
fi
exit 0
