#!/bin/sh
# run-repro.sh - drive XDND drags from dragsource over droptarget.
#
# Usage: ./run-repro.sh [rounds]
#
# Builds nothing: run "make" first.  Needs xdotool and xwininfo, and an X
# display (an Xvfb is started on :99 when DISPLAY is unset or unreachable).
#
# Environment:
#   NSZombieEnabled=YES  report messages sent to freed objects instead of
#                        (or before) crashing
#   SLOW_GPBS=1          run gpbs under strace with a 15 ms delay on each
#                        write, to widen the race window the way a busy
#                        pasteboard server or a loaded machine does
#   TARGET_ARGS          extra arguments for droptarget, for example
#                        "-GSBackend libgnustep-patched"
#   TARGET_WRAP          command to run droptarget under, for example
#                        "gdb -q -batch -ex run -ex bt --args"
#
# SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
ROUNDS=${1:-5}
HERE=$(cd "$(dirname "$0")" && pwd)
LOG=${LOG:-$HERE/target.log}

if [ -z "$DISPLAY" ] || ! xdpyinfo >/dev/null 2>&1; then
  export DISPLAY=:99
  if ! xdpyinfo >/dev/null 2>&1; then
    Xvfb "$DISPLAY" -screen 0 1024x768x24 >/dev/null 2>&1 &
    sleep 2
  fi
fi

if [ -n "$SLOW_GPBS" ]; then
  pkill -x gpbs
  sleep 0.5
  strace -f -qq -o /dev/null -e trace=sendmsg,sendto,write \
    -e inject=sendmsg,sendto,write:delay_enter=15000 \
    gpbs --no-fork >/dev/null 2>&1 &
  GPBS=$!
  sleep 1
fi

"$HERE/obj/dragsource" >"$HERE/source.log" 2>&1 &
SRC=$!
${TARGET_WRAP} "$HERE/obj/droptarget" ${TARGET_ARGS} >"$LOG" 2>&1 &
TGT=$!
sleep 4

centre() {
  xwininfo -name "$1" | awk '/Absolute upper-left X/ {x=$4} /Absolute upper-left Y/ {y=$4}
    /Width:/ {w=$2} /Height:/ {h=$2} END {print int(x+w/2), int(y+h/2)}'
}
set -- $(centre "Drag Source"); SX=$1; SY=$2
set -- $(centre "Drop A"); AX=$1; AY=$2
set -- $(centre "Drop B"); BX=$1; BY=$2
echo "Drag Source at $SX,$SY  Drop A at $AX,$AY  Drop B at $BX,$BY"

# Move the pointer from (x1,y1) to (x2,y2) in small steps with pauses.
glide() {
  i=0
  while [ $i -le 20 ]; do
    xdotool mousemove $(( $1 + ($3 - $1) * i / 20 )) $(( $2 + ($4 - $2) * i / 20 ))
    sleep 0.03
    i=$((i + 1))
  done
}

r=1
while [ "$r" -le "$ROUNDS" ]; do
  kill -0 $TGT 2>/dev/null || { echo "round $r: droptarget is gone"; break; }
  xdotool mousemove $SX $SY; sleep 0.3
  xdotool mousedown 1; sleep 0.3
  glide $SX $SY $AX $AY          # into A
  glide $AX $AY $AX 500          # out of A, onto the root window
  glide $AX 500 $BX $BY          # into B
  glide $BX $BY $AX $AY          # straight from B into A
  # Cross the right edge of A quickly, many times, so that XdndLeave and
  # XdndEnter arrive while droptarget is waiting for gpbs.
  EDGE=$((AX + 100))
  CMD=""
  j=0
  while [ $j -lt 40 ]; do
    CMD="$CMD mousemove $((EDGE - 6)) $AY sleep 0.004 mousemove $((EDGE + 6)) $AY sleep 0.004"
    j=$((j + 1))
  done
  xdotool $CMD mousemove $AX $AY
  sleep 0.2
  xdotool mouseup 1              # drop on A
  sleep 1
  echo "round $r: drops so far: $(grep -c DROP "$LOG")"
  r=$((r + 1))
done

if kill -0 $TGT 2>/dev/null; then
  echo "droptarget still running"
  kill $TGT
else
  wait $TGT
  echo "droptarget exited with status $?"
fi
echo "messages to freed objects: $(grep -c 'deallocated instance' "$LOG")"
echo "callbacks that saw a nil drag pasteboard: $(grep -c 'pb=(null)' "$LOG")"
kill $SRC 2>/dev/null
[ -n "$GPBS" ] && kill $GPBS 2>/dev/null
exit 0
