#!/usr/bin/env bash
# Runs sampcmd.exe against a stand-in game and checks the module paths it logs.
#
#   test/smoke.sh [path/to/sampcmd.exe [fixtures-dir]]
#   test/smoke.sh --fixtures DIR      only build the stand-in game into DIR
#
# Natively on Windows (Git Bash or MSYS2); elsewhere under Wine, in a throwaway
# prefix of its own. Without a fixtures dir it builds them with the 32-bit
# MinGW compiler.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

build_fixtures() {  # dir
  local cc=gcc
  command -v i686-w64-mingw32-gcc >/dev/null 2>&1 && cc=i686-w64-mingw32-gcc
  mkdir -p "$1/game/sub" "$1/other"
  $cc -O1 -o "$1/game/target.exe" "$here/smoke/target.c"
  $cc -shared -o "$1/game/samp.dll" "$here/smoke/dll.c"
  $cc -shared -o "$1/game/sub/insub.dll" "$here/smoke/dll.c"
  $cc -shared -o "$1/other/stray.dll" "$here/smoke/dll.c"
  cp "$1/other/stray.dll" "$1/other/injected.dll"
}

if [[ "${1:-}" == --fixtures ]]; then
  build_fixtures "${2:?--fixtures needs a directory}"
  exit 0
fi

exe="$(realpath "${1:-$here/../build/sampcmd.exe}")"
work="$(mktemp -d "${TMPDIR:-/tmp}/sampcmd-smoke.XXXXXX")"
trap 'rm -rf "$work"' EXIT

case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) native=1 ;;
  *) native=0 ;;
esac

if [[ -n "${2:-}" ]]; then cp -r "$2/game" "$2/other" "$work/"
else build_fixtures "$work"; fi
game="$work/game"; other="$work/other"
cp "$exe" "$game/sampcmd.exe"

if (( native )); then
  winpath() { cygpath -w "$1"; }
  run() { (cd "$game" && ./sampcmd.exe "$@"); }
else
  export WINEPREFIX="$work/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml="
  winpath() { winepath -w "$1" 2>/dev/null; }
  run() { (cd "$game" && wine ./sampcmd.exe "$@"); }
  wine wineboot -i >/dev/null 2>&1 || true
fi

injected="$(winpath "$other/injected.dll")"
common=(--console --exe target.exe --dll "$injected" --no-host-cache)
fail=0

check() {  # log, description, extended regex
  if grep -Eq -- "$3" "$1"; then echo "ok   - $2"
  else echo "FAIL - $2"; echo "       wanted /$3/ in $(basename "$1")"; fail=1; fi
}

# The injected DLL comes from outside the game folder: its full path, ending
# in other\injected.dll, never .\ .
full_injected='injected\.dll +@ 0x[0-9a-f]{8} +(0x[0-9a-f]{7}|size \?) +[A-Za-z]:\\.*\\other\\injected\.dll'

echo "# --monitor: a crash"
log="$game/monitor.log"
set +e; run "${common[@]}" --monitor --verbose --no-dump --no-crash-dialog --log "$(winpath "$log")" -- crash; rc=$?; set -e
echo "sampcmd exit code $rc"
[[ $rc -ne 0 ]] || { echo "FAIL - a crash should not exit 0"; fail=1; }
check "$log" "load line: target.exe in the game folder"    'module loaded : target\.exe +@ .* \.\\target\.exe$'
check "$log" "load line: a subfolder module as .\\sub\\"   'module loaded : insub\.dll +@ .* \.\\sub\\insub\.dll$'
check "$log" "load line: the injected DLL in full"          "module loaded : $full_injected"
check "$log" "load line: a module from ..\\other in full"   'module loaded : stray\.dll +@ .* [A-Za-z]:\\.*\\other\\stray\.dll$'
check "$log" "crash table logged"                           'modules at the fault: [0-9]+'
check "$log" "crash table: samp.dll in the game folder"     'INFO +samp\.dll +@ 0x[0-9a-f]{8} +0x[0-9a-f]{7} +\.\\samp\.dll$'
check "$log" "crash table: the injected DLL in full"        "INFO +$full_injected"
check "$log" "the fault is named"                           'unhandled 0xc0000005 .* at target\.exe\+0x'

echo "# watchdog: no debugger, the game stays up"
log="$game/watch.log"
set +e; run "${common[@]}" --grace 2 --log "$(winpath "$log")" -- stay 5; rc=$?; set -e
echo "sampcmd exit code $rc"
[[ $rc -eq 0 ]] || { echo "FAIL - a healthy launch should exit 0"; fail=1; }
check "$log" "module list logged by the watchdog"          'modules at [0-9]+ ms: [0-9]+'
check "$log" "watchdog: target.exe in the game folder"     'INFO +target\.exe +@ .* \.\\target\.exe$'
check "$log" "watchdog: a subfolder module as .\\sub\\"    'INFO +insub\.dll +@ .* \.\\sub\\insub\.dll$'
check "$log" "watchdog: the injected DLL in full"          "INFO +$full_injected"
sleep 4   # let the stand-in exit before its folder goes

echo "# --env: set over the parent's value, and removed"
log="$game/env.log"
rm -f "$game/env.txt"
export SAMPCMD_SMOKE_SET=parent SAMPCMD_SMOKE_GONE=parent
set +e; run "${common[@]}" --grace 0 --env SAMPCMD_SMOKE_SET=child --env=SAMPCMD_SMOKE_GONE= \
  --log "$(winpath "$log")" -- env SAMPCMD_SMOKE_SET SAMPCMD_SMOKE_GONE; rc=$?; set -e
unset SAMPCMD_SMOKE_SET SAMPCMD_SMOKE_GONE
for _ in 1 2 3 4 5 6 7 8 9 10; do [[ -s "$game/env.txt" ]] && break; sleep 0.5; done
echo "sampcmd exit code $rc"
check "$log" "env logged"                                  'env +: SAMPCMD_SMOKE_SET=child$'
check "$log" "a removal logged"                            'env +: SAMPCMD_SMOKE_GONE=\(removed\)$'
touch "$game/env.txt"
check "$game/env.txt" "the game gets the value, not the parent's" '^SAMPCMD_SMOKE_SET=child'
check "$game/env.txt" "NAME= removes it"                   '^SAMPCMD_SMOKE_GONE=\(unset\)'

if (( fail )); then
  echo "--- monitor.log ---"; cat "$game/monitor.log" || true
  echo "--- watch.log ---"; cat "$game/watch.log" || true
  exit 1
fi
echo "all checks passed"
