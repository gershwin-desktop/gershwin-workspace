#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
"""Performance scenarios for the A/B harness.

Each run starts a fresh isolated session and executes the selected scenarios
in registry order, so later scenarios reuse the state the earlier ones left
(the open viewer).  A scenario that is selected without its predecessors
builds that state unmeasured through the ctx.ensure_* helpers.

Reported per scenario, median of N runs:
  wall  - milliseconds from the action until the app is quiet again
  cpu   - utime+stime of the app process over the same span (ms)
  rss   - VmHWM of the app at the end of the scenario (MB, cumulative peak)
"""

import json
import os
import shutil
import statistics
import sys
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import session as sess_mod  # noqa: E402
from session import Session, SessionError, CLK_TCK, host_path  # noqa: E402

FIXTURE_ROOT = "/tmp/ab-cache/fixtures"  # inside the chroot
# AB_BIG_COUNT runs the 10k scenarios on another folder size (for example
# 2000); the folder gets its own name so both fixtures can stay cached.
BIG_COUNT = int(os.environ.get("AB_BIG_COUNT", "10000"))
BIG_FOLDER = "files10k" if BIG_COUNT == 10000 else "files%d" % BIG_COUNT
SMALL_FOLDER = "small"
SMALL_COUNT = 24
COPY_FOLDER = "copy1k"   # 1,000 small files, the source of copy_1k
COPY_COUNT = 1000
COPY_DEST = "copydst"    # empty folder that receives the copy
LARGE_FOLDER = "copybig"   # 4 files of 64 MB, the source of copy_large
LARGE_DEST = "copybigdst"  # empty folder that receives it
LARGE_FILES = 4
LARGE_BYTES = 64 << 20
LARGE_MIN_FREE = int(os.environ.get("AB_LARGE_MIN_FREE_MB", "2600")) << 20
# 512 MB of data and never below 2 GB free; the override is for a tight host
RSS_LIMIT_MB = int(os.environ.get("AB_RSS_LIMIT_MB", "4096"))
SEARCH_TERM = "file09999"    # one name in the 10k folder
INSPECTOR_RE = "Inspector|Info"  # title of the Get Info panel (checked below)

SCENARIOS = []  # (name, description, function)
SUITES = {}     # scenario name -> suite ("ab", or "deep" from deep.py)
DEFAULT_SUITE = "ab"


def scenario(name, description, suite=DEFAULT_SUITE):
    def deco(fn):
        SCENARIOS.append((name, description, fn))
        SUITES[name] = suite
        return fn
    return deco


def ensure_fixtures():
    """Create the fixture folders once; they are never modified by runs."""
    for name, count, body in ((BIG_FOLDER, BIG_COUNT, b""),
                              (SMALL_FOLDER, SMALL_COUNT, b""),
                              (COPY_FOLDER, COPY_COUNT, b"x" * 64),
                              (COPY_DEST, 0, b"")):
        d = host_path(FIXTURE_ROOT + "/" + name)
        if os.path.isdir(d) and len(os.listdir(d)) >= count:
            continue
        os.makedirs(d, exist_ok=True)
        for i in range(count):
            with open(os.path.join(d, "file%05d.txt" % i), "wb") as f:
                f.write(body)
    # Fixed times keep "Today 7:23 AM" columns out of the pixel goldens.
    stamp = 1577880000  # 2020-01-01 12:00 UTC
    for root, dirs, files in os.walk(host_path(FIXTURE_ROOT)):
        os.chmod(root, 0o755)
        for f in files:
            path = os.path.join(root, f)
            if os.stat(path).st_mtime != stamp:
                os.utime(path, (stamp, stamp))
        os.utime(root, (stamp, stamp))
    return FIXTURE_ROOT


# ------------------------------------------------------------------ ctx ---

class Context:
    def __init__(self, app, scale=None, theme=None, size=(800, 600),
                 fixture_roots=(FIXTURE_ROOT,)):
        self.app = app
        self.session = Session(app, size, scale, theme)
        self.started = False
        self.viewers = {}   # folder name -> window id
        self.fixture_root = None
        self.fixture_roots = fixture_roots
        ensure_fixtures()

    def start_session(self, launch_app=True):
        self.session.start(launch_app=launch_app)
        self.started = True
        self.prepare_fixtures()
        threading.Thread(target=self.guard_memory, daemon=True).start()

    def guard_memory(self):
        """End an app that grows past AB_RSS_LIMIT_MB (a runaway would take
        the host down with it); the scenario then fails as "app died"."""
        s = self.session
        while self.started:
            time.sleep(1.0)
            pid = s.pid()
            rss = sess_mod.status_kb(pid, "VmRSS") if pid else None
            if rss and rss > RSS_LIMIT_MB * 1024:
                print("  app at %d MB, over AB_RSS_LIMIT_MB: killed" % (rss >> 10))
                try:
                    os.kill(pid, 9)
                except OSError:
                    pass

    def prepare_fixtures(self):
        """The app writes .DS_Store into every folder it opens, so each run
        gets its own copy; the cached originals stay pristine."""
        s = self.session
        self.fixture_root = s.rundir + "/fixtures"
        dst = host_path(self.fixture_root)
        for root in self.fixture_roots:
            shutil.copytree(host_path(root), dst, dirs_exist_ok=True)
        os.system("chown -R %d:%d %s" % (s.uid, s.uid, dst))

    # -- state builders (unmeasured) --------------------------------------

    def ensure_started(self):
        if not self.started:
            self.start_session(launch_app=True)
            self.settle()
            self.dismiss_alert()

    def dismiss_alert(self):
        """When the host disk is nearly full both apps open a modal "Low Disk
        Space" panel at launch, which swallows every later key.  Find it (an
        untitled window of the app, smaller than the screen) and click OK."""
        s = self.session
        end = time.monotonic() + 5
        while time.monotonic() < end:
            found = []
            for wid in s.find_windows(None, pid=s.pid()):
                g = s.geometry(wid)
                if g and 300 <= g[0] <= 700 and 120 <= g[1] <= 300:
                    found.append((g[1], wid, g))
            if found:
                # The outer frame is the taller of frame and content window.
                _, wid, g = max(found)
                # Click the OK button, bottom right of the frame (its width
                # differs between the apps; 70 px from the edge is inside it
                # in both).
                s.tool("xdotool mousemove %d %d click 1"
                       % (g[2] + g[0] - 70, g[3] + g[1] - 32))
                self.wait_alert_gone(wid)
                self.settle()
                return True
            time.sleep(0.2)
        return False

    def wait_alert_gone(self, wid, timeout=5.0):
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            if wid not in self.session.find_windows(None, pid=self.session.pid()):
                return
            time.sleep(0.05)

    def focus_view(self, wid):
        """Raise a viewer and make its icon view the first responder.  Menu
        key equivalents only reach the view after a click in it, and viewers
        opened one after the other stack at the same place.  The click lands
        in the gap between two icons of the default 800x600 icon view (same
        layout in both apps), below the Get Info panel, so it selects nothing."""
        self.session.tool("xdotool windowraise %d windowfocus %d "
                          "mousemove 315 449 click 1" % (wid, wid))
        self.settle()

    def settle(self, quiet=0.5, interval=0.1, timeout=90.0, max_ticks=1):
        """Wait until the app burned at most max_ticks per interval for a
        whole quiet period.  Returns (time, ticks) where the quiet began."""
        s = self.session
        prev = (time.monotonic(), s.cpu_ticks())
        qstart = prev
        end = prev[0] + timeout
        while time.monotonic() < end:
            time.sleep(interval)
            cur = (time.monotonic(), s.cpu_ticks())
            if cur[1] is None:
                raise SessionError("app died while settling")
            if cur[1] - prev[1] > max_ticks:
                qstart = cur
            elif cur[0] - qstart[0] >= quiet:
                return qstart
            prev = cur
        raise SessionError("app did not settle within %.0fs" % timeout)

    def open_folder(self, name):
        """Run the app's opener on a fixture folder; returns the window id
        once it is mapped.  Callers time around it when it is measured."""
        s = self.session
        s.tool("wopen %s/%s" % (self.fixture_root, name), as_user=True, check=True)
        return self.wait_window("^%s$" % name)

    def wait_window(self, regex, timeout=120.0):
        s = self.session
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            found = s.client_windows(s.find_windows(regex, pid=s.pid()))
            if found:
                return found[0]
            time.sleep(0.02)
        raise SessionError("window %s did not appear" % regex)

    def wait_gone(self, regex, timeout=120.0):
        s = self.session
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            if not s.find_windows(regex, pid=s.pid()):
                return
            time.sleep(0.02)
        raise SessionError("window %s did not close" % regex)

    def ensure_viewer(self, name=BIG_FOLDER):
        self.ensure_started()
        if name not in self.viewers:
            self.viewers[name] = self.open_folder(name)
            self.settle()
        return self.viewers[name]

    # -- measurement ------------------------------------------------------

    def begin(self):
        return (time.monotonic(), self.session.cpu_ticks())

    def finish(self, start, at=None, **extra):
        """Result from a begin() mark to `at` (a (time, ticks) pair, default
        now)."""
        t, ticks = at or (time.monotonic(), self.session.cpu_ticks())
        return {"wall_ms": (t - start[0]) * 1000.0,
                "cpu_ms": (ticks - start[1]) * 1000.0 / CLK_TCK,
                "rss_mb": (self.session.peak_rss_kb() or 0) / 1024.0,
                "extra": extra}

    def close(self):
        self.started = False
        self.session.stop()


# ------------------------------------------------------------ scenarios ---

@scenario("cold_start", "app launch until its Desktop window is mapped")
def cold_start(ctx):
    s = ctx.session
    ctx.start_session(launch_app=False)
    t0 = s.launch_app(wait=False)
    s.wait_ready(t0)
    ready = (time.monotonic(), s.cpu_ticks())
    res = ctx.finish((t0, 0), at=ready)
    quiet = ctx.settle()
    res["extra"]["settled_ms"] = round((quiet[0] - t0) * 1000.0)
    ctx.dismiss_alert()
    return res


@scenario("open_10k", "open a folder of 10,000 files until the window is up "
          "and the app is idle")
def open_10k(ctx):
    ctx.ensure_started()
    start = ctx.begin()
    wid = ctx.open_folder(BIG_FOLDER)
    shown = time.monotonic()
    ctx.viewers[BIG_FOLDER] = wid
    quiet = ctx.settle()
    return ctx.finish(start, at=quiet,
                      to_window_ms=round((shown - start[0]) * 1000.0))


@scenario("live_resize", "drag the resize corner of the 10k viewer 110 px "
          "inward and back in 2 px steps")
def live_resize(ctx):
    wid = ctx.ensure_viewer()
    s = ctx.session
    # A user drags the corner of the window manager's frame; the manager then
    # resizes the client, which is what relays out the icons.  Sending
    # windowsize to the frame alone, or to the client, skips that path (the
    # app barely reacts), so the scenario drives the real one with the mouse.
    frame = s.frame_window(wid)
    fw, fh, fx, fy = s.geometry(frame)
    cx, cy = fx + fw - 2, fy + fh - 2   # inside the frame's bottom right corner
    inward = [cx - d for d in range(2, 112, 2)]
    outward = [cx - d for d in range(110, -1, -2)]

    def drag(xs, first):
        return ("xdotool " + ("mousemove %d %d mousedown 1 " % (cx, cy) if first else "")
                + " ".join("mousemove %d %d sleep 0.01" % (x, cy) for x in xs)
                + ("" if first else " mouseup 1"))

    start = ctx.begin()
    s.tool(drag(inward, True), timeout=300)
    # Fail loudly if the drag did not resize (the number would be meaningless).
    mid = s.geometry(frame)
    if fw - mid[0] < 90:
        raise SessionError("live_resize: frame is %d px wide after the drag "
                           "in, started at %d" % (mid[0], fw))
    s.tool(drag(outward, False), timeout=300)
    dragged = time.monotonic()
    quiet = ctx.settle()
    res = ctx.finish(start, at=quiet, steps=len(inward) + len(outward),
                     drag_ms=round((dragged - start[0]) * 1000.0))
    after = s.geometry(frame)
    if abs(after[0] - fw) > 4:
        raise SessionError("live_resize ended %d px wide, started at %d"
                           % (after[0], fw))
    return res


@scenario("scroll_10k", "scroll the 10k viewer to the end and back with the "
          "mouse wheel")
def scroll_10k(ctx):
    wid = ctx.ensure_viewer()
    s = ctx.session
    w, h = s.geometry(wid)[:2]
    # 150 wheel clicks each way cover the 10k icons in the default window of
    # both apps; the pointer must be over the content, not the title bar.
    cmd = ("xdotool mousemove --window %d %d %d "
           "click --repeat 150 --delay 5 5 "
           "click --repeat 150 --delay 5 4" % (wid, w // 2, h // 2))
    start = ctx.begin()
    s.tool(cmd, timeout=120)
    sent = time.monotonic()
    quiet = ctx.settle()
    return ctx.finish(start, at=quiet,
                      send_ms=round((sent - start[0]) * 1000.0))


@scenario("select_all_10k", "Select All (Alt+A) in the 10k viewer until idle")
def select_all_10k(ctx):
    wid = ctx.ensure_viewer()
    s = ctx.session
    ctx.focus_view(wid)
    start = ctx.begin()
    s.tool("xdotool key alt+a")
    quiet = ctx.settle()
    return ctx.finish(start, at=quiet)


@scenario("get_info_10k", "Get Info (Alt+I) on the 10k selection until the "
          "Inspector window is mapped and the app is idle")
def get_info_10k(ctx):
    wid = ctx.ensure_viewer()
    s = ctx.session
    # Same selection as select_all_10k (idempotent when run in the chain).
    ctx.focus_view(wid)
    s.tool("xdotool key alt+a")
    ctx.settle()
    # The panel may belong to a helper process (old app), so no pid filter.
    before = set(s.find_windows(INSPECTOR_RE))
    start = ctx.begin()
    s.tool("xdotool key alt+i")
    end = time.monotonic() + 120
    while not (set(s.find_windows(INSPECTOR_RE)) - before):
        if time.monotonic() > end:
            raise SessionError("inspector window did not appear")
        time.sleep(0.02)
    shown = time.monotonic()
    quiet = ctx.settle()
    return ctx.finish(start, at=quiet,
                      to_window_ms=round((shown - start[0]) * 1000.0))


@scenario("copy_1k", "copy a folder of 1,000 small files into another "
          "folder (Alt+C, Alt+V) until all are there and the app is idle")
def copy_1k(ctx):
    s = ctx.session
    src = ctx.ensure_viewer(COPY_FOLDER)
    dst = ctx.ensure_viewer(COPY_DEST)
    # Both apps support Edit > Copy / Paste on the file selection, so the
    # same keys drive the same code path in each.
    ctx.focus_view(src)
    s.tool("xdotool key alt+a")
    ctx.settle()
    s.tool("xdotool key alt+c")
    ctx.settle()
    ctx.focus_view(dst)
    dst_dir = host_path(ctx.fixture_root + "/" + COPY_DEST)

    def copied():
        return sum(1 for n in os.listdir(dst_dir) if n.startswith("file"))

    start = ctx.begin()
    s.tool("xdotool key alt+v")
    end = time.monotonic() + 180
    while copied() < COPY_COUNT:
        if time.monotonic() > end:
            raise SessionError("copy incomplete: %d of %d files"
                               % (copied(), COPY_COUNT))
        time.sleep(0.02)
    done = time.monotonic()
    quiet = ctx.settle()
    return ctx.finish(start, at=quiet,
                      files_ms=round((done - start[0]) * 1000.0))


@scenario("copy_large", "copy a folder of 4 files of 64 MB (256 MB) into "
          "another folder (Alt+C, Alt+V) until all bytes are there and the "
          "app is idle")
def copy_large(ctx):
    # PLAN 6.3 says 1 GB; the host disk cannot hold that twice.  The data is
    # written into the run directory here (not the cached fixtures, which are
    # copied for every run) and removed again at the end of the scenario.
    free = shutil.disk_usage(host_path("/tmp")).free
    if free < LARGE_MIN_FREE:
        raise SessionError("copy_large needs %d MB free, host has %d MB"
                           % (LARGE_MIN_FREE >> 20, free >> 20))
    ctx.ensure_started()
    s = ctx.session
    src_dir = host_path(ctx.fixture_root + "/" + LARGE_FOLDER)
    dst_dir = host_path(ctx.fixture_root + "/" + LARGE_DEST)
    try:
        os.makedirs(src_dir)
        os.makedirs(dst_dir)
        block = os.urandom(1 << 20)  # real bytes, not a sparse file
        for i in range(LARGE_FILES):
            with open(os.path.join(src_dir, "big%d.bin" % i), "wb") as f:
                for _ in range(LARGE_BYTES >> 20):
                    f.write(block)
        os.system("chown -R %d:%d %s %s" % (s.uid, s.uid, src_dir, dst_dir))
        src = ctx.ensure_viewer(LARGE_FOLDER)
        dst = ctx.ensure_viewer(LARGE_DEST)
        ctx.focus_view(src)
        s.tool("xdotool key alt+a")
        ctx.settle()
        s.tool("xdotool key alt+c")
        ctx.settle()
        ctx.focus_view(dst)

        def copied():
            # Allocated blocks, not st_size: a copy may truncate to the full
            # length first and fill the file afterwards.
            total = 0
            for n in os.listdir(dst_dir):
                if n.startswith("big"):
                    total += min(os.stat(os.path.join(dst_dir, n)).st_blocks
                                 * 512, LARGE_BYTES)
            return total

        want = LARGE_FILES * LARGE_BYTES
        start = ctx.begin()
        s.tool("xdotool key alt+v")
        end = time.monotonic() + 300
        while copied() < want:
            if time.monotonic() > end:
                raise SessionError("copy incomplete: %d of %d MB"
                                   % (copied() >> 20, want >> 20))
            time.sleep(0.05)
        done = time.monotonic()
        quiet = ctx.settle()
        res = ctx.finish(start, at=quiet,
                         bytes_ms=round((done - start[0]) * 1000.0))
        for i in range(LARGE_FILES):  # unmeasured: the copy is the real thing
            a, b = (os.path.join(d, "big%d.bin" % i)
                    for d in (src_dir, dst_dir))
            if os.system("cmp -s %s %s" % (a, b)) != 0:
                raise SessionError("copied %s differs from the source" % b)
    finally:
        # Close both viewers (so no window watches a vanished folder), then
        # free the disk for the next run.
        for name in (LARGE_DEST, LARGE_FOLDER):
            wid = ctx.viewers.pop(name, None)
            if wid:
                try:
                    ctx.focus_view(wid)
                    s.tool("xdotool key alt+w")
                    ctx.wait_gone("^%s$" % name, timeout=10)
                except SessionError:
                    pass
        shutil.rmtree(src_dir, ignore_errors=True)
        shutil.rmtree(dst_dir, ignore_errors=True)
    return res


@scenario("close_10k", "close the 10k viewer until its window is gone")
def close_10k(ctx):
    wid = ctx.ensure_viewer()
    s = ctx.session
    # Alt is the command modifier of the desktop; focus first so the key
    # reaches the viewer, not the desktop window or a panel opened by the
    # scenarios before.
    ctx.focus_view(wid)
    start = ctx.begin()
    s.tool("xdotool key alt+w")
    ctx.wait_gone("^%s$" % BIG_FOLDER)
    gone = (time.monotonic(), s.cpu_ticks())
    res = ctx.finish(start, at=gone)
    ctx.viewers.pop(BIG_FOLDER, None)
    quiet = ctx.settle()
    res["extra"]["settled_ms"] = round((quiet[0] - start[0]) * 1000.0)
    return res


@scenario("search_10k", "type a file name into the toolbar Search field of "
          "the 10k viewer and press Return until results are shown and the "
          "app is idle")
def search_10k(ctx):
    # Runs after close_10k on purpose: the old app turns the viewer into a
    # "Searching" window, the new one filters in place, so the 10k viewer is
    # not reusable afterwards.  ensure_viewer reopens it unmeasured.
    wid = ctx.ensure_viewer()
    s = ctx.session
    # The field sits at the same spot of the default 800x600 viewer in both
    # apps (right end of the toolbar, window at 0,22).  Click it, then type
    # the same string and press Return in both.  The span includes typing
    # (same keystrokes and pacing for both).
    s.tool("xdotool windowraise %d windowfocus %d mousemove 670 64 click 1"
           % (wid, wid))
    ctx.settle()
    start = ctx.begin()
    s.tool("xdotool type --delay 20 %s key Return" % SEARCH_TERM)
    sent = time.monotonic()
    # The app may not have started yet when the keys are out: wait for its
    # first CPU burst (or 1 s) before judging idleness.
    t0 = s.cpu_ticks()
    end = time.monotonic() + 1.0
    while s.cpu_ticks() == t0 and time.monotonic() < end:
        time.sleep(0.02)
    quiet = ctx.settle()
    return ctx.finish(start, at=quiet,
                      send_ms=round((sent - start[0]) * 1000.0))


# --------------------------------------------------------------- runner ---

def run_app(app, names, runs, scale=None, theme=None, log=print,
            suite=DEFAULT_SUITE, progress=None):
    """Run the chain `runs` times; return {scenario: {"samples": [...]}}.
    Without names the scenarios of `suite` run."""
    ok, why = sess_mod.app_available(app)
    if not ok:
        return {"error": why}
    chosen = [(n, d, f) for (n, d, f) in SCENARIOS
              if (n in names if names else SUITES[n] == suite)]
    # The scenarios of the ab suite build on each other's windows, so the
    # first failure ends the run; a deep scenario starts from a clean app.
    independent = all(SUITES[n] != DEFAULT_SUITE for (n, d, f) in chosen)
    roots = (FIXTURE_ROOT,)
    if any(SUITES[n] != DEFAULT_SUITE for (n, d, f) in chosen):
        import deep  # here, not at the top: deep imports this module
        roots = (FIXTURE_ROOT, deep.ensure_fixtures())
    out = {n: {"description": d, "samples": [], "errors": []}
           for (n, d, f) in chosen}
    for i in range(runs):
        ctx = Context(app, scale, theme, fixture_roots=roots)
        try:
            for (n, d, fn) in chosen:
                try:
                    ctx.scenario = n
                    res = fn(ctx)
                    out[n]["samples"].append(res)
                    log("  %s run %d: wall %.0f ms, cpu %.0f ms"
                        % (n, i + 1, res["wall_ms"], res["cpu_ms"]))
                except SessionError as e:
                    out[n]["errors"].append(str(e))
                    log("  %s run %d FAILED: %s" % (n, i + 1, e))
                    if not independent:
                        break
                if progress:
                    # What is measured so far survives a run that hangs.
                    out[n]["median"] = summarize(out[n]["samples"])
                    progress(out)
        except SessionError as e:
            for (n, d, f) in chosen:
                out[n]["errors"].append(str(e))
            log("  run %d FAILED to start: %s" % (i + 1, e))
        finally:
            ctx.close()
    for n, rec in out.items():
        rec["median"] = summarize(rec["samples"])
    return out


def summarize(samples):
    if not samples:
        return None
    med = {k: statistics.median(s[k] for s in samples)
           for k in ("wall_ms", "cpu_ms", "rss_mb")}
    med["n"] = len(samples)
    extra = {}
    for key in dict.fromkeys(k for s in samples for k in s.get("extra", {})):
        vals = [s["extra"][key] for s in samples
                if s["extra"].get(key) is not None]
        if vals:
            extra[key] = statistics.median(vals)
    med["extra"] = extra
    return med


def markdown(results, scale=None, theme=None):
    """results: {app: run_app() output}."""
    apps = [a for a in results if "error" not in results[a]]
    lines = []
    for a, r in results.items():
        if "error" in r:
            lines.append("%s: %s" % (a, r["error"]))
    if not apps:
        return "\n".join(lines)
    if lines:
        lines.append("")
    head = "| scenario |"
    sep = "|---|"
    for a in apps:
        head += " %s wall ms | %s cpu ms | %s rss MB |" % (a, a, a)
        sep += "---:|---:|---:|"
    if len(apps) == 2:
        head += " wall ratio |"
        sep += "---:|"
    head += " notes |"
    sep += "---|"
    lines += [head, sep]
    names = list(results[apps[0]].keys())
    for n in names:
        row = "| %s |" % n
        meds = []
        for a in apps:
            m = results[a].get(n, {}).get("median")
            meds.append(m)
            if m:
                row += " %.0f | %.0f | %.0f |" % (m["wall_ms"], m["cpu_ms"], m["rss_mb"])
            else:
                row += " - | - | - |"
        if len(apps) == 2:
            if meds[0] and meds[1] and meds[0]["wall_ms"]:
                row += " %.2f |" % (meds[1]["wall_ms"] / meds[0]["wall_ms"])
            else:
                row += " - |"
        notes = []
        for a, m in zip(apps, meds):
            if m:
                notes.append(", ".join("%s=%s" % kv for kv in m["extra"].items()))
        row += " %s |" % "; ".join(x for x in notes if x)
        lines.append(row)
    return "\n".join(lines)


def run_perf(apps, names=None, runs=5, scale=None, theme=None, out_dir=None,
             log=print, suite=DEFAULT_SUITE):
    results = {}

    def write(table=None):
        if not out_dir:
            return
        os.makedirs(out_dir, exist_ok=True)
        with open(os.path.join(out_dir, "perf.json"), "w") as f:
            json.dump({"scale": scale, "theme": theme, "runs": runs,
                       "results": results}, f, indent=1)
        if table is not None:
            with open(os.path.join(out_dir, "perf.md"), "w") as f:
                f.write(table + "\n")

    for app in apps:
        log("perf: %s (%d runs)" % (app, runs))

        def progress(partial, app=app):
            results[app] = partial
            write()

        results[app] = run_app(app, names, runs, scale, theme, log, suite,
                               progress)
    table = markdown(results, scale, theme)
    write(table)
    return results, table


if __name__ == "__main__":
    sys.exit("use Tools/ab/run perf")
