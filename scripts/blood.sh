#!/bin/bash
# Runs Blood 0.0.28 on this checkout: scripts/blood.sh test cli
# On Windows the compiler runs inside WSL, over a copy on its own disk.
set -euo pipefail
BLOOD_VERSION=0.0.28
case "$(uname -s)" in MINGW*|MSYS*)
  root="$(cd "$(dirname "$0")/.." && pwd)"
  exec env -i SYSTEMROOT='C:\Windows' MSYS_NO_PATHCONV=1 /c/Windows/System32/wsl.exe -d Ubuntu -- env PATH=/usr/local/bin:/usr/bin:/bin bash "/mnt$root/scripts/blood.sh" "$@" ;;
esac
src="$(cd "$(dirname "$0")/.." && pwd)"
blood="$HOME/.blood/toolchains/v$BLOOD_VERSION/blood"
[ -x "$blood" ] || blood=blood
case "$src" in
  /mnt/*)
    tree="$HOME/restorecheck-build/tree"; mkdir -p "$tree"
    rsync -a --delete --exclude=/target --exclude=/dist --exclude=/node_modules --exclude=.git "$src/" "$tree/"
    cd "$tree" ;;
  *) tree="$src"; cd "$src" ;;
esac
store=(--db "$HOME/.cache/restorecheck-store"); [ "$1" != pkg ] || store=()
mkdir -p "$HOME/.cache"
status=0; "$blood" "${store[@]}" "$@" || status=$?
# generated files and binaries go back to the checkout
if [ "$tree" != "$src" ]; then
  for f in package.lock cli/package.lock; do [ ! -f "$tree/$f" ] || cp "$tree/$f" "$src/$f"; done
  [ ! -d "$tree/target" ] || rsync -a "$tree/target/" "$src/target/"
  [ "$1 $2" != "run rc_site.main" ] || rsync -a --delete "$tree/dist/" "$src/dist/"
fi
exit $status
