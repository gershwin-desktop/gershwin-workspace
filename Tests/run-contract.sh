#!/bin/sh
#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# CI entry point for the contract suites (Tests/Contract, see its README):
# black-box tests that drive a running Workspace over the test protocol.
# For each suite it starts the application under test, with -d, on a
# private Xvfb with its own session bus and window manager, runs the suite
# with gnustep-tests and stops the application again, so no suite sees what
# an earlier one left behind.  Prints a summary and exits non-zero when a
# test, file or build failed.
#
#   sh Tests/run-contract.sh                  every suite under Contract/
#   sh Tests/run-contract.sh Contract/Smoke   only the suites named
#
# Environment:
#   CONTRACT_WS     executable under test (default: the installed Workspace)
#   CONTRACT_APP    which application that is, "old" or "new" (default old);
#                   the tests report a pinned bug of the old one as a dashed
#                   hope, see Contract/WTPExpect.h
#   CONTRACT_KEEP   directory for the logs (default: a fresh temp dir)
#   CONTRACT_WM     window manager to run (default: the installed one);
#                   the suites drive menus, key windows and modal panels,
#                   so they do not run without one
#
# The suites create, rename and trash files in the home directory, and
# GNUstep takes that directory from the password database, not from $HOME.
# So the script runs only as a scratch account whose home holds the marker
# file .contract-scratch; CI creates one.  It empties that home before each
# suite and never uses an inherited DISPLAY.  Only the processes it started
# are stopped.  Needs Xvfb, xdotool, xwininfo, dbus-daemon, tar, unzip and
# the Gershwin fonts (see run-suites.sh).

here=$(cd "$(dirname "$0")" && pwd)

unset DISPLAY

[ -r "${GNUSTEP_MAKEFILES:-/System/Library/Makefiles}/GNUstep.sh" ] || {
  echo "FATAL: GNUstep.sh not found; install the Gershwin stack first" >&2
  exit 1
}
. "${GNUSTEP_MAKEFILES:-/System/Library/Makefiles}/GNUstep.sh"

# GNUstep.sh reads unset variables, so -u only starts here.
set -u

ws=${CONTRACT_WS:-/System/Applications/Workspace.app/Workspace}
app=${CONTRACT_APP:-old}
wm=${CONTRACT_WM:-/System/Library/Tools/WindowManager}

user=$(id -un)
home=$(getent passwd "$user" | cut -d: -f6)
[ -n "$home" ] && [ -f "$home/.contract-scratch" ] || {
  echo "FATAL: the home of $user ($home) has no .contract-scratch marker;" \
    "run this as a scratch account, the suites change files in its home" >&2
  exit 2
}

missing=""
for tool in Xvfb xrandr xdotool xwininfo xprop dbus-daemon tar unzip gnustep-tests; do
  command -v $tool >/dev/null 2>&1 || missing="$missing $tool"
done
[ -z "$missing" ] || { echo "FATAL: not installed:$missing" >&2; exit 2; }
[ -x "$ws" ] || { echo "FATAL: no executable at $ws" >&2; exit 2; }
[ -x "$wm" ] || { echo "FATAL: no window manager at $wm" >&2; exit 2; }

work=$(mktemp -d "${TMPDIR:-/tmp}/contract.XXXXXX") || exit 1
logs=${CONTRACT_KEEP:-$work/logs}
mkdir -p "$logs"

xpid=""
buspid=""
wmpid=""
wspid=""

# stop PID: TERM, then KILL if it hangs; only ever called with our own pids.
stop() {
  [ -n "$1" ] || return 0
  kill "$1" 2>/dev/null
  i=0
  while [ $i -lt 25 ] && kill -0 "$1" 2>/dev/null; do sleep 0.2; i=$((i + 1)); done
  kill -9 "$1" 2>/dev/null
  return 0
}

# The helpers the application starts (notification and pasteboard servers,
# file watcher, metadata daemon) outlive it and would serve the next suite
# from the last one's home; the scratch account runs nothing else.
stop_app() {
  stop "$wspid"
  wspid=""
  for helper in gdnc gpbs fswatcher ddbd; do
    pkill -u "$user" -x "$helper" 2>/dev/null
  done
  return 0
}

cleanup() {
  stop_app
  stop "$wmpid"
  stop "$buspid"
  stop "$xpid"
  # A test tool can start a notification server of its own as well.
  stop_app
  rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

wait_for() {  # wait_for SECONDS COMMAND...
  t=$(($1 * 5)); shift
  i=0
  while [ $i -lt $t ]; do "$@" && return 0; sleep 0.2; i=$((i + 1)); done
  return 1
}

# The suites as the A/B runner builds them (Tools/ab/run): a private copy,
# so the checkout stays clean, with the plain files of Tests/ and Contract/
# they include and the shared fixtures.
mkdir -p "$work/Tests"
find "$here" -maxdepth 1 -type f ! -name 'tests.*' -exec cp {} "$work/Tests" \;
(cd "$here" && tar -cf - --exclude obj --exclude 'tests.log' --exclude 'tests.sum' Contract) |
  (cd "$work/Tests" && tar -xf -)
ln -s "$here/Fixtures" "$work/Tests/Fixtures"

suites="$*"
if [ -z "$suites" ]; then
  for marker in "$work"/Tests/Contract/*/TestInfo; do
    d=${marker%/TestInfo}
    suites="$suites Contract/${d##*/}"
  done
fi
[ -n "$suites" ] || { echo "FATAL: no suites found" >&2; exit 1; }

# A login session always has a private runtime directory.  Without one, some
# call below the application waits for the 25 s D-Bus timeout each time a
# folder of pictures is shown, which the tests read as a busy application.
mkdir -m 700 "$work/xdg"
export XDG_RUNTIME_DIR=$work/xdg

export FONTCONFIG_PATH=/System/Library/Preferences
export FONTCONFIG_FILE=$FONTCONFIG_PATH/fonts.conf

# The screen size every contract result so far was recorded at.
dfile=$work/display
Xvfb -displayfd 3 -screen 0 800x600x24 -nolisten tcp 3>"$dfile" 2>"$logs/xvfb.log" &
xpid=$!
reported() { [ -s "$dfile" ]; }
wait_for 20 reported || { echo "FATAL: Xvfb did not report a display" >&2; exit 1; }
num=$(head -n 1 "$dfile")
export DISPLAY=:$num

# The suites run on the one 800x600 monitor they were recorded at.  Xvfb on
# Arch lights its only output with a 1280x1024 mode, the only one it offers,
# on this 800x600 screen, and the toolkit and the desktop then lay out for a
# monitor larger than the screen: that output is given the screen's size.
one_monitor() {
  xrandr --listmonitors | grep -q ' 800/[0-9]*x600/[0-9]*+0+0 '
}
xrandr >>"$logs/xvfb.log" 2>&1
if ! one_monitor; then
  output=$(xrandr | awk '/ connected/ { print $1; exit }')
  xrandr --newmode contract800x600 40.00 800 840 968 1056 600 601 605 628 \
    >>"$logs/xvfb.log" 2>&1
  xrandr --addmode "$output" contract800x600 >>"$logs/xvfb.log" 2>&1
  xrandr --output "$output" --mode contract800x600 >>"$logs/xvfb.log" 2>&1
fi
one_monitor || {
  echo "FATAL: Xvfb does not report one 800x600 monitor:" >&2
  cat "$logs/xvfb.log" >&2
  xrandr --verbose >&2
  exit 1
}

DBUS_SESSION_BUS_ADDRESS=unix:path=$work/bus
export DBUS_SESSION_BUS_ADDRESS
dbus-daemon --session --nofork --address="$DBUS_SESSION_BUS_ADDRESS" >"$logs/dbus.log" 2>&1 &
buspid=$!
have_bus() { [ -S "$work/bus" ]; }
wait_for 10 have_bus || { echo "FATAL: the session bus did not start" >&2; exit 1; }

# The message port name server keeps its names, and the lock guarding
# them, here.  GNUstep breaks that lock only once it is 15 s old, so a run
# killed while holding it would leave the window manager of the next run,
# started within those seconds, unable to register.  Nothing of the
# scratch account runs yet, so whatever is here is left over.
clear_names() {
  rm -rf "${TMPDIR:-/tmp}/GNUstepSecure$(id -u)"
}
clear_names

"$wm" >"$logs/wm.log" 2>&1 &
wmpid=$!
have_wm() { xprop -root _NET_SUPPORTING_WM_CHECK 2>/dev/null | grep -q 'window id'; }
wait_for 30 have_wm || { echo "FATAL: the window manager did not start" >&2; tail -n 20 "$logs/wm.log"; exit 1; }

echo "gershwin-workspace contract suites, $(uname -s), $app app on Xvfb $DISPLAY"

have_desktop() {
  xwininfo -root -tree 2>/dev/null | grep -q '"Desktop":'
}

# A home as the A/B sessions start with: empty but for the marker, and
# no names left by the last suite's application.
fresh_home() {
  find "$home" -mindepth 1 -maxdepth 1 ! -name .contract-scratch -exec rm -rf {} +
  clear_names
}

failed=""
for suite in $suites; do
  name=$(echo "$suite" | tr / -)
  echo "== $suite"
  stop_app
  fresh_home
  "$ws" -d >"$logs/$name-app.log" 2>&1 &
  wspid=$!
  if ! wait_for 60 have_desktop; then
    echo "FAIL: $suite: the application shows no Desktop window"
    tail -n 30 "$logs/$name-app.log"
    failed="$failed $suite"
    continue
  fi
  status=0
  (cd "$work/Tests" &&
    WTP_APP=$app WTP_APP_NAME=$(basename "$ws") WTP_DISPLAY=$DISPLAY WTP_USER=$user WTP_HOME=$home \
      gnustep-tests --sequential "$suite") >"$logs/$name.out" 2>&1 || status=$?
  for f in tests.log tests.sum; do
    cp "$work/Tests/$f" "$logs/$name-$f" 2>/dev/null
  done
  sed -n '/^ *[0-9][0-9]* [A-Z][a-z]/p' "$logs/$name.out"
  if [ $status -ne 0 ] || ! kill -0 "$wspid" 2>/dev/null; then
    failed="$failed $suite"
    grep -B 2 -A 12 '^Failed \|^Uncaught\|aborted without\|error:' "$logs/$name-tests.log" | head -n 200
    kill -0 "$wspid" 2>/dev/null || { echo "the application died:"; tail -n 30 "$logs/$name-app.log"; }
  fi
done

echo
if [ -n "$failed" ]; then
  echo "contract summary: failed:$failed (logs in $logs)"
  exit 1
fi
echo "contract summary: all suites passed (logs in $logs)"
