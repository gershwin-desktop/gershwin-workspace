#!/bin/sh
#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# Starts a private Xorg with the dummy video driver as the one 800x600
# monitor the contract suites were recorded at, and prints its display
# (":N").  For CI where Xvfb misreports its monitor: Xvfb on Arch lights
# its only output with a 1280x1024 mode on an 800x600 screen and can be
# given no other, and the toolkit lays out for that monitor.  Run as root
# (Xorg needs it); hand the display to run-contract.sh as CONTRACT_DISPLAY.
# The server runs until the job ends.  Needs Xorg, its dummy driver,
# xrandr and setxkbmap.
#
#   CONTRACT_DISPLAY=$(sh Tests/ci-contract-xorg.sh "$logdir")

logs=${1:?usage: ci-contract-xorg.sh <log directory>}
mkdir -p "$logs" || exit 1

xorg=/usr/lib/xorg/Xorg
[ -x "$xorg" ] || xorg=$(command -v Xorg)
[ -x "$xorg" ] || { echo "FATAL: no Xorg" >&2; exit 2; }

num=90
while [ -e "/tmp/.X$num-lock" ] || [ -e "/tmp/.X11-unix/X$num" ]; do
  num=$((num + 1))
done

conf=$logs/xorg-contract.conf
cat > "$conf" <<'EOF'
Section "ServerFlags"
    Option "AutoAddDevices" "false"
    Option "AutoAddGPU" "false"
    Option "DontVTSwitch" "true"
EndSection
Section "Device"
    Identifier "dummy"
    Driver "dummy"
    VideoRam 16000
EndSection
Section "Monitor"
    Identifier "mon"
    HorizSync 5.0-1000.0
    VertRefresh 5.0-200.0
EndSection
Section "Screen"
    Identifier "screen"
    Device "dummy"
    Monitor "mon"
    DefaultDepth 24
    SubSection "Display"
        Depth 24
        Modes "800x600"
        Virtual 800 600
    EndSubSection
EndSection
EOF

# -ac: the suites run as a scratch account, not as the server's owner.
"$xorg" ":$num" -noreset -nolisten tcp -ac -config "$conf" \
  -logfile "$logs/xorg-contract.log" >/dev/null 2>&1 &

i=0
while [ $i -lt 50 ] && ! DISPLAY=:$num xrandr >/dev/null 2>&1; do
  sleep 0.2
  i=$((i + 1))
done
DISPLAY=:$num xrandr --listmonitors | grep -q ' 800/[0-9]*x600/[0-9]*+0+0 ' || {
  echo "FATAL: the dummy Xorg on :$num is not one 800x600 monitor:" >&2
  DISPLAY=:$num xrandr >&2
  tail -n 30 "$logs/xorg-contract.log" >&2
  exit 1
}
# With no keyboard device the server compiles its keymap with the old
# xfree86 key codes (108 is KP_Enter, the right Alt 113).  Xvfb and a
# keyboard on evdev use the evdev codes the suites name (64 the left Alt,
# 108 the right one, 37 the left Control), so load that keymap.
DISPLAY=:$num setxkbmap -rules evdev -model pc105 -layout us || {
  echo "FATAL: setxkbmap could not load the evdev keymap on :$num" >&2
  exit 1
}
echo ":$num"
