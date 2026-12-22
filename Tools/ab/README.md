# A/B harness

Runs the current Workspace ("old") and the rewrite ("new") in identical,
isolated sessions and compares them.  Python 3 standard library plus the
tools already in the chroot (Xvfb, xdotool, ImageMagick `import`,
dbus-daemon, setpriv).  Run it on the host as root; it enters `/gershwin`
itself (via the `gershwin` wrapper's bind mounts).

    Tools/ab/run perf     --app old|new|both [--runs 5] [--scenarios a,b] [--scale 1.0] [--theme Eau]
    Tools/ab/run shots    --app old|new|both [--scale 1.0,1.2] [--theme default,Eau]
    Tools/ab/run contract --app old|new [--suite Contract]
    Tools/ab/session.py start --app old   # prints JSON; stop with: session.py stop '<json>'
    Tools/ab/pixeldiff.py A.png B.png [--mask x,y,w,h] [--threshold 8] [--tolerance 0.001] [--out diff.png]

Results land in `Tools/ab/results/<timestamp>-<kind>/` (git-ignored) unless
`--out` is given.  `new` reports "rewrite app not built yet" (exit 0) until
`rewrite/Workspace/WorkspaceNext.app/WorkspaceNext` exists.

## Isolation

Each session is one slot (0-11): user `abrun<N>` (created on first use),
display `:70+N`, a private session bus, the window manager, and a scratch
account home `/tmp/ab/run-<N>` inside the chroot.  GNUstep takes the home
from the passwd entry and ignores `$HOME`, so the harness points the user's
passwd home at the scratch dir for the run (`usermod -d`) and resets it
afterwards.  The message-port name-server directory of the user is wiped
before and after a run (a killed process leaves its lock behind).  Only
processes of that uid are signalled; the live desktop (:99, user tester) is
never touched.  Parallel runs take different slots.  Fixtures are copied
into the run directory because the app writes `.DS_Store` into every folder
it opens.  The run directory name is fixed per slot so path bars and window
titles are identical between runs.

`--scale` and `--theme` are written to the scratch `NSGlobalDomain.plist`.
Theme `default` means "leave the system setting" (Eau today).

## Perf scenarios (median of N runs, fresh session per run)

All scenarios of a run share one session and run in this order.  `wall` is
the time until the app is quiet again (at most 1 tick of CPU per 100 ms for
500 ms), `cpu` is utime+stime of the app process over the same span (10 ms
resolution), `rss` is VmHWM at the end (cumulative peak, so later rows
include earlier ones).  Helper processes (ddbd, fswatcher) are not counted.

| name | measures |
|---|---|
| cold_start | launch of the binary with `-d` until the Desktop window is mapped (extra: time until idle) |
| open_10k | `wopen` of a folder with 10,000 empty files until the window is mapped and the app is idle (extra: time to window) |
| live_resize | the resize corner of the open 10k viewer dragged with the mouse 110 px inward and back in 2 px steps through the window manager (111 steps, 10 ms apart, so wall is mostly the pacing; compare cpu) |
| scroll_10k | mouse wheel over the open 10k viewer, 150 clicks down then 150 up (wall is mostly the 1.6 s of pacing; compare cpu) |
| select_all_10k | Alt+A in the 10k viewer until idle |
| get_info_10k | Alt+I on the 10k selection until the "Summary Info" panel is mapped and the app is idle (extra: time to window) |
| copy_1k | Alt+A, Alt+C in a folder of 1,000 small files, Alt+V in an empty second folder, until all 1,000 files exist and the app is idle (extra: time to files). Both apps do this through Edit > Copy/Paste |
| copy_large | Alt+A, Alt+C in a folder of 4 files of 64 MB, Alt+V in an empty second folder, until all 256 MB are allocated in the copy and the app is idle (extra: time to bytes). PLAN 6.3 says 1 GB; the host disk is too small for 1 GB twice, so it is 256 MB. The data is written into the run directory by the scenario (4 x 64 MB, random bytes), compared with `cmp` after the measurement, and removed again (the viewers are closed first); the scenario refuses to start with less than 2.6 GB free |
| close_10k | Alt+W on that viewer until its window is gone (extra: time to idle) |

`search_10k` runs after `close_10k` (it reopens the 10k viewer unmeasured):
click the toolbar Search field (800x600 viewer, same spot in both apps),
type `file09999` and press Return, until idle (wall includes the 180 ms of
typing, extra: send time).  The trigger is identical but the apps differ in
behavior: the old one turns the viewer into a "Searching" window (a
recursive File Name search), the new one filters the open folder in place.

Key scenarios first click a gap between two icons (`Context.focus_view`) so
the icon view is the first responder.  When the host disk is nearly full
both apps open a modal "Low Disk Space" panel at launch that swallows all
keys; `Context.dismiss_alert` clicks its OK button after start (a no-op when
there is no panel).

`AB_BIG_COUNT=2000` runs the 10k scenarios (open, live_resize, scroll,
select_all, get_info, close) on a folder of that many files instead
(`files2000`, cached next to `files10k`); `search_10k` still types
`file09999`, which only the 10k folder has.  `AB_NEW_APP` points the `new`
slot at another binary inside the chroot.

### Adding a scenario

In `perf.py`:

    @scenario("name", "one line description")
    def my_scenario(ctx):
        wid = ctx.ensure_viewer()        # unmeasured setup, cached
        start = ctx.begin()
        ...                              # act: ctx.session.tool("xdotool ..."), wopen, WTP calls
        quiet = ctx.settle()             # (time, cpu ticks) where the app went idle
        return ctx.finish(start, at=quiet, anything_else=value)

`ctx.session` offers `tool(script, as_user=False)` (a shell command in the
chroot against this display; `as_user=True` runs as the session user, which
anything that talks to the app over Distributed Objects needs),
`find_windows(regex, pid)`, `geometry(wid)`, `screenshot(path)`, `pid()`.
Registry order is execution order.  A WTP-based scenario connects with the
`WTPClient` in `Tests/Contract` from a small tool run `as_user=True`; the
display, user and home are in `ctx.session.env()`.

## Shots

Per app, scale and theme: empty desktop, the `small` fixture in icon view
(Alt+1) and in list view (Alt+2), each after the app is idle.  With
`--app both` every shot is compared with `pixeldiff` (threshold 8 per
channel, tolerance 0.1 %) and a diff image `diff_*.png` is written.  A mask
for the animated CPU-graph Dock tile is applied by default
(`DEFAULT_MASKS` in `run`; `--mask x,y,w,h` replaces it,
`--no-default-mask` removes it).

## Contract

Starts a session and runs `gnustep-tests <suite>` as the session user on a
private copy of `Tests/<suite>` with `WTP_DISPLAY`, `WTP_USER`, `WTP_APP`,
`WTP_HOME` and `TMPDIR` exported.  The checkout is not written to; logs are
copied to the results directory.  With no `t_*.m` in the suite it prints so
and exits 0.
