#!/bin/sh
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
#
# Several files opened together with an application that does not run yet
# must all arrive, in order, even when the application takes seconds to
# register its connection; an X11 program that never connects still comes
# forward at once.
#
# Drives a Workspace that already runs as the current user on $DISPLAY,
# with a window manager.  Run it as a scratch account only: it puts two
# applications into ~/Applications and stops the programs it had opened.
#
#   sh Tests/Workspace/open_files_slow_app.sh [workspace-log]
#
# With the Workspace log given, it also checks that nothing was given up.
# Needs xdotool, xprop and xterm.

wslog=${1:-}
here=$(cd "$(dirname "$0")/.." && pwd)
fix=$here/Fixtures/SlowOpen
. "${GNUSTEP_MAKEFILES:-/System/Library/Makefiles}/GNUstep.sh"
fails=0
me=$(id -u)

check() { # description, expected, actual
  if [ "$2" = "$3" ]; then echo "Passed test: $1"
  else echo "Failed test: $1 (expected '$2', got '$3')"; fails=$((fails + 1)); fi
}

wait_for() { # seconds, command...
  t=$(($1 * 5)); shift
  i=0
  while [ $i -lt $t ]; do "$@" && return 0; sleep 0.2; i=$((i + 1)); done
  return 1
}

[ -n "${DISPLAY:-}" ] || { echo "FATAL: no DISPLAY"; exit 2; }
build=$(mktemp -d "${TMPDIR:-/tmp}/slowopen-build.XXXXXX")
cp "$fix"/GNUmakefile "$fix"/*.m "$fix"/*.plist "$build"/
(cd "$build" && gmake messages=no >/dev/null) || { echo "FATAL: the fixture did not build"; exit 2; }
ow=$build/obj/OpenWith
"$ow" -check yes || { echo "FATAL: no Workspace answers"; exit 2; }

apps=$HOME/Applications
docs=$(mktemp -d "$HOME/slowopen.XXXXXX")
log=$HOME/SlowOpen.log
mkdir -p "$apps"
rm -rf "$apps/SlowOpen.app" "$apps/SlowX11.app"
cp -R "$build/SlowOpen.app" "$apps/"

# An X11 program in a wrapper bundle, as the ones in /System/Applications.
mkdir -p "$apps/SlowX11.app/Resources"
cat >"$apps/SlowX11.app/Resources/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>SlowX11</string>
  <key>CFBundleName</key>
  <string>SlowX11</string>
</dict>
</plist>
EOF
cat >"$apps/SlowX11.app/SlowX11" <<'EOF'
#!/bin/sh
exec xterm -class SlowX11 -title SlowX11 -e sleep 601
EOF
chmod +x "$apps/SlowX11.app/SlowX11"
# The application list is not refreshed: Workspace meets the applications
# as newly installed ones.

# The programs quit by themselves: Workspace reports one that is killed.
cleanup() {
  stop_slowopen
  for p in $(pgrep -u "$me" -f '^sleep 601$'); do
    kill "$p" 2>/dev/null
  done
  rm -rf "$apps/SlowOpen.app" "$apps/SlowX11.app" "$docs" "$log" "$build"
  make_services >/dev/null 2>&1
}
slowopen_gone() { ! pgrep -u "$me" -x SlowOpen >/dev/null; }
stop_slowopen() {
  slowopen_gone && return 0
  : >"$docs/quit.slowopen"
  "$ow" SlowOpen "$docs/quit.slowopen" >/dev/null
  if ! wait_for 10 slowopen_gone; then
    for p in $(pgrep -u "$me" -x SlowOpen); do kill "$p"; done
    wait_for 5 slowopen_gone
  fi
  sleep 1 # Workspace notices the termination
}
trap cleanup EXIT
lines() { [ -f "$log" ] && [ "$(wc -l <"$log")" -ge "$1" ]; }
have3() { lines 3; }
have6() { lines 6; }

for n in one two three four five six; do : >"$docs/$n.slowopen"; done

# Opened together while SlowOpen does not run: the first starts it, the
# others come while it still sleeps before registering its connection.
stop_slowopen
rm -f "$log"
"$ow" SlowOpen "$docs/one.slowopen" "$docs/two.slowopen" "$docs/three.slowopen" >/dev/null
wait_for 20 have3
check "three files opened with a starting application all arrive, in order" \
  "open $docs/one.slowopen|open $docs/two.slowopen|open $docs/three.slowopen" \
  "$(paste -sd'|' "$log" 2>/dev/null)"

# Once it runs, files go straight to it.
"$ow" SlowOpen "$docs/four.slowopen" "$docs/five.slowopen" "$docs/six.slowopen" >/dev/null
wait_for 10 have6
check "files for the running application follow, in order" \
  "open $docs/four.slowopen|open $docs/five.slowopen|open $docs/six.slowopen" \
  "$(tail -n 3 "$log" 2>/dev/null | paste -sd'|')"

# Temporary files take the same way.  The one an application is started
# with reaches it as a file to open (libs-gui), the others as temporary
# files; it removes them.
stop_slowopen
rm -f "$log"
for n in t1 t2 t3; do : >"$docs/$n.slowopen"; done
"$ow" -temp "$docs/t1.slowopen" "$docs/t2.slowopen" "$docs/t3.slowopen" >/dev/null
wait_for 20 have3
check "three temporary files opened with a starting application all arrive, in order" \
  "$docs/t1.slowopen|$docs/t2.slowopen|$docs/t3.slowopen" \
  "$(awk '{ print $2 }' "$log" 2>/dev/null | paste -sd'|')"
check "the ones after the first as temporary files" "openTemp|openTemp" \
  "$(tail -n 2 "$log" 2>/dev/null | awk '{ print $1 }' | paste -sd'|')"
stop_slowopen

# An X11 program never connects: it is not waited for but comes forward.
x11_window() { xdotool search --class SlowX11 2>/dev/null | head -n 1; }
x11_up() { [ -n "$(x11_window)" ]; }
"$ow" SlowX11 "$docs/one.slowopen" >/dev/null
if wait_for 20 x11_up; then
  win=$(x11_window)
  xdotool windowminimize "$win"
  sleep 1
  secs=$("$ow" SlowX11 "$docs/two.slowopen" | awk '{ print $3 }')
  check "a file for a running X11 program returns at once" yes \
    "$(awk -v s="$secs" 'BEGIN { print (s != "" && s < 1.5) ? "yes" : "no" }')"
  sleep 1
  check "the X11 program comes forward" "$win" "$(xdotool getactivewindow 2>/dev/null)"
else
  check "the X11 program starts" yes no
fi

if [ -n "$wslog" ]; then
  check "Workspace gave nothing up" 0 "$(grep -c 'could not open' "$wslog")"
fi

[ $fails -eq 0 ] && echo "All OK" || echo "$fails failed"
[ $fails -eq 0 ]
