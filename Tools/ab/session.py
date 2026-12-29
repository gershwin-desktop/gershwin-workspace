#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
"""Isolated Workspace sessions inside the /gershwin chroot.

One session is: a private Xvfb on a free display (:70-:89), a private D-Bus
session bus, a scratch HOME copied from a template, a window manager and the
Workspace binary under test started with -d.  Every session runs as its own
unprivileged user (abrun0..abrun11) so that Distributed Objects names, message
ports and /tmp state never meet the live desktop (display :99, user tester).

Only processes of the session's own user are ever signalled.
"""

import argparse
import fcntl
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import time

CHROOT = "/gershwin"
REPO_IN_CHROOT = "/Developer/Library/Sources/gershwin-workspace"
REPO_ON_HOST = os.path.realpath(
    os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
RUN_BASE = "/tmp/ab"  # inside the chroot
FIRST_DISPLAY = 70
MAX_SLOTS = 12
USER_PREFIX = "abrun"
SYSTEM_PATH = ("/System/Library/Tools:/usr/local/sbin:/usr/local/bin:"
               "/usr/sbin:/usr/bin:/sbin:/bin")

def _tree_in_chroot():
    """This checkout as the chroot sees it.  The main checkout is bind
    mounted at REPO_IN_CHROOT; a linked worktree lives below its .git."""
    marker = os.sep + ".git" + os.sep
    if marker in REPO_ON_HOST:
        return REPO_IN_CHROOT + "/.git/" + REPO_ON_HOST.split(marker, 1)[1]
    return REPO_IN_CHROOT


TREE_IN_CHROOT = _tree_in_chroot()
INSTALLED_OLD = "/System/Applications/Workspace.app/Workspace"


def _old_app():
    """AB_OLD_APP, else the build of this tree, else the installed one."""
    built = TREE_IN_CHROOT + "/Workspace/Workspace.app/Workspace"
    return os.environ.get(
        "AB_OLD_APP", built if os.path.exists(CHROOT + built) else INSTALLED_OLD)


APPS = {
    "old": _old_app(),
    # AB_NEW_APP points the "new" slot at another build (a clean worktree of
    # a commit), so a measurement does not depend on the working tree.
    "new": os.environ.get(
        "AB_NEW_APP",
        TREE_IN_CHROOT + "/rewrite/Workspace/WorkspaceNext.app/WorkspaceNext"),
}
NEW_SUFFIX = "/Workspace/WorkspaceNext.app/WorkspaceNext"
TREE_LIBRARIES = ("CoreServices/GWCoreServices.framework/Versions/1/libGWCoreServices.so.0",
                  "Core/GWCore.framework/Versions/1/libGWCore.so.0",
                  "Platform/GWPlatform.framework/Versions/1/libGWPlatform.so.0")


def tree_preload(binary):
    """A WorkspaceNext built in a tree must run against that tree's
    frameworks, not the ones another tree installed: GNUstep.sh puts the
    system library directory first, so the tree's are preloaded."""
    if not binary.endswith(NEW_SUFFIX) or binary.startswith("/System/"):
        return ""
    root = binary[:-len(NEW_SUFFIX)]
    libs = [root + "/" + l for l in TREE_LIBRARIES]
    if not all(os.path.exists(CHROOT + l) for l in libs):
        return ""
    return "env LD_PRELOAD=%s " % ":".join(libs)


WINDOW_MANAGER = "/System/Library/Tools/WindowManager"


class SessionError(RuntimeError):
    pass


def app_path(app):
    """Map old/new or an explicit in-chroot path to the binary path."""
    return APPS.get(app, app)


def app_available(app):
    """Return (ok, reason).  The rewrite is reported, not guessed."""
    path = app_path(app)
    if os.path.exists(CHROOT + path):
        return True, ""
    if app == "new":
        return False, "rewrite app not built yet"
    return False, "binary missing: " + path


def host_path(chroot_path):
    return CHROOT + chroot_path


# ---------------------------------------------------------------- chroot ---

_mounts_checked = False


def ensure_chroot():
    """The repo is bind-mounted into the chroot by the gershwin wrapper."""
    global _mounts_checked
    if _mounts_checked:
        return
    work = CHROOT + REPO_IN_CHROOT
    if not os.path.ismount(work) or not os.path.ismount(CHROOT + "/proc"):
        subprocess.run(["gershwin", "true"], check=True)
    _mounts_checked = True


def chroot_argv(script, uid=None, env=None, gnustep=True):
    """Build argv that runs a shell script in the chroot with a clean env."""
    e = {"PATH": SYSTEM_PATH, "TERM": "xterm", "HOME": "/root"}
    e.update(env or {})
    argv = ["chroot", CHROOT, "env", "-i"]
    argv += ["%s=%s" % (k, v) for k, v in e.items()]
    if uid is not None:
        argv += ["setpriv", "--reuid=%d" % uid, "--regid=%d" % uid,
                 "--init-groups"]
    pre = ". /System/Library/Makefiles/GNUstep.sh; " if gnustep else ""
    argv += ["bash", "-c", pre + script]
    return argv


def run_in_chroot(script, uid=None, env=None, timeout=60, check=False,
                  gnustep=False):
    """Run a short command and return CompletedProcess (bytes output)."""
    ensure_chroot()
    p = subprocess.run(chroot_argv(script, uid, env, gnustep),
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                       timeout=timeout)
    if check and p.returncode != 0:
        raise SessionError("command failed (%d): %s\n%s"
                           % (p.returncode, script, p.stderr.decode(errors="replace")))
    return p


def ensure_user(slot):
    """Create abrunN inside the chroot when missing; return its uid."""
    name = "%s%d" % (USER_PREFIX, slot)
    p = run_in_chroot("id -u %s" % name)
    if p.returncode != 0:
        run_in_chroot("useradd -M -s /bin/bash %s" % name, check=True)
        p = run_in_chroot("id -u %s" % name, check=True)
    return name, int(p.stdout.decode().strip())


def pids_of_uid(uid):
    out = []
    for entry in os.listdir("/proc"):
        if not entry.isdigit():
            continue
        try:
            with open("/proc/%s/status" % entry) as f:
                for line in f:
                    if line.startswith("Uid:"):
                        if int(line.split()[1]) == uid:
                            out.append(int(entry))
                        break
        except (OSError, ValueError):
            continue
    return out


def kill_uid(uid, grace=3.0):
    """TERM then KILL every process of this (dedicated) user."""
    if uid < 1000:
        raise SessionError("refusing to signal uid %d" % uid)
    for sig, wait in ((signal.SIGTERM, grace), (signal.SIGKILL, 3.0)):
        pids = pids_of_uid(uid)
        if not pids:
            return
        for pid in pids:
            try:
                os.kill(pid, sig)
            except OSError:
                pass
        end = time.monotonic() + wait
        while time.monotonic() < end and pids_of_uid(uid):
            time.sleep(0.05)


# ------------------------------------------------------------ /proc stats ---

CLK_TCK = os.sysconf("SC_CLK_TCK")


def cpu_ticks(pid):
    """utime+stime of a process in clock ticks, or None if it is gone."""
    try:
        with open("/proc/%d/stat" % pid) as f:
            data = f.read()
    except OSError:
        return None
    fields = data[data.rindex(")") + 2:].split()
    return int(fields[11]) + int(fields[12])


def peak_rss_kb(pid):
    try:
        with open("/proc/%d/status" % pid) as f:
            for line in f:
                if line.startswith("VmHWM:"):
                    return int(line.split()[1])
    except OSError:
        pass
    return None


def status_kb(pid, key):
    """One "Key:  N kB" value of /proc/<pid>/status or smaps_rollup."""
    for name in ("status", "smaps_rollup"):
        try:
            with open("/proc/%d/%s" % (pid, name)) as f:
                for line in f:
                    if line.startswith(key + ":"):
                        return int(line.split()[1])
        except OSError:
            pass
    return None


def thread_count(pid):
    try:
        return len(os.listdir("/proc/%d/task" % pid))
    except OSError:
        return None


def context_switches(pid):
    """Voluntary plus involuntary context switches of all threads: every
    time a thread of an idle process runs, it was woken up."""
    total = 0
    try:
        tasks = os.listdir("/proc/%d/task" % pid)
    except OSError:
        return None
    for task in tasks:
        try:
            with open("/proc/%d/task/%s/status" % (pid, task)) as f:
                for line in f:
                    if "ctxt_switches" in line:
                        total += int(line.split()[1])
        except OSError:
            continue
    return total


# --------------------------------------------------------------- session ---

def _slot_lock(slot):
    f = open("/tmp/ab-slot-%d.lock" % slot, "w")
    try:
        fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        f.close()
        return None
    return f


class Session:
    def __init__(self, app="old", size=(800, 600), scale=None, theme=None,
                 template=None, wm=True, ready_timeout=90.0, keep=False,
                 slot=None, extra_env=None):
        self.app = app
        self.binary = app_path(app)
        self.size = size
        self.scale = scale
        self.theme = theme
        self.template = template
        self.wm = wm
        self.ready_timeout = ready_timeout
        self.keep = keep
        self.want_slot = slot
        self.extra_env = dict(extra_env or {})
        self.slot = None
        self.user = None
        self.uid = None
        self.display = None
        self.home = None          # path inside the chroot
        self.rundir = None        # path inside the chroot
        self.dbus_address = None
        self.procs = {}           # name -> Popen
        self._lock = None
        self._adopted = False

    # -- bookkeeping -------------------------------------------------------

    def pid(self):
        p = self.procs.get("app")
        return p.pid if p else getattr(self, "_pid", None)

    def to_json(self):
        return {"display": self.display, "pid": self.pid(), "home": self.home,
                "user": self.user, "uid": self.uid, "slot": self.slot,
                "rundir": self.rundir, "dbus": self.dbus_address,
                "app": self.app}

    @classmethod
    def from_json(cls, data):
        s = cls(app=data.get("app", "old"))
        s.display, s._pid, s.home = data["display"], data["pid"], data["home"]
        s.user, s.uid, s.slot = data["user"], data["uid"], data["slot"]
        s.rundir, s.dbus_address = data.get("rundir"), data.get("dbus")
        s._adopted = True
        return s

    def env(self):
        e = {"HOME": self.home, "DISPLAY": ":%d" % self.display,
             "FONTCONFIG_PATH": "/System/Library/Preferences",
             "FONTCONFIG_FILE": "/System/Library/Preferences/fonts.conf",
             "XDG_RUNTIME_DIR": self.rundir + "/xdg",
             "LOGNAME": self.user, "USER": self.user}
        if self.dbus_address:
            e["DBUS_SESSION_BUS_ADDRESS"] = self.dbus_address
        e.update(self.extra_env)
        return e

    # -- lifecycle ---------------------------------------------------------

    def _allocate(self):
        ensure_chroot()
        slots = [self.want_slot] if self.want_slot is not None else range(MAX_SLOTS)
        for slot in slots:
            lock = _slot_lock(slot)
            if lock is None:
                continue
            name, uid = ensure_user(slot)
            display = FIRST_DISPLAY + slot
            sock = "%s/tmp/.X11-unix/X%d" % (CHROOT, display)
            if pids_of_uid(uid) or os.path.exists(sock):
                lock.close()
                continue
            self._lock, self.slot, self.user, self.uid = lock, slot, name, uid
            self.display = display
            return
        raise SessionError("no free session slot (all of abrun0..%d busy)"
                           % (MAX_SLOTS - 1))

    def _clean_name_server(self):
        """A killed process can leave the message-port name-server lock
        behind; the next run of the same user then fails with "Failed to
        lock names".  The directory is per uid, so only this slot is hit."""
        shutil.rmtree("%s/tmp/GNUstepSecure%d" % (CHROOT, self.uid),
                      ignore_errors=True)

    def _prepare_home(self):
        self._clean_name_server()
        # A fixed name per slot: the path shows up in the path bar, so a
        # timestamp would make every screenshot differ.
        self.rundir = "%s/run-%d" % (RUN_BASE, self.slot)
        shutil.rmtree(host_path(self.rundir), ignore_errors=True)
        self.home = self.rundir + "/home"
        hhome = host_path(self.home)
        os.makedirs(host_path(self.rundir) + "/xdg", mode=0o700)
        if self.template and os.path.isdir(host_path(self.template)):
            shutil.copytree(host_path(self.template), hhome, symlinks=True)
        else:
            os.makedirs(hhome)
        prefs = os.path.join(hhome, "Library", "Preferences")
        os.makedirs(prefs, exist_ok=True)
        # Domains live in <domain>.plist; the legacy .GNUstepDefaults file is
        # not read by this base.
        defaults = {}
        if self.scale:
            defaults["GSScaleFactor"] = str(self.scale)
        if self.theme and self.theme != "default":
            defaults["GSTheme"] = self.theme
        if defaults:
            body = "".join("<key>%s</key><string>%s</string>" % kv
                           for kv in defaults.items())
            with open(os.path.join(prefs, "NSGlobalDomain.plist"), "w") as f:
                f.write('<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0">'
                        "<dict>%s</dict></plist>\n" % body)
        os.chmod(host_path(self.rundir) + "/xdg", 0o700)
        # GNUstep takes NSHomeDirectory (defaults, Desktop, Trash) from the
        # passwd entry and ignores $HOME, so the scratch dir must be the
        # user's account home for the duration of the run.
        run_in_chroot("usermod -d %s %s" % (self.home, self.user), check=True)
        subprocess.run(["chown", "-R", "%d:%d" % (self.uid, self.uid),
                        host_path(self.rundir)], check=True)

    def _spawn(self, name, script, stdout=None):
        argv = chroot_argv("exec " + script, self.uid, self.env())
        log = open(host_path(self.rundir) + "/%s.log" % name, "wb") \
            if stdout is None else stdout
        os.chmod(host_path(self.rundir) + "/%s.log" % name, 0o666)
        p = subprocess.Popen(argv, stdout=log, stderr=subprocess.STDOUT,
                             stdin=subprocess.DEVNULL, start_new_session=True)
        self.procs[name] = p
        return p

    def start(self, launch_app=True):
        """Bring the session up.  launch_app=False leaves the app for
        launch_app() so a harness can time the start itself."""
        self._allocate()
        try:
            self._prepare_home()
            w, h = self.size
            self._spawn("xvfb", "Xvfb :%d -screen 0 %dx%dx24 -nolisten tcp"
                        % (self.display, w, h))
            sock = "%s/tmp/.X11-unix/X%d" % (CHROOT, self.display)
            self._wait(lambda: os.path.exists(sock), 15, "Xvfb did not start")
            # --print-address goes to the log; the address is a unix socket
            # inside the run directory so it can never collide.
            bus = self.rundir + "/bus"
            self.dbus_address = "unix:path=" + bus
            self._spawn("dbus", "dbus-daemon --session --nofork --address=%s"
                        % self.dbus_address)
            self._wait(lambda: os.path.exists(host_path(bus)), 10,
                       "session bus did not start")
            if self.wm and os.path.exists(host_path(WINDOW_MANAGER)):
                self._start_wm()
            if launch_app:
                self.launch_app()
        except BaseException:
            self.stop()
            raise
        return self

    def _start_wm(self):
        """The WM occasionally dies at start (seen right after another
        session was torn down); one respawn is enough."""
        for attempt in (1, 2):
            self._spawn("wm", WINDOW_MANAGER)
            end = time.monotonic() + 30
            while time.monotonic() < end:
                if self._wm_running():
                    return
                if self.procs["wm"].poll() is not None:
                    break
                time.sleep(0.05)
            if attempt == 2:
                raise SessionError("window manager did not start (rc %s): %s"
                                   % (self.procs["wm"].poll(), self._tail("wm")))
            try:
                os.killpg(self.procs["wm"].pid, signal.SIGKILL)
            except OSError:
                pass

    def _wm_running(self):
        p = self.tool("xprop -root _NET_SUPPORTING_WM_CHECK")
        return b"window id" in p.stdout

    def launch_app(self, wait=True):
        """Start the app under test; returns the monotonic launch time."""
        t0 = time.monotonic()
        self._spawn("app", "%s%s -d" % (tree_preload(self.binary), self.binary))
        if wait:
            self.wait_ready(t0)
        return t0

    def stop_app(self, grace=10.0):
        """End the app alone (the session stays) so it can be launched again."""
        p = self.procs.pop("app", None)
        if p is None:
            return
        for sig in (signal.SIGTERM, signal.SIGKILL):
            try:
                os.kill(p.pid, sig)
            except OSError:
                break
            try:
                p.wait(timeout=grace)
                break
            except subprocess.TimeoutExpired:
                continue
        self._clean_name_server()

    def wait_ready(self, t0=None):
        """Block until the app's Desktop window (or any window) is mapped.
        Returns the elapsed seconds since t0."""
        t0 = t0 or time.monotonic()
        deadline = t0 + self.ready_timeout
        while time.monotonic() < deadline:
            if self.procs["app"].poll() is not None:
                raise SessionError("app exited with %s, see %s/app.log"
                                   % (self.procs["app"].returncode,
                                      host_path(self.rundir)))
            if self.find_windows(r"^Desktop", pid=self.pid()):
                return time.monotonic() - t0
            time.sleep(0.05)
        # Fallback: a GNUstep window of the app that is big enough to matter.
        for wid in self.find_windows(None, pid=self.pid()):
            geom = self.geometry(wid)
            if geom and geom[0] >= 100 and geom[1] >= 100:
                return time.monotonic() - t0
        raise SessionError("no window of pid %s within %.0fs"
                           % (self.pid(), self.ready_timeout))

    def _tail(self, name, n=300):
        try:
            with open(host_path(self.rundir) + "/%s.log" % name, "rb") as f:
                return f.read()[-n:].decode(errors="replace").strip()
        except OSError:
            return "no log"

    @staticmethod
    def _wait(cond, timeout, message):
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            if cond():
                return
            time.sleep(0.05)
        raise SessionError(message)

    def stop(self):
        """Kill this session's own processes, remove its sockets and files."""
        for p in list(self.procs.values()):
            try:
                os.killpg(p.pid, signal.SIGTERM)
            except OSError:
                pass
        if self.uid is not None:
            kill_uid(self.uid)
        for p in self.procs.values():
            try:
                p.wait(timeout=1)
            except Exception:
                pass
        self.procs.clear()
        if self.display is not None:
            for path in ("/tmp/.X11-unix/X%d" % self.display,
                         "/tmp/.X%d-lock" % self.display):
                try:
                    os.unlink(CHROOT + path)
                except OSError:
                    pass
        if self.uid is not None:
            self._clean_name_server()
        if self.user and self.slot is not None:
            run_in_chroot("usermod -d /nonexistent %s" % self.user)
        if self.rundir and not self.keep:
            shutil.rmtree(host_path(self.rundir), ignore_errors=True)
        if self._lock:
            self._lock.close()
            self._lock = None

    def __enter__(self):
        return self.start()

    def __exit__(self, *exc):
        self.stop()

    # -- helpers for scenarios --------------------------------------------

    def tool(self, script, as_user=False, timeout=60, check=False):
        """Run a command in the chroot against this display.  As root by
        default (reads the X socket regardless of owner); as_user=True runs
        as the session user, needed for anything that talks to the app."""
        return run_in_chroot(script, self.uid if as_user else None, self.env(),
                             timeout, check, gnustep=as_user)

    def user_popen(self, script):
        """Start a long-running command as the session user (own pgid)."""
        return self._spawn("job%d" % len(self.procs), script)

    def find_windows(self, name_regex, pid=None, visible=True):
        args = ["xdotool", "search", "--all"]
        if visible:
            args.append("--onlyvisible")
        if pid:
            args += ["--pid", str(pid)]
        if name_regex is None:
            args += ["--name", "''"]
        else:
            args += ["--name", "'%s'" % name_regex]
        p = self.tool(" ".join(args))
        return [int(x) for x in p.stdout.split() if x.isdigit()]

    def client_windows(self, wids):
        """The application's own windows among wids.  The window manager
        gives its frame the client's name and pid and also sets WM_STATE on
        it, and xdotool lists the two in no fixed order; only the client
        carries WM_CLASS, so only it receives what is sent to it."""
        out = []
        for wid in wids:
            p = self.tool("xprop -id %d WM_CLASS" % wid)
            if p.returncode == 0 and b"WM_CLASS(STRING)" in p.stdout:
                out.append(wid)
        return out

    def frame_window(self, wid):
        """The window manager frame (decoration) around the client wid, the
        window whose corner a user drags."""
        p = self.tool("xwininfo -id %d -tree" % wid)
        m = re.search(rb"Parent window id: (0x[0-9a-f]+)", p.stdout)
        return int(m.group(1), 16) if m else None

    def geometry(self, wid):
        p = self.tool("xdotool getwindowgeometry --shell %d" % wid)
        m = dict(re.findall(r"(\w+)=(-?\d+)", p.stdout.decode()))
        if "WIDTH" not in m:
            return None
        return int(m["WIDTH"]), int(m["HEIGHT"]), int(m["X"]), int(m["Y"])

    def screenshot(self, path):
        """Capture the whole display to a PNG (8-bit RGB) on the host."""
        p = self.tool("import -window root -define png:color-type=2 png:-",
                      timeout=30)
        if p.returncode != 0 or not p.stdout.startswith(b"\x89PNG"):
            raise SessionError("screenshot failed: "
                               + p.stderr.decode(errors="replace"))
        os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
        with open(path, "wb") as f:
            f.write(p.stdout)
        return path

    def cpu_ticks(self):
        return cpu_ticks(self.pid())

    def peak_rss_kb(self):
        return peak_rss_kb(self.pid())

    def helper_pids(self):
        """The session user's processes other than the app and the
        session's own servers: what the app started to do its work."""
        own = set(p.pid for p in self.procs.values())
        return [pid for pid in pids_of_uid(self.uid) if pid not in own]

    def helper_ticks(self):
        """CPU of the helpers alive now plus that of the app's children
        that have ended (cutime and cstime of the app)."""
        total = 0
        for pid in self.helper_pids():
            total += cpu_ticks(pid) or 0
        try:
            with open("/proc/%d/stat" % self.pid()) as f:
                data = f.read()
            fields = data[data.rindex(")") + 2:].split()
            total += int(fields[13]) + int(fields[14])
        except OSError:
            pass
        return total

    def _x_resource(self, pattern):
        """A number from `xrestop -b`, summed over the app's connections
        to the X server (it has several); None when it has none."""
        p = self.tool("xrestop -b -m 1")
        found = []
        for part in re.split(rb"\n(?=\d+ - )", p.stdout):
            if re.search(rb"PID\s*:\s*%d\b" % self.pid(), part):
                m = re.search(pattern, part)
                found.append(int(m.group(1)) if m else 0)
        return sum(found) if found else None

    def x_windows(self):
        """Number of X windows the app's connection owns."""
        return self._x_resource(rb"windows\s*:\s*(\d+)")

    def x_pixmap_mb(self):
        """Pixmap memory the X server holds for the app (window backing
        stores, cached images), in MB."""
        n = self._x_resource(rb"pixmap bytes\s*:\s*(\d+)")
        return round(n / 1048576.0, 1) if n is not None else None


# -------------------------------------------------------------------- CLI ---

def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    st = sub.add_parser("start", help="start a session, print JSON")
    st.add_argument("--app", default="old", help="old, new or in-chroot path")
    st.add_argument("--size", default="800x600")
    st.add_argument("--scale")
    st.add_argument("--theme")
    st.add_argument("--template", help="template HOME dir (chroot path)")
    st.add_argument("--no-wm", action="store_true")
    st.add_argument("--timeout", type=float, default=90.0)
    sp = sub.add_parser("stop", help="stop a session from its JSON")
    sp.add_argument("json", help="JSON text, or a path to a file with it")
    args = ap.parse_args(argv)

    if args.cmd == "start":
        ok, why = app_available(args.app)
        if not ok:
            print(why, file=sys.stderr)
            return 2
        w, h = (int(x) for x in args.size.split("x"))
        s = Session(args.app, (w, h), args.scale, args.theme, args.template,
                    not args.no_wm, args.timeout, keep=True)
        try:
            s.start()
        except SessionError as e:
            print("start failed: %s" % e, file=sys.stderr)
            return 1
        print(json.dumps(s.to_json()))
        # Detach: the processes keep running in their own process groups.
        os._exit(0)
    text = args.json
    if os.path.exists(text):
        text = open(text).read()
    s = Session.from_json(json.loads(text))
    s.keep = False
    s.stop()
    return 0


if __name__ == "__main__":
    sys.exit(main())
