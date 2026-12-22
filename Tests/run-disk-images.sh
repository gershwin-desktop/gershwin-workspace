#!/bin/sh
#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# Runs the disk image contract test (Contract/Shell/t_DiskImages.m): a disk
# image on the desktop is opened by a double click, which mounts it, and
# the volume is ejected again by every route the application offers.  The
# images are mounted by the application itself through FUSE, as the user;
# what takes root is keeping those mounts away from the rest of the system
# and the second volume the test uses, a writable disk on a loop device
# that the user may unmount and mount again.  So the test is not part of
# the ordinary contract run (it skips there).
#
#   sh Tests/run-disk-images.sh ACCOUNT     as root
#
# ACCOUNT is a scratch account as Tests/run-contract.sh requires (its home
# holds the marker file .contract-scratch); the application and the test
# run as that account.
#
# What it sets up, all of it in a private mount namespace (unshare), so no
# process outside the run sees a mount the run makes:
# - empty private folders over /Volumes and /media, where volumes are
#   mounted, and a private temporary folder for the run (the application
#   mounts images under its runtime folder, which lies in it);
# - an ext4 file system labelled WTPDISK in a file, on a free loop device,
#   mounted at /media/WTPDISK and owned by ACCOUNT, with an fstab entry
#   (bound over /etc/fstab in the namespace only) that lets users unmount
#   and mount it, as a desktop system does for removable disks;
# - an Xvfb of its own, on the first free display from :170 up (or
#   DISK_DISPLAY), handed to run-contract.sh as CONTRACT_DISPLAY;
# - run-contract.sh for the one test file, with WTP_DISK_IMAGES=1,
#   WTP_DISK_VOLUME (the loop disk's mount point) and WTP_DISK_DEVICE (its
#   loop device) in its environment.
# On exit every mount of the run is detached, the loop device is freed,
# everything the run started is stopped and the scratch folders are
# removed; any process left in the namespace is stopped too.
#
# Needs: unshare, setpriv, losetup, mkfs.ext4, mountpoint, umount, Xvfb,
# xrandr, the kernel's ext4 and FUSE, /dev/fuse, fusermount3 (or
# fusermount), and for the test itself fuseiso, genisoimage (or mkisofs)
# and mkfs.vfat.
#
# Environment:
#   CONTRACT_WS, CONTRACT_APP, CONTRACT_KEEP, CONTRACT_GDB, CONTRACT_WM
#                   passed to run-contract.sh
#   DISK_PRELOAD    LD_PRELOAD for run-contract.sh only, for an application
#                   built in a tree whose frameworks are not installed
#   DISK_DISPLAY    display number to use, 170 or higher
#
# It never uses an inherited DISPLAY and never touches a display below 170.

here=$(cd "$(dirname "$0")" && pwd)
self=$here/$(basename "$0")

unset DISPLAY

fatal() {
  echo "FATAL: $*" >&2
  exit 2
}

[ "$(id -u)" = 0 ] || fatal "run this as root: it mounts file systems (in a private namespace)"

acct=${1:-}
[ -n "$acct" ] || fatal "usage: sh $0 ACCOUNT (a scratch account, see run-contract.sh)"
uid=$(id -u "$acct" 2>/dev/null) || fatal "no account $acct"
gid=$(id -g "$acct")
[ "$uid" != 0 ] || fatal "the account must not be root"
home=$(getent passwd "$acct" | cut -d: -f6)
[ -n "$home" ] && [ -f "$home/.contract-scratch" ] ||
  fatal "the home of $acct ($home) has no .contract-scratch marker"

missing=""
for tool in unshare setpriv losetup mkfs.ext4 mountpoint umount Xvfb xrandr fuseiso mkfs.vfat; do
  command -v $tool >/dev/null 2>&1 || missing="$missing $tool"
done
command -v genisoimage >/dev/null 2>&1 || command -v mkisofs >/dev/null 2>&1 ||
  missing="$missing genisoimage"
command -v fusermount3 >/dev/null 2>&1 || command -v fusermount >/dev/null 2>&1 ||
  missing="$missing fusermount3"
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

if [ "${DISK_INSIDE:-}" != 1 ]; then
  # The outer half: start the inner half in a mount namespace of its own,
  # then make sure nothing is left of it.
  work=$(mktemp -d "${TMPDIR:-/tmp}/disks.XXXXXX") || exit 1
  chmod 755 "$work"
  # The old application mounts images under /Volumes; where the system
  # has no such folder, one is made for the run and removed after it.
  made=""
  if [ ! -d /Volumes ]; then
    mkdir /Volumes && made=1
  fi
  DISK_INSIDE=1 DISK_WORK=$work unshare --mount --propagation unchanged sh "$self" "$@"
  status=$?
  ns=$(cat "$work.ns" 2>/dev/null)
  loop=$(cat "$work.loop" 2>/dev/null)
  rm -f "$work.ns" "$work.loop"
  if [ -n "$ns" ]; then
    left=""
    for d in /proc/[0-9]*; do
      [ "$(readlink "$d/ns/mnt" 2>/dev/null)" = "$ns" ] && left="$left ${d#/proc/}"
    done
    if [ -n "$left" ]; then
      echo "FAIL: stopping processes left in the test namespace:$left" >&2
      for p in $left; do kill -9 "$p" 2>/dev/null; done
      status=1
    fi
  fi
  # A loop device belongs to the whole system, not to the namespace.
  if [ -n "$loop" ] && losetup "$loop" 2>/dev/null | grep -q "$work/"; then
    echo "FAIL: $loop was still attached" >&2
    losetup -d "$loop"
    status=1
  fi
  if mountpoint -q "$work"; then
    umount "$work" 2>/dev/null || umount -l "$work"
  fi
  if grep -q " $work/" /proc/mounts; then
    echo "FAIL: a mount of the run is visible outside the test namespace" >&2
    status=1
  else
    rm -rf "$work"
  fi
  [ -n "$made" ] && rmdir /Volumes
  exit $status
fi

# The inner half, in the new mount namespace.
work=$DISK_WORK
readlink /proc/self/ns/mnt >"$work.ns"
[ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ] ||
  fatal "not in a mount namespace of its own"

# No mount made here may reach another namespace.  unshare's own
# "--propagation private" needs / to be a mount point, which it is not in a
# chroot; so the whole tree is made private where that works, and in any
# case every folder the run mounts on gets a private tmpfs of its own.
# Mounts below a private mount never propagate, whatever its parent does.
mount --make-rprivate / 2>/dev/null
private_tmpfs() {  # private_tmpfs FOLDER MODE
  mount -t tmpfs -o "mode=$2,size=64m" disks "$1" || fatal "cannot mount a tmpfs on $1"
  mount --make-private "$1" || fatal "cannot make $1 private"
}
private_tmpfs "$work" 755
mkdir -p /media
private_tmpfs /media 755
private_tmpfs /Volumes 1777

volume=/media/WTPDISK
image=$work/disk.img
loop=""
xpid=""

cleanup() {
  # The image servers the application started (fuseiso) outlive it; they
  # are the account's processes in this namespace, and go first.
  me=$(readlink /proc/self/ns/mnt)
  for d in /proc/[0-9]*; do
    [ "$(readlink "$d/ns/mnt" 2>/dev/null)" = "$me" ] || continue
    [ "$(stat -c %u "$d" 2>/dev/null)" = "$uid" ] && stop "${d#/proc/}"
  done
  # Whatever is still mounted goes, then the loop disk.
  fuse=$(command -v fusermount3 || command -v fusermount)
  # The table writes a space in a name as \040.
  awk '$3 ~ /^fuse/ { print $2 }' /proc/self/mounts | while read -r m; do
    m=$(printf '%b' "$m")
    case "$m" in /Volumes/* | "$work"/*) "$fuse" -u "$m" 2>/dev/null || umount -l "$m" ;; esac
  done
  mountpoint -q "$volume" && umount "$volume"
  if [ -n "$loop" ]; then
    losetup -d "$loop" && rm -f "$work.loop"
  fi
  stop "$xpid"
  mountpoint -q "$volume" && echo "FAIL: $volume is still mounted" >&2
  return 0
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# The writable disk: ext4, which every Linux kernel has.
truncate -s 16M "$image" || fatal "cannot make $image"
mkfs.ext4 -q -L WTPDISK -E root_owner="$uid:$gid" "$image" || fatal "mkfs.ext4 failed"
loop=$(losetup -f --show "$image") || fatal "no free loop device"
echo "$loop" >"$work.loop"
mkdir "$volume"
mount -t ext4 "$loop" "$volume" || fatal "cannot mount $loop"
echo marker >"$volume/marker.txt"
chown "$uid:$gid" "$volume/marker.txt"
rm -rf "$volume/lost+found"
# Users may unmount and mount it, as a removable disk; the entry is seen
# in this namespace only.
cp /etc/fstab "$work/fstab" 2>/dev/null || : >"$work/fstab"
echo "$loop $volume ext4 users,noauto,nosuid,nodev 0 0" >>"$work/fstab"
touch /etc/fstab
mount --bind "$work/fstab" /etc/fstab || fatal "cannot bind $work/fstab"

mkdir -m 1777 "$work/tmp"

# An X server of its own.  The abstract socket of a display is shared with
# every process on the host, chroot or not, so that is checked as well.
free_display() {
  [ ! -e "/tmp/.X$1-lock" ] && [ ! -e "/tmp/.X11-unix/X$1" ] &&
    ! grep -q "@/tmp/.X11-unix/X$1\$" /proc/net/unix
}
n=${DISK_DISPLAY:-170}
[ "$n" -ge 170 ] 2>/dev/null || fatal "DISK_DISPLAY must be 170 or higher"
if [ -z "${DISK_DISPLAY:-}" ]; then
  while ! free_display $n; do n=$((n + 1)); done
fi
free_display $n || fatal "display :$n is in use"
Xvfb ":$n" -screen 0 800x600x24 -nolisten tcp >"$work/xvfb.log" 2>&1 &
xpid=$!
up() { DISPLAY=":$n" xrandr >/dev/null 2>&1; }
wait_for 20 up || { cat "$work/xvfb.log" >&2; fatal "Xvfb :$n did not start"; }

echo "disk images: disk $volume on $loop, display :$n, account $acct"

setpriv --reuid="$uid" --regid="$gid" --init-groups test -r "$here/run-contract.sh" ||
  fatal "$acct cannot read $here"

status=0
setpriv --reuid="$uid" --regid="$gid" --init-groups \
  env HOME="$home" USER="$acct" LOGNAME="$acct" TMPDIR="$work/tmp" \
  CONTRACT_DISPLAY=":$n" WTP_DISK_IMAGES=1 WTP_DISK_VOLUME="$volume" WTP_DISK_DEVICE="$loop" \
  ${CONTRACT_WS:+CONTRACT_WS="$CONTRACT_WS"} ${CONTRACT_APP:+CONTRACT_APP="$CONTRACT_APP"} \
  ${CONTRACT_KEEP:+CONTRACT_KEEP="$CONTRACT_KEEP"} ${CONTRACT_GDB:+CONTRACT_GDB="$CONTRACT_GDB"} \
  ${CONTRACT_WM:+CONTRACT_WM="$CONTRACT_WM"} ${DISK_PRELOAD:+LD_PRELOAD="$DISK_PRELOAD"} \
  sh "$here/run-contract.sh" Contract/Shell/t_DiskImages.m || status=$?
exit $status
