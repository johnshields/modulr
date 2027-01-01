#!/bin/bash
# brew-pythons
# Lists Homebrew Python interpreters in descending version order.

set -euo pipefail
PREFIX="$(brew --prefix)"
for v in $(ls -d "$PREFIX"/opt/python@3.* 2>/dev/null | sed 's/.*python@//' | sort -t. -k1,1nr -k2,2nr); do
  cand="$PREFIX/opt/python@$v/bin/python$v"
  [ -x "$cand" ] && echo "$cand"
done
exit 0
