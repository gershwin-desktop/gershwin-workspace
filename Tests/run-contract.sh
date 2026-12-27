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
#   CONTRACT_FILES  only these test files of the suites, as
#                   "Contract/<Suite>/t_X.m ..."
#   CONTRACT_SHARD  only shard i of n ("i/n") of the suites' test files,
#                   cut by measured time (contract-shard.sh), so CI can run
#                   the n shards as jobs side by side
#   CONTRACT_GDB    when set, the application runs under gdb, which writes
#                   the stack of every thread to the suite's app log if the
#                   application crashes (needs gdb)
#   CONTRACT_DISPLAY  an X server to use instead of a private Xvfb; it must
#                   be one 800x600 monitor (see ci-contract-xorg.sh)
#   CONTRACT_WM     window manager to run (default: the installed one);
#                   the suites drive menus, key windows and modal panels,
#                   so they do not run without one
#
# A suite whose directory holds a file AppArguments has the application
# started with those arguments as well (Contract/Scale: -GSScaleFactor 1.5),
# for what holds only from the start, as a scale factor does.
#
# A test may restart the application (to see what a new one finds): it is
# given the executable and its arguments in WTP_APP_PATH and WTP_APP_ARGS,
# and writes the process id of the copy it started to the file named by
# WTP_APP_PIDFILE, which the script then checks and stops as its own; the
# new copy writes on in the log named by WTP_APP_LOG, and is started through
# the script named by WTP_APP_LAUNCHER when that is set (under gdb, with
# CONTRACT_GDB).
#
# A suite whose directory holds a script BeforeApp has it run with sh in
# that directory, after the home is emptied and before the application
# starts, for a session the application finds when it starts (defaults an
# earlier application wrote, a process already holding a name).  It gets a
# scratch directory as its argument and WTP_APP in the environment; the
# processes it leaves running it lists, one id a line, in the file pids of
# that directory, and they are stopped with the application.
#
# The suites create, rename and trash files in the home directory, and
# GNUstep takes that directory from the password database, not from $HOME.
# So the script runs only as a scratch account whose home holds the marker
# file .contract-scratch; CI creates one.  It empties that home before each
# suite and uses no inherited DISPLAY, only CONTRACT_DISPLAY.  Only the
# processes it started are stopped.  Needs xrandr, xdotool, xwininfo,
# dbus-daemon, tar, unzip, Xvfb unless CONTRACT_DISPLAY is set, and the
# Gershwin fonts (see run-suites.sh).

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

# One run per account: a run empties the account's home and temporary
# folder and stops its helpers, which breaks any other run on it.  A
# directory is the lock (mkdir is atomic everywhere); a lock whose run is
# gone is taken over.
lock="${TMPDIR:-/tmp}/.contract-run-$user"
while ! mkdir "$lock" 2>/dev/null; do
  holder=$(cat "$lock/pid" 2>/dev/null)
  if [ -n "$holder" ] && kill -0 "$holder" 2>/dev/null; then
    echo "FATAL: another contract run (pid $holder) uses the account $user" >&2
    exit 2
  fi
  rm -rf "$lock"
done
echo $$ >"$lock/pid"

missing=""
for tool in xrandr xdotool xwininfo xprop dbus-daemon tar unzip gnustep-tests; do
  command -v $tool >/dev/null 2>&1 || missing="$missing $tool"
done
[ -n "${CONTRACT_DISPLAY:-}" ] || command -v Xvfb >/dev/null 2>&1 || missing="$missing Xvfb"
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
beforedir=""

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
#
# Applications the suite had Workspace open (a text editor for a file, say)
# are its children and outlive it, keeping their windows and Dock tiles on
# the one X server the next suite starts on, where they take the focus and
# are listed as running applications.  They are stopped first, deepest
# first, so none is left to be adopted by init.
descendants() {  # descendants PID: all child processes, children before parents
  for c in $(pgrep -P "$1" 2>/dev/null); do
    descendants "$c"
    echo "$c"
  done
}

stop_app() {
  if [ -n "$wspid" ]; then
    for p in $(descendants "$wspid"); do
      stop "$p"
    done
  fi
  stop "$wspid"
  wspid=""
  if [ -n "$beforedir" ] && [ -f "$beforedir/pids" ]; then
    for p in $(cat "$beforedir/pids"); do
      stop "$p"
    done
  fi
  beforedir=""
  for helper in gdnc gpbs fswatcher ddbd; do
    pkill -u "$user" -x "$helper" 2>/dev/null
  done
  return 0
}

cleanup() {
  stop_app
  stop "$wmpid"
  pkill -u "$user" -x "$(basename "$wm")" 2>/dev/null
  stop "$buspid"
  stop "$xpid"
  # A test tool can start a notification server of its own as well.
  stop_app
  rm -rf "$work" "$lock"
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

# Only some files of those suites: the ones CONTRACT_FILES names, or the
# shard CONTRACT_SHARD (i/n) of contract-shard.sh.  In the private copy the
# others become links to a copy outside the suites: gnustep-tests runs only
# the plain files of a suite directory, and a test that includes another
# suite's file (Contract/Scale includes Shell's and Viewers') still finds
# it.  A suite left without a file of its own is not started.
selection=""
if [ -n "${CONTRACT_FILES:-}" ]; then
  selection=$CONTRACT_FILES
  for f in $selection; do
    case " $suites " in
      *" ${f%/*} "*) [ -f "$work/Tests/$f" ] && continue ;;
    esac
    echo "FATAL: CONTRACT_FILES names $f, which is no test file of the suites run" >&2
    exit 2
  done
elif [ -n "${CONTRACT_SHARD:-}" ]; then
  selection=$(sh "$here/contract-shard.sh" "$work/Tests" "$app" "$CONTRACT_SHARD" $suites) || exit 2
  [ -n "$selection" ] || {
    echo "contract summary: shard $CONTRACT_SHARD of the $app app has no test files"
    exit 0
  }
fi
if [ -n "$selection" ]; then
  kept=""
  for suite in $suites; do
    n=0
    for f in "$work/Tests/$suite"/*.m "$work/Tests/$suite"/*.c; do
      [ -f "$f" ] || continue
      case " $(echo $selection) " in
        *" $suite/${f##*/} "*) n=$((n + 1)) ;;
        *)
          mkdir -p "$work/unselected/$suite"
          mv "$f" "$work/unselected/$suite/"
          ln -s "$work/unselected/$suite/${f##*/}" "$f"
          ;;
      esac
    done
    [ $n -gt 0 ] && kept="$kept $suite"
  done
  suites=$kept
  echo "test files run${CONTRACT_SHARD:+ (shard $CONTRACT_SHARD)}:" $selection
fi

# A login session always has a private runtime directory.  Without one, some
# call below the application waits for the 25 s D-Bus timeout each time a
# folder of pictures is shown, which the tests read as a busy application.
mkdir -m 700 "$work/xdg"
export XDG_RUNTIME_DIR=$work/xdg

export FONTCONFIG_PATH=/System/Library/Preferences
export FONTCONFIG_FILE=$FONTCONFIG_PATH/fonts.conf

# The suites run on the one 800x600 monitor they were recorded at: a
# private Xvfb, or the server CONTRACT_DISPLAY names where Xvfb misreports
# its monitor (see ci-contract-xorg.sh).
if [ -n "${CONTRACT_DISPLAY:-}" ]; then
  export DISPLAY=$CONTRACT_DISPLAY
  server="the X server $DISPLAY"
else
  # Displays below :70 belong to people and their sessions; a private
  # server takes the first free number from :70 on.  Xvfb leaves at once
  # when the number is in use, so the next one is tried.
  num=70
  xpid=
  while [ $num -lt 200 ]; do
    Xvfb :$num -screen 0 800x600x24 -nolisten tcp 2>>"$logs/xvfb.log" &
    xpid=$!
    # Ours only when its lock names our process: another run's server on
    # the same number would answer the connection check too.
    mine() { [ "$(tr -d ' ' 2>/dev/null </tmp/.X$num-lock)" = "$xpid" ]; }
    up() { kill -0 $xpid 2>/dev/null && mine && xrandr -d :$num >/dev/null 2>&1; }
    gone() { ! kill -0 $xpid 2>/dev/null; }
    started() { up || gone; }
    wait_for 20 started
    up && break
    kill $xpid 2>/dev/null; wait $xpid 2>/dev/null
    xpid=
    num=$((num + 1))
  done
  [ -n "$xpid" ] || { echo "FATAL: no free display from :70 to :199 for Xvfb" >&2; exit 1; }
  export DISPLAY=:$num
  server="Xvfb $DISPLAY"
fi
xrandr --listmonitors | grep -q ' 800/[0-9]*x600/[0-9]*+0+0 ' || {
  echo "FATAL: $server is not one 800x600 monitor:" >&2
  xrandr --verbose >&2
  exit 1
}

DBUS_SESSION_BUS_ADDRESS=unix:path=$work/bus
export DBUS_SESSION_BUS_ADDRESS
# The system's daemon needs the system's libdbus; where libminibus stands in
# for it in the GNUstep library path, the daemon cannot start with that path.
LD_LIBRARY_PATH= dbus-daemon --session --nofork --address="$DBUS_SESSION_BUS_ADDRESS" \
  >"$logs/dbus.log" 2>&1 &
buspid=$!
have_bus() { [ -S "$work/bus" ]; }
wait_for 10 have_bus || { echo "FATAL: the session bus did not start" >&2; exit 1; }

# The message port name server keeps its names, and the lock guarding
# them, here.  GNUstep breaks that lock only once it is 15 s old, so a run
# killed while holding it would leave the window manager of the next run,
# started within those seconds, unable to register.  It is cleared only
# while nothing of the scratch account runs.
clear_names() {
  rm -rf "${TMPDIR:-/tmp}/GNUstepSecure$(id -u)"
}

# The window manager runs as the scratch account too, so it reads and
# writes the home and the names that every suite starts without.  Emptying
# them under a running window manager made it raise and quit, so each
# suite gets a window manager of its own, started after the home is fresh.
# The copy of itself it starts to draw the desktop picture goes with it.
wmname=$(basename "$wm")
stop_wm() {
  stop "$wmpid"
  wmpid=""
  pkill -u "$user" -x "$wmname" 2>/dev/null
  xprop -root -remove _NET_SUPPORTING_WM_CHECK 2>/dev/null
  return 0
}
have_wm() { xprop -root _NET_SUPPORTING_WM_CHECK 2>/dev/null | grep -q 'window id'; }
start_wm() {
  echo "== window manager for $1" >>"$logs/wm.log"
  "$wm" >>"$logs/wm.log" 2>&1 &
  wmpid=$!
  wait_for 30 have_wm || { echo "FATAL: the window manager did not start" >&2; tail -n 20 "$logs/wm.log"; exit 1; }
}
: >"$logs/wm.log"

echo "gershwin-workspace contract suites, $(uname -s), $app app on $server"

have_desktop() {
  xwininfo -root -tree 2>/dev/null | grep -q '"Desktop":'
}

# A home as the A/B sessions start with: empty but for the marker, and
# no names left by the last suite.
fresh_home() {
  find "$home" -mindepth 1 -maxdepth 1 ! -name .contract-scratch -exec rm -rf {} +
  clear_names
}

# Under gdb the stacks of all threads follow the crash.
died_lines=30
[ -n "${CONTRACT_GDB:-}" ] && died_lines=400

# WorkspaceNext writes each second-long stall of its main thread to its log,
# with the stack it was stuck in (S-SHELL-350); the old application has no
# such watch and is started as before.
watch=""
[ "$app" = new ] && watch="-GWStallWatch YES"

# stalls LOG: the stall reports in an application log, each with its stack.
stalls() {
  awk '/Stall watch:/ { n = 70; print; next } n > 0 && /^ *[0-9]+ / { n--; print; next } { n = 0 }' "$1"
}

# running PID: the process runs.  A copy a test restarted is no child of
# this script once that test ended, so when it ends it is left a zombie that
# nobody reaps where init reaps nothing (a CI container), and kill -0 still
# finds it.
running() {
  case "$(ps -o stat= -p "$1" 2>/dev/null)" in
    "" | Z*) return 1 ;;
  esac
  return 0
}

# Under gdb a copy that a test restarts runs under gdb as well, so its
# crash leaves the stacks in the log too.
cat >"$work/app-under-gdb.sh" <<'GDB'
exec gdb -q -batch -ex 'set debuginfod enabled off' -ex 'handle all nostop noprint pass' \
  -ex 'handle SIGSEGV SIGBUS SIGABRT SIGILL SIGFPE stop print' -ex run -ex 'thread apply all bt 25' \
  --args "$@" </dev/null
GDB
launcher=""
[ -n "${CONTRACT_GDB:-}" ] && launcher="$work/app-under-gdb.sh"

failed=""
for suite in $suites; do
  name=$(echo "$suite" | tr / -)
  echo "== $suite"
  stop_app
  stop_wm
  fresh_home
  start_wm "$suite"
  # Words only: the file holds options such as -GSScaleFactor 1.5.
  appargs=""
  [ -f "$work/Tests/$suite/AppArguments" ] && appargs=$(cat "$work/Tests/$suite/AppArguments")
  if [ -f "$work/Tests/$suite/BeforeApp" ]; then
    beforedir=$work/before-$name
    mkdir -p "$beforedir"
    (cd "$work/Tests/$suite" && WTP_APP=$app sh ./BeforeApp "$beforedir") \
      >"$logs/$name-before.log" 2>&1 ||
      echo "WARNING: $suite: BeforeApp failed, see $logs/$name-before.log"
  fi
  if [ -n "$launcher" ]; then
    # A crash in CI leaves no core to look at afterwards, so the stacks are
    # taken while the process is still there.
    sh "$launcher" "$ws" -d $watch $appargs >"$logs/$name-app.log" 2>&1 &
  else
    "$ws" -d $watch $appargs >"$logs/$name-app.log" 2>&1 &
  fi
  wspid=$!
  if ! wait_for 60 have_desktop; then
    echo "FAIL: $suite: the application shows no Desktop window"
    tail -n 30 "$logs/$name-app.log"
    failed="$failed $suite"
    continue
  fi
  status=0
  pidfile=$work/app-$name.pid
  (cd "$work/Tests" &&
    WTP_APP=$app WTP_APP_NAME=$(basename "$ws") WTP_DISPLAY=$DISPLAY WTP_USER=$user WTP_HOME=$home \
      WTP_APP_PATH=$ws WTP_APP_ARGS="-d $watch $appargs" WTP_APP_PIDFILE=$pidfile \
      WTP_APP_LAUNCHER=$launcher \
      WTP_APP_LOG="$logs/$name-app.log" \
      gnustep-tests --sequential "$suite") >"$logs/$name.out" 2>&1 || status=$?
  # A test restarted the application: the copy it started is the one to
  # check and to stop.
  if [ -s "$pidfile" ]; then
    wspid=$(cat "$pidfile")
  fi
  for f in tests.log tests.sum; do
    cp "$work/Tests/$f" "$logs/$name-$f" 2>/dev/null
  done
  sed -n '/^ *[0-9][0-9]* [A-Z][a-z]/p' "$logs/$name.out"
  if [ $status -ne 0 ] || ! running "$wspid"; then
    failed="$failed $suite"
    grep -B 2 -A 12 '^Failed \|^Uncaught\|aborted without\|error:' "$logs/$name-tests.log" | head -n 200
    running "$wspid" || { echo "the application died:"; tail -n "$died_lines" "$logs/$name-app.log"; }
    # A test that waited in vain may have met a stuck main thread.
    if [ -n "$(stalls "$logs/$name-app.log")" ]; then
      echo "the application's main thread stalled:"
      stalls "$logs/$name-app.log" | head -n 400
    fi
  fi
done

echo
if [ -n "$failed" ]; then
  echo "contract summary: failed:$failed (logs in $logs)"
  exit 1
fi
echo "contract summary: all suites passed (logs in $logs)"
