#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
"""The deep suite of the perf harness: launch, idle cost, folders of
100 to 50,000 files in every view, scrolling, resizing, sorting,
thumbnails, selection, big copies, and what memory comes back.

  Tools/ab/run perf --suite deep --app both --runs 3

Unlike the ab chain every scenario here stands alone: it closes all viewer
windows first, so one that fails does not spoil the next.  The app is driven
over the test protocol (wtpdrive, built on first use), which both apps
answer, so the same action is measured in each; scrolling uses real wheel
events.

Reported per scenario (median of the runs):
  wall  - ms from the action until the app burns no CPU any more
  cpu   - utime+stime of the app over that span, all threads (ms)
  rss   - resident size of the app at the end (MB, current, not the peak)
and in the notes, where they apply:
  idle       ms until the app itself reports idle (-waitForIdle:)
  grow       MB of resident size the action added
  kept       MB still held after the window was closed and the app settled
  helpers    CPU ms of the other processes of the session (copy helpers...)
"""

import os
import shutil
import signal
import subprocess
import time

import session as sess_mod
from session import SessionError, CLK_TCK, host_path
from perf import scenario

SUITE = "deep"
ROOT = "/tmp/ab-cache/fixtures-deep"  # inside the chroot
SIZES = (100, 1000, 10000, 50000)
VIEWS = ("icon", "list", "column")
SIZE_LIMIT = int(os.environ.get("AB_DEEP_MAX_FILES", "50000"))
PICTURES = 500
PICTURE_KINDS = 20          # distinct pictures, each used PICTURES / 20 times
COPY_COUNT = 10000
HUGE_MB = int(os.environ.get("AB_HUGE_MB", "2048"))
IDLE_SECONDS = int(os.environ.get("AB_IDLE_SECONDS", "60"))
SORT_COLUMNS = ("Name", "Date Modified", "Size", "Kind")
PROFILE_DIR = os.environ.get("AB_PROFILE")
PROFILE_HZ = int(os.environ.get("AB_PROFILE_HZ", "299"))
WTPDRIVE = "/tmp/ab-cache/wtpdrive"
STAMP = 1577880000  # 2020-01-01 12:00 UTC, as the ab fixtures


def folder(count):
    return "d%d" % count


def ensure_fixtures():
    """Create the fixture folders once; runs work on copies."""
    root = host_path(ROOT)
    made = False
    for count in SIZES:
        d = os.path.join(root, folder(count))
        if os.path.isdir(d) and len(os.listdir(d)) >= count:
            continue
        os.makedirs(d, exist_ok=True)
        made = True
        for i in range(count):
            # Sizes and times differ so every sort column has work to do.
            with open(os.path.join(d, "file%05d.%s" % (i, ("txt", "log", "dat")[i % 3])),
                      "wb") as f:
                f.write(b"x" * ((i * 7919) % 257))
            os.utime(f.name, (STAMP, STAMP + (i * 104729) % 100000))
    d = os.path.join(root, "copy10k")
    if not (os.path.isdir(d) and len(os.listdir(d)) >= COPY_COUNT):
        os.makedirs(d, exist_ok=True)
        made = True
        for i in range(COPY_COUNT):
            with open(os.path.join(d, "file%05d.txt" % i), "wb") as f:
                f.write(b"x" * 64)
    os.makedirs(os.path.join(root, "copy10kdst"), exist_ok=True)
    d = os.path.join(root, "pics%d" % PICTURES)
    if not (os.path.isdir(d) and len(os.listdir(d)) >= PICTURES):
        os.makedirs(d, exist_ok=True)
        made = True
        for k in range(PICTURE_KINDS):
            # Photo-like pictures (1600x1200 JPEG); the thumbnail cache is
            # per path, so copies under other names are thumbnailed again.
            first = "%s/pics%d/pic%03d.jpg" % (ROOT, PICTURES, k)
            sess_mod.run_in_chroot(
                "convert -size 1600x1200 -seed %d plasma:fractal -quality 85 %s"
                % (k + 1, first), timeout=300, check=True)
            for i in range(k + PICTURE_KINDS, PICTURES, PICTURE_KINDS):
                shutil.copy(host_path(first), os.path.join(d, "pic%03d.jpg" % i))
    if made:
        os.system("chmod -R a+rX %s" % root)
    return ROOT


def ensure_wtpdrive():
    """Build the protocol driver when it is missing or older than its source."""
    here = os.path.dirname(os.path.abspath(__file__))
    source = os.path.join(here, "wtpdrive.m")
    binary = host_path(WTPDRIVE)
    if os.path.exists(binary) and os.path.getmtime(binary) >= os.path.getmtime(source):
        return
    tree = sess_mod.TREE_IN_CHROOT
    os.makedirs(os.path.dirname(binary), exist_ok=True)
    sess_mod.run_in_chroot(
        "clang $(gnustep-config --objc-flags) -Wall -Werror -I%s/Tests/Contract "
        "%s/Tools/ab/wtpdrive.m %s/Tests/Contract/WTPClient.m -o %s "
        "$(gnustep-config --base-libs)" % (tree, tree, tree, WTPDRIVE),
        timeout=300, check=True, gnustep=True)


# -------------------------------------------------------------- helpers ---

def wtp(ctx, *commands, timeout=900):
    """Run protocol commands (each a list of words); returns one dict per
    command line printed, with ms and at as floats."""
    ensure_wtpdrive()
    words = []
    for c in commands:
        if words:
            words.append("--")
        words += ["'%s'" % str(w).replace("'", "'\\''") for w in c]
    p = ctx.session.tool(WTPDRIVE + " " + " ".join(words), as_user=True,
                         timeout=timeout)
    out = []
    for line in p.stdout.decode(errors="replace").splitlines():
        rec = dict(kv.split("=", 1) for kv in line.split() if "=" in kv)
        if "cmd" in rec:
            rec["ms"], rec["at"] = float(rec["ms"]), float(rec["at"])
        out.append(rec)
    done = [r for r in out if "cmd" in r]
    if p.returncode != 0 or len(done) != len(commands):
        raise SessionError("wtpdrive failed (%d): %s %s" % (
            p.returncode, p.stdout.decode(errors="replace")[-300:],
            p.stderr.decode(errors="replace")[-300:]))
    for r in done:
        if r["ok"] != "1" and r["cmd"] != "idle":
            raise SessionError("%s was refused: %s" % (r["cmd"], r.get("error")))
    return out


def fresh(ctx):
    """A started app without viewer windows, settled."""
    ctx.ensure_started()
    s = ctx.session
    app = s.procs.get("app")
    if app is None or app.poll() is not None:
        # The scenario before ended the app (a crash, the memory guard).
        s.stop_app()
        s.launch_app()
        ctx.settle()
        ctx.dismiss_alert()
    wtp(ctx, ["closeviewers"], ["idle", 60])
    ctx.viewers.clear()
    ctx.settle()


def rss_mb(ctx):
    return (sess_mod.status_kb(ctx.session.pid(), "VmRSS") or 0) / 1024.0


def pss_mb(ctx):
    return (sess_mod.status_kb(ctx.session.pid(), "Pss") or 0) / 1024.0


def start_profile(ctx, whole_system=False):
    """With AB_PROFILE=<directory> every measured span is recorded with
    `perf record` (call graphs from the debug information) into
    <directory>/<app>-<scenario>.data; read it with
    gershwin "perf report -i <file> --no-children".  The numbers of a
    profiled run are not for the table: recording costs time."""
    if not PROFILE_DIR:
        return None
    os.makedirs(PROFILE_DIR, exist_ok=True)
    name = getattr(ctx, "scenario", "span")
    # A scenario with several spans numbers the later ones.
    ctx.profiled = getattr(ctx, "profiled", []) + [name]
    count = ctx.profiled.count(name)
    out = "%s-%s%s.data" % (ctx.app, name, "" if count == 1 else "-%d" % count)
    chroot_out = "/tmp/ab-cache/profile/" + out
    os.makedirs(host_path("/tmp/ab-cache/profile"), exist_ok=True)
    # A launch has no process to attach to yet: the whole system is
    # recorded (read it with --comm WorkspaceNext or --comm Workspace).
    target = "-a" if whole_system else "-p %d" % ctx.session.pid()
    p = subprocess.Popen(
        sess_mod.chroot_argv("exec perf record -F %d --call-graph dwarf,8192 %s -o %s"
                             % (PROFILE_HZ, target, chroot_out), gnustep=False),
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(0.5)   # perf attaches
    return (p, host_path(chroot_out), os.path.join(PROFILE_DIR, out))


def stop_profile(profile):
    if profile is None:
        return
    p, written, wanted = profile
    p.send_signal(signal.SIGINT)
    try:
        p.wait(timeout=120)
    except subprocess.TimeoutExpired:
        p.kill()
    if os.path.exists(written) and os.path.abspath(written) != os.path.abspath(wanted):
        shutil.move(written, wanted)


class Span:
    """One measured action: CPU and memory before, then the result."""

    def __init__(self, ctx):
        self.ctx = ctx
        self.profile = start_profile(ctx)
        self.rss0 = rss_mb(ctx)
        self.helpers0 = ctx.session.helper_ticks()
        self.ticks0 = ctx.session.cpu_ticks()
        self.t0 = time.monotonic()

    def result(self, started_at=None, idle_at=None, **extra):
        """started_at and idle_at are wtpdrive times: the span begins when
        the driver made its call, not when the driver was started."""
        ctx = self.ctx
        quiet = ctx.settle(timeout=600.0)
        stop_profile(self.profile)
        t0 = started_at if started_at is not None else self.t0
        rss = rss_mb(ctx)
        if idle_at is not None:
            extra["idle"] = round((idle_at - t0) * 1000.0)
        extra["grow"] = round(rss - self.rss0, 1)
        helpers = (ctx.session.helper_ticks() - self.helpers0) * 1000.0 / CLK_TCK
        if helpers >= 10:
            extra["helpers"] = round(helpers)
        return {"wall_ms": max(quiet[0] - t0, 0.0) * 1000.0,
                "cpu_ms": (quiet[1] - self.ticks0) * 1000.0 / CLK_TCK,
                "rss_mb": rss, "extra": extra}


def began(lines, index=0):
    """When command number index of a wtpdrive run was sent."""
    done = [r for r in lines if "cmd" in r]
    return done[index]["at"] - done[index]["ms"] / 1000.0


def ended(lines):
    return [r for r in lines if "cmd" in r][-1]["at"]


def open_in_view(ctx, name, view):
    """Open a fixture folder in a view, unmeasured; returns the window."""
    path = "%s/%s" % (ctx.fixture_root, name)
    lines = wtp(ctx, ["open", path], ["idle", 600])
    win = lines[0]["window"]
    # The folder opens in the view it was last shown in, which an earlier
    # scenario may have chosen.
    if shown_view(ctx, win) != view:
        wtp(ctx, ["view", win, view], ["idle", 600])
    if view == "list":
        # And in the order it was last sorted in: by name, unless the
        # scenario sorts.
        wtp(ctx, ["menu", "View > Sort By > Name"], ["idle", 600])
    ctx.settle(timeout=600.0)
    return win


def shown_view(ctx, win):
    for r in wtp(ctx, ["windows"]):
        if r.get("number") == str(win):
            return r.get("viewType")
    return None


def xdo_window(ctx, name):
    return ctx.wait_window("^%s$" % name)


# ------------------------------------------------------------ scenarios ---

def launch(ctx):
    profile = start_profile(ctx, whole_system=True)
    s = ctx.session
    t0 = s.launch_app(wait=False)
    s.wait_ready(t0)
    ready = (time.monotonic(), s.cpu_ticks())
    quiet = ctx.settle()
    stop_profile(profile)
    ctx.dismiss_alert()
    pid = s.pid()
    return {"wall_ms": (ready[0] - t0) * 1000.0,
            "cpu_ms": quiet[1] * 1000.0 / CLK_TCK, "rss_mb": rss_mb(ctx),
            "extra": {"settled": round((quiet[0] - t0) * 1000.0),
                      "pss": round(pss_mb(ctx), 1),
                      "threads": sess_mod.thread_count(pid),
                      "xwindows": s.x_windows(),
                      "xpixmap_mb": s.x_pixmap_mb()}}


@scenario("launch_cold", "launch with the page cache dropped until the "
          "Desktop window is mapped (cpu: until idle; notes: resident and "
          "proportional size, threads, X windows and X pixmap memory at idle)",
          SUITE)
def launch_cold(ctx):
    s = ctx.session
    if ctx.started:
        s.stop_app()
    else:
        ctx.start_session(launch_app=False)
    subprocess.run("sync; echo 3 > /proc/sys/vm/drop_caches", shell=True)
    return launch(ctx)


@scenario("launch_warm", "launch again in the same session, files cached", SUITE)
def launch_warm(ctx):
    s = ctx.session
    if not ctx.started:
        ctx.start_session(launch_app=True)
        ctx.settle()
    s.stop_app()
    time.sleep(0.5)
    return launch(ctx)


@scenario("first_window", "the first folder window after a launch (100 "
          "files, icon view): what is only set up when first used", SUITE)
def first_window(ctx):
    s = ctx.session
    if not ctx.started:
        ctx.start_session(launch_app=False)
    s.stop_app()
    time.sleep(0.5)
    s.launch_app()
    ctx.settle()
    ctx.dismiss_alert()
    path = "%s/%s" % (ctx.fixture_root, folder(100))
    span = Span(ctx)
    lines = wtp(ctx, ["open", path], ["idle", 600])
    return span.result(began(lines), ended(lines), to_window=round(lines[0]["ms"]))


@scenario("idle", "the app left alone for AB_IDLE_SECONDS (60): cpu, and in "
          "the notes its wakeups per second (context switches of all threads)",
          SUITE)
def idle(ctx):
    fresh(ctx)
    s = ctx.session
    pid = s.pid()
    helpers0 = s.helper_ticks()
    profile = start_profile(ctx)
    ticks0, switches0, t0 = s.cpu_ticks(), sess_mod.context_switches(pid), time.monotonic()
    time.sleep(IDLE_SECONDS)
    seconds = time.monotonic() - t0
    stop_profile(profile)
    return {"wall_ms": seconds * 1000.0,
            "cpu_ms": (s.cpu_ticks() - ticks0) * 1000.0 / CLK_TCK,
            "rss_mb": rss_mb(ctx),
            "extra": {"wakeups_per_s": round(
                (sess_mod.context_switches(pid) - switches0) / seconds, 1),
                "helpers": round((s.helper_ticks() - helpers0) * 1000.0 / CLK_TCK)}}


def make_open(count, view):
    name = "open_%d_%s" % (count, view)

    @scenario(name, "open a folder of %d files in %s view until idle; then "
              "close it (kept: MB not given back)" % (count, view), SUITE)
    def run(ctx):
        if count > SIZE_LIMIT:
            raise SessionError("skipped: over AB_DEEP_MAX_FILES")
        fresh(ctx)
        path = "%s/%s" % (ctx.fixture_root, folder(count))
        # Both apps keep the view per folder: show it once in the view,
        # close, and measure the next opening.
        win = open_in_view(ctx, folder(count), view)
        wtp(ctx, ["close", win], ["idle", 600])
        ctx.settle(timeout=600.0)
        span = Span(ctx)
        lines = wtp(ctx, ["open", path], ["idle", 600])
        win = lines[0]["window"]
        res = span.result(began(lines), ended(lines), to_window=round(lines[0]["ms"]))
        got = shown_view(ctx, win)
        if got != view:
            raise SessionError("%s opened in %s view, not %s" % (name, got, view))
        wtp(ctx, ["close", win], ["idle", 600])
        ctx.settle(timeout=600.0)
        time.sleep(1.0)   # an idle heap trim, if the app has one
        res["extra"]["kept"] = round(rss_mb(ctx) - span.rss0, 1)
        return res
    return run


for _count in SIZES:
    for _view in VIEWS:
        make_open(_count, _view)


def make_scroll(view):
    @scenario("scroll_10000_%s" % view, "150 wheel clicks down and 150 up "
              "over 10,000 files in %s view (wall is mostly pacing; compare "
              "cpu)" % view, SUITE)
    def run(ctx):
        fresh(ctx)
        open_in_view(ctx, folder(10000), view)
        s = ctx.session
        wid = xdo_window(ctx, folder(10000))
        w, h = s.geometry(wid)[:2]
        # A quarter in from the left: over the first column in column view.
        cmd = ("xdotool mousemove --window %d %d %d "
               "click --repeat 150 --delay 5 5 "
               "click --repeat 150 --delay 5 4" % (wid, w // 2, h * 2 // 3))
        span = Span(ctx)
        s.tool(cmd, timeout=300)
        return span.result(sent=round((time.monotonic() - span.t0) * 1000.0))
    return run


for _view in VIEWS:
    make_scroll(_view)


@scenario("resize_1000_icons", "a window of 1,000 icons set to 20 sizes, "
          "each until idle", SUITE)
def resize_1000_icons(ctx):
    fresh(ctx)
    win = open_in_view(ctx, folder(1000), "icon")
    commands = []
    for i in range(20):
        # Widths from 330 to 710 in an order that changes the column count
        # every time; heights follow.
        width = 330 + ((i * 7) % 20) * 20
        commands += [["frame", win, 20, 60, width, 300 + (i % 5) * 40], ["idle", 60]]
    span = Span(ctx)
    lines = wtp(ctx, *commands)
    return span.result(began(lines), ended(lines))


def make_sort(column):
    @scenario("sort_10000_%s" % column.lower().replace(" ", "_"),
              "sort 10,000 files in list view by %s (View > Sort By)" % column,
              SUITE)
    def run(ctx):
        fresh(ctx)
        open_in_view(ctx, folder(10000), "list")
        # Sorting by the column already sorted by would do nothing.
        other = "Size" if column != "Size" else "Name"
        wtp(ctx, ["menu", "View > Sort By > " + other], ["idle", 120])
        ctx.settle()
        span = Span(ctx)
        lines = wtp(ctx, ["menu", "View > Sort By > " + column], ["idle", 120])
        return span.result(began(lines), ended(lines))
    return run


for _column in SORT_COLUMNS:
    make_sort(_column)


@scenario("thumbnails_%d" % PICTURES, "open a folder of %d pictures "
          "(1600x1200 JPEG) in icon view until all thumbnails are made"
          % PICTURES, SUITE)
def thumbnails(ctx):
    fresh(ctx)
    path = "%s/pics%d" % (ctx.fixture_root, PICTURES)
    span = Span(ctx)
    lines = wtp(ctx, ["open", path], ["idle", 600])
    res = span.result(began(lines), ended(lines))
    # Scroll through, so pictures that are only decoded when shown are too.
    s = ctx.session
    wid = xdo_window(ctx, "pics%d" % PICTURES)
    w, h = s.geometry(wid)[:2]
    scroll = Span(ctx)
    s.tool("xdotool mousemove --window %d %d %d click --repeat 60 --delay 30 5"
           % (wid, w // 2, h * 2 // 3), timeout=300)
    through = scroll.result()
    res["extra"]["scroll_cpu"] = round(through["cpu_ms"])
    res["extra"]["scroll_wall"] = round(through["wall_ms"])
    res["extra"]["grow"] = round(through["rss_mb"] - span.rss0, 1)
    res["rss_mb"] = through["rss_mb"]
    wtp(ctx, ["close", lines[0]["window"]], ["idle", 600])
    ctx.settle()
    time.sleep(1.0)
    res["extra"]["kept"] = round(rss_mb(ctx) - span.rss0, 1)
    return res


@scenario("select_all_10000", "Edit > Select All in 10,000 icons", SUITE)
def select_all(ctx):
    fresh(ctx)
    open_in_view(ctx, folder(10000), "icon")
    span = Span(ctx)
    lines = wtp(ctx, ["menu", "Edit > Select All"], ["idle", 120])
    return span.result(began(lines), ended(lines))


@scenario("type_select_10000", "type file07777 into 10,000 icons (selects "
          "by name as typed)", SUITE)
def type_select(ctx):
    fresh(ctx)
    win = open_in_view(ctx, folder(10000), "icon")
    span = Span(ctx)
    lines = wtp(ctx, ["keys", win, "file07777"], ["idle", 120])
    return span.result(began(lines), ended(lines))


def make_arrows(view):
    @scenario("arrow_keys_10000_%s" % view, "the Down key 20 times in 10,000 "
              "files in %s view, each until idle (wall has about 200 ms of "
              "waiting per key; compare cpu)" % view, SUITE)
    def run(ctx):
        fresh(ctx)
        win = open_in_view(ctx, folder(10000), view)
        commands = []
        for _ in range(20):
            commands += [["keys", win, "{down}"], ["idle", 60]]
        span = Span(ctx)
        lines = wtp(ctx, *commands)
        return span.result(began(lines), ended(lines))
    return run


for _view in VIEWS:
    make_arrows(_view)


def make_change(view):
    @scenario("change_10_in_10000_%s" % view, "ten files created one after "
              "the other (200 ms apart) in an open folder of 10,000 in %s "
              "view: what a change costs" % view, SUITE)
    def run(ctx):
        fresh(ctx)
        open_in_view(ctx, folder(10000), view)
        d = "%s/%s" % (ctx.fixture_root, folder(10000))
        span = Span(ctx)
        ctx.session.tool("for i in 0 1 2 3 4 5 6 7 8 9; do : > %s/new$i.txt; "
                         "sleep 0.2; done" % d, as_user=True, check=True)
        return span.result()
    return run


for _view in ("icon", "list"):
    make_change(_view)


def paste_copy(ctx, source, dest, done, what):
    """Copy everything in source to dest through Edit > Copy and Paste;
    done() says when the copy is complete.  Returns the result with the
    time of a plain cp -a of the same data in the notes."""
    fresh(ctx)
    s = ctx.session
    src = "%s/%s" % (ctx.fixture_root, source)
    dst = "%s/%s" % (ctx.fixture_root, dest)
    reference = dst + ".cp"
    t0 = time.monotonic()
    s.tool("cp -a %s %s" % (src, reference), as_user=True, timeout=1800, check=True)
    plain = time.monotonic() - t0
    shutil.rmtree(host_path(reference), ignore_errors=True)
    lines = wtp(ctx, ["open", src], ["idle", 600])
    wtp(ctx, ["menu", "Edit > Select All"], ["idle", 120],
        ["menu", "Edit > Copy"], ["idle", 120])
    lines = wtp(ctx, ["open", dst], ["idle", 120])
    ctx.settle()
    span = Span(ctx)
    lines = wtp(ctx, ["menu", "Edit > Paste"])
    end = time.monotonic() + 1800
    while not done(host_path(dst)):
        if time.monotonic() > end:
            raise SessionError("%s: copy incomplete" % what)
        time.sleep(0.02)
    copied = time.monotonic()
    return span.result(began(lines), cp_a=round(plain * 1000.0),
                       copied=round((copied - began(lines)) * 1000.0))


@scenario("copy_10000", "copy 10,000 files of 64 bytes (Copy, Paste) until "
          "all exist and the app is idle; notes: cp -a of the same", SUITE)
def copy_10000(ctx):
    return paste_copy(
        ctx, "copy10k", "copy10kdst",
        lambda d: sum(1 for n in os.listdir(d) if n.startswith("file")) >= COPY_COUNT,
        "copy_10000")


@scenario("copy_huge", "copy one file of AB_HUGE_MB (2048) MB (Copy, Paste) "
          "until all of it is allocated and the app is idle; notes: cp -a",
          SUITE)
def copy_huge(ctx):
    ctx.ensure_started()
    size = HUGE_MB << 20
    free = shutil.disk_usage(host_path("/tmp")).free
    if free < 2 * size + (3 << 30):
        raise SessionError("copy_huge needs %d MB free, host has %d MB"
                           % ((2 * size + (3 << 30)) >> 20, free >> 20))
    s = ctx.session
    src_dir = host_path(ctx.fixture_root + "/hugesrc")
    dst_dir = host_path(ctx.fixture_root + "/hugedst")
    try:
        os.makedirs(src_dir)
        os.makedirs(dst_dir)
        block = os.urandom(1 << 20)  # real bytes, not a sparse file
        with open(os.path.join(src_dir, "huge.bin"), "wb") as f:
            for _ in range(HUGE_MB):
                f.write(block)
        os.system("chown -R %d:%d %s %s" % (s.uid, s.uid, src_dir, dst_dir))
        os.sync()

        def done(d):
            p = os.path.join(d, "huge.bin")
            return os.path.exists(p) and os.stat(p).st_blocks * 512 >= size

        res = paste_copy(ctx, "hugesrc", "hugedst", done, "copy_huge")
        res["extra"]["mb_per_s"] = round(HUGE_MB * 1000.0 / res["extra"]["copied"])
        if os.system("cmp -s %s/huge.bin %s/huge.bin" % (src_dir, dst_dir)) != 0:
            raise SessionError("the copy differs from the source")
        return res
    finally:
        try:
            wtp(ctx, ["closeviewers"], ["idle", 60])
        except SessionError:
            pass
        shutil.rmtree(src_dir, ignore_errors=True)
        shutil.rmtree(dst_dir, ignore_errors=True)
