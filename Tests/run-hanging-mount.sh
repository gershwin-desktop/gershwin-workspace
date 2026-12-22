#!/bin/sh
#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# Runs the hanging mount contract test (Contract/Viewers/t_HangingMount.m,
# Documentation/rewrite/PLAN.md 4.3 "FUSE that hangs"): a network folder
# stops answering while the application shows it, and the application must
# stay responsive.  The test needs a mount it can freeze and thaw, which
# takes root to set up, so it is not part of the ordinary contract run (the
# test skips there).
#
#   sh Tests/run-hanging-mount.sh ACCOUNT     as root
#
# ACCOUNT is a scratch account as Tests/run-contract.sh requires (its home
# holds the marker file .contract-scratch); the application and the test
# run as that account.
#
# What it sets up, all of it in a private mount namespace (unshare), so no
# process outside the run sees the mount and nothing outside it can block
# on it:
# - an sshfs mount of an empty scratch folder.  The "ssh" sshfs starts is a
#   small script that runs sftp-server directly, as ACCOUNT, so the test,
#   running as the same account, can stop and continue the server with
#   SIGSTOP and SIGCONT.  The caches of sshfs and the kernel are off, so a
#   stopped server blocks every access to the mount;
# - an Xvfb of its own, on the first free display from :170 up (or
#   HANG_DISPLAY), handed to run-contract.sh as CONTRACT_DISPLAY;
# - run-contract.sh for the one test file, with WTP_HANG_MOUNT (the mount)
#   and WTP_HANG_PIDFILE (a file holding the server's pid) in its
#   environment.
# On exit the server is continued, the mount is detached, everything the run
# started is stopped and the scratch folders are removed; any process left
# in the namespace is stopped too, so no hung mount survives the run.
#
# Environment:
#   CONTRACT_WS, CONTRACT_APP, CONTRACT_KEEP, CONTRACT_GDB, CONTRACT_WM
#                   passed to run-contract.sh
#   HANG_PRELOAD    LD_PRELOAD for run-contract.sh only, for an application
#                   built in a tree whose frameworks are not installed
#   HANG_DISPLAY    display number to use, 170 or higher
#
# It never uses an inherited DISPLAY and never touches a display below 170.

here=$(cd "$(dirname "$0")" && pwd)
self=$here/$(basename "$0")

unset DISPLAY

fatal() {
  echo "FATAL: $*" >&2
  exit 2
}

[ "$(id -u)" = 0 ] || fatal "run this as root: it mounts a file system (in a private namespace)"

acct=${1:-}
[ -n "$acct" ] || fatal "usage: sh $0 ACCOUNT (a scratch account, see run-contract.sh)"
uid=$(id -u "$acct" 2>/dev/null) || fatal "no account $acct"
gid=$(id -g "$acct")
[ "$uid" != 0 ] || fatal "the account must not be root"
home=$(getent passwd "$acct" | cut -d: -f6)
[ -n "$home" ] && [ -f "$home/.contract-scratch" ] ||
  fatal "the home of $acct ($home) has no .contract-scratch marker"

sftp=""
for p in /usr/lib/openssh/sftp-server /usr/libexec/sftp-server /usr/lib/ssh/sftp-server \
  /usr/libexec/openssh/sftp-server; do
  [ -x "$p" ] && { sftp=$p; break; }
done
[ -n "$sftp" ] || fatal "no sftp-server found"
missing=""
for tool in sshfs unshare setpriv mountpoint umount Xvfb xrandr; do
  command -v $tool >/dev/null 2>&1 || missing="$missing $tool"
done
[ -z "$missing" ] || fatal "not installed:$missing"
[ -c /dev/fuse ] || fatal "no /dev/fuse"

# Stops pid: TERM, then KILL; only ever called with pids this run started.
stop() {
  [ -n "$1" ] || return 0
  kill "$1" 2>/dev/null
  i=0
  while [ $i -lt 25 ] && kill -0 "$1" 2>/dev/null; do sleep 0.2; i=$((i + 1)); done
  kill -9 "$1" 2>/dev/null
  return 0
}

wait_for() {  # wait_for SECONDS COMMAND...
  t=$(($1 * 5)); shift
  i=0
  while [ $i -lt $t ]; do "$@" && return 0; sleep 0.2; i=$((i + 1)); done
  return 1
}

if [ "${HANG_INSIDE:-}" != 1 ]; then
  # The outer half: start the inner half in a mount namespace of its own,
  # then make sure nothing is left of it.  A process still blocked on the
  # mount would keep the namespace, and with it the mount, alive.
  work=$(mktemp -d "${TMPDIR:-/tmp}/hang.XXXXXX") || exit 1
  chmod 755 "$work"
  HANG_INSIDE=1 HANG_WORK=$work unshare --mount --propagation unchanged sh "$self" "$@"
  status=$?
  ns=$(cat "$work.ns" 2>/dev/null)
  rm -f "$work.ns"
  if [ -n "$ns" ]; then
    left=""
    for d in /proc/[0-9]*; do
      [ "$(readlink "$d/ns/mnt" 2>/dev/null)" = "$ns" ] && left="$left ${d#/proc/}"
    done
    if [ -n "$left" ]; then
      echo "FAIL: stopping processes left in the test namespace:$left" >&2
      for p in $left; do kill -CONT "$p" 2>/dev/null; kill -9 "$p" 2>/dev/null; done
      status=1
    fi
  fi
  # Where the scratch folder's parent mount propagates to this namespace
  # (see below), the empty tmpfs the inner half put there shows up here too.
  if mountpoint -q "$work"; then
    umount "$work" 2>/dev/null || umount -l "$work"
  fi
  if grep ' fuse\.sshfs ' /proc/mounts | grep -q " $work/"; then
    echo "FAIL: the sshfs mount is visible outside the test namespace" >&2
    status=1
  else
    rm -rf "$work"
  fi
  exit $status
fi

# The inner half, in the new mount namespace.
work=$HANG_WORK
readlink /proc/self/ns/mnt >"$work.ns"
[ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ] ||
  fatal "not in a mount namespace of its own"

# No mount made here may reach another namespace.  unshare's own
# "--propagation private" needs / to be a mount point, which it is not in a
# chroot; so the whole tree is made private where that works, and in any
# case the scratch folder becomes a private tmpfs of its own.  Mounts below
# a private mount never propagate, whatever its parent does.
mount --make-rprivate / 2>/dev/null
mount -t tmpfs -o mode=755,size=64m hang "$work" || fatal "cannot mount a tmpfs on $work"
mount --make-private "$work" || fatal "cannot make $work private"

src=$work/src
mnt=$work/mnt
pidfile=$work/server.pid
mkdir "$src" "$mnt"
chown "$uid:$gid" "$src" "$mnt"

sshfspid=""
xpid=""

cleanup() {
  # A stopped server would keep every request on the mount waiting.
  [ -s "$pidfile" ] && kill -CONT "$(cat "$pidfile")" 2>/dev/null
  if mountpoint -q "$mnt"; then
    umount -l "$mnt" 2>/dev/null
  fi
  stop "$sshfspid"
  [ -s "$pidfile" ] && stop "$(cat "$pidfile")"
  stop "$xpid"
  mountpoint -q "$mnt" && echo "FAIL: $mnt is still mounted" >&2
  return 0
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# sshfs runs this in place of ssh, with ssh's arguments, which it ignores:
# the server talks the protocol on stdin and stdout as it would over ssh.
# It records its pid, which exec keeps, and drops to the test account.
cat >"$work/fake-ssh" <<EOF
#!/bin/sh
echo \$\$ >"$pidfile"
exec setpriv --reuid=$uid --regid=$gid --clear-groups "$sftp"
EOF
chmod 755 "$work/fake-ssh"

# No caches, so a stopped server blocks every access.  allow_other: the
# mount is root's, the test account uses it.
sshfs -f -o ssh_command="$work/fake-ssh" -o allow_other -o dir_cache=no \
  -o attr_timeout=0 -o entry_timeout=0 -o negative_timeout=0 \
  "localhost:$src" "$mnt" >"$work/sshfs.log" 2>&1 &
sshfspid=$!
mounted() { mountpoint -q "$mnt"; }
wait_for 20 mounted || { cat "$work/sshfs.log" >&2; fatal "sshfs did not mount"; }
recorded() { [ -s "$pidfile" ]; }
wait_for 10 recorded || { cat "$work/sshfs.log" >&2; fatal "the server recorded no pid"; }
chmod 644 "$pidfile"

# An X server of its own.  The abstract socket of a display is shared with
# every process on the host, chroot or not, so that is checked as well.
free_display() {
  [ ! -e "/tmp/.X$1-lock" ] && [ ! -e "/tmp/.X11-unix/X$1" ] &&
    ! grep -q "@/tmp/.X11-unix/X$1\$" /proc/net/unix
}
n=${HANG_DISPLAY:-170}
[ "$n" -ge 170 ] 2>/dev/null || fatal "HANG_DISPLAY must be 170 or higher"
if [ -z "${HANG_DISPLAY:-}" ]; then
  while ! free_display $n; do n=$((n + 1)); done
fi
free_display $n || fatal "display :$n is in use"
Xvfb ":$n" -screen 0 800x600x24 -nolisten tcp >"$work/xvfb.log" 2>&1 &
xpid=$!
up() { DISPLAY=":$n" xrandr >/dev/null 2>&1; }
wait_for 20 up || { cat "$work/xvfb.log" >&2; fatal "Xvfb :$n did not start"; }

echo "hanging mount: $mnt (server pid $(cat "$pidfile")), display :$n, account $acct"

setpriv --reuid="$uid" --regid="$gid" --init-groups test -r "$here/run-contract.sh" ||
  fatal "$acct cannot read $here"

status=0
setpriv --reuid="$uid" --regid="$gid" --init-groups \
  env HOME="$home" USER="$acct" LOGNAME="$acct" TMPDIR=/tmp \
  CONTRACT_DISPLAY=":$n" WTP_HANG_MOUNT="$mnt" WTP_HANG_PIDFILE="$pidfile" \
  ${CONTRACT_WS:+CONTRACT_WS="$CONTRACT_WS"} ${CONTRACT_APP:+CONTRACT_APP="$CONTRACT_APP"} \
  ${CONTRACT_KEEP:+CONTRACT_KEEP="$CONTRACT_KEEP"} ${CONTRACT_GDB:+CONTRACT_GDB="$CONTRACT_GDB"} \
  ${CONTRACT_WM:+CONTRACT_WM="$CONTRACT_WM"} ${HANG_PRELOAD:+LD_PRELOAD="$HANG_PRELOAD"} \
  sh "$here/run-contract.sh" Contract/Viewers/t_HangingMount.m || status=$?
exit $status
