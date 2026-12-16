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
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import session as sess_mod  # noqa: E402
from session import Session, SessionError, CLK_TCK, host_path  # noqa: E402

FIXTURE_ROOT = "/tmp/ab-cache/fixtures"  # inside the chroot
BIG_FOLDER = "files10k"
BIG_COUNT = 10000
SMALL_FOLDER = "small"
SMALL_COUNT = 24

SCENARIOS = []  # (name, description, function)


def scenario(name, description):
    def deco(fn):
        SCENARIOS.append((name, description, fn))
        return fn
    return deco


def ensure_fixtures():
    """Create the fixture folders once; they are never modified by runs."""
    for name, count in ((BIG_FOLDER, BIG_COUNT), (SMALL_FOLDER, SMALL_COUNT)):
        d = host_path(FIXTURE_ROOT + "/" + name)
        if os.path.isdir(d) and len(os.listdir(d)) >= count:
            continue
        os.makedirs(d, exist_ok=True)
        for i in range(count):
            open(os.path.join(d, "file%05d.txt" % i), "a").close()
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
    def __init__(self, app, scale=None, theme=None, size=(800, 600)):
        self.app = app
        self.session = Session(app, size, scale, theme)
        self.started = False
        self.viewers = {}   # folder name -> window id
        self.fixture_root = None
        ensure_fixtures()

    def start_session(self, launch_app=True):
        self.session.start(launch_app=launch_app)
        self.started = True
        self.prepare_fixtures()

    def prepare_fixtures(self):
        """The app writes .DS_Store into every folder it opens, so each run
        gets its own copy; the cached originals stay pristine."""
        s = self.session
        self.fixture_root = s.rundir + "/fixtures"
        src = host_path(FIXTURE_ROOT)
        dst = host_path(self.fixture_root)
        shutil.copytree(src, dst)
        os.system("chown -R %d:%d %s" % (s.uid, s.uid, dst))

    # -- state builders (unmeasured) --------------------------------------

    def ensure_started(self):
        if not self.started:
            self.start_session(launch_app=True)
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
            found = s.find_windows(regex, pid=s.pid())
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


@scenario("live_resize", "resize the 10k viewer in 2 px steps 110 px "
          "narrower and back")
def live_resize(ctx):
    wid = ctx.ensure_viewer()
    s = ctx.session
    geom = s.geometry(wid)
    w0, h0 = geom[0], geom[1]
    steps = [w0 - d for d in range(2, 112, 2)] + [w0 - d for d in range(110, -1, -2)]
    cmd = " sleep 0.01 ".join("windowsize %d %d %d" % (wid, w, h0) for w in steps)
    start = ctx.begin()
    s.tool("xdotool " + cmd, timeout=300)
    dragged = time.monotonic()
    quiet = ctx.settle()
    return ctx.finish(start, at=quiet, steps=len(steps),
                      drag_ms=round((dragged - start[0]) * 1000.0))


@scenario("close_10k", "close the 10k viewer until its window is gone")
def close_10k(ctx):
    wid = ctx.ensure_viewer()
    s = ctx.session
    start = ctx.begin()
    # Alt is the command modifier of the desktop; focus first so the key
    # reaches the viewer, not the desktop window.
    s.tool("xdotool windowfocus %d key alt+w" % wid)
    ctx.wait_gone("^%s$" % BIG_FOLDER)
    gone = (time.monotonic(), s.cpu_ticks())
    res = ctx.finish(start, at=gone)
    ctx.viewers.pop(BIG_FOLDER, None)
    quiet = ctx.settle()
    res["extra"]["settled_ms"] = round((quiet[0] - start[0]) * 1000.0)
    return res


# --------------------------------------------------------------- runner ---

def run_app(app, names, runs, scale=None, theme=None, log=print):
    """Run the chain `runs` times; return {scenario: {"samples": [...]}}."""
    ok, why = sess_mod.app_available(app)
    if not ok:
        return {"error": why}
    chosen = [(n, d, f) for (n, d, f) in SCENARIOS if not names or n in names]
    out = {n: {"description": d, "samples": [], "errors": []}
           for (n, d, f) in chosen}
    for i in range(runs):
        ctx = Context(app, scale, theme)
        try:
            for (n, d, fn) in chosen:
                try:
                    res = fn(ctx)
                    out[n]["samples"].append(res)
                    log("  %s run %d: wall %.0f ms, cpu %.0f ms"
                        % (n, i + 1, res["wall_ms"], res["cpu_ms"]))
                except SessionError as e:
                    out[n]["errors"].append(str(e))
                    log("  %s run %d FAILED: %s" % (n, i + 1, e))
                    break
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
    for key in samples[0].get("extra", {}):
        vals = [s["extra"][key] for s in samples if key in s["extra"]]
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
             log=print):
    results = {}
    for app in apps:
        log("perf: %s (%d runs)" % (app, runs))
        results[app] = run_app(app, names, runs, scale, theme, log)
    table = markdown(results, scale, theme)
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)
        with open(os.path.join(out_dir, "perf.json"), "w") as f:
            json.dump({"scale": scale, "theme": theme, "runs": runs,
                       "results": results}, f, indent=1)
        with open(os.path.join(out_dir, "perf.md"), "w") as f:
            f.write(table + "\n")
    return results, table


if __name__ == "__main__":
    sys.exit("use Tools/ab/run perf")
