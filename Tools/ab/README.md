# A/B harness

Runs the current Workspace ("old") and the rewrite ("new") in identical,
isolated sessions and compares them.  Python 3 standard library plus the
tools already in the chroot (Xvfb, xdotool, ImageMagick `import`,
dbus-daemon, setpriv).  Run it on the host as root; it enters `/gershwin`
itself (via the `gershwin` wrapper's bind mounts).

    Tools/ab/run perf     --app old|new|both [--runs 5] [--suite ab|deep] [--scenarios a,b] [--scale 1.0] [--theme Eau]
    Tools/ab/run perf     --list            # every scenario with its suite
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

## The deep suite

`Tools/ab/run perf --suite deep --app both --runs 3` measures what the A/B
chain does not: launch, the cost of doing nothing, folders of 100 to 50,000
files in every view, and what memory comes back.  It is not part of any CI
job (a full run of both apps takes about an hour and wants a quiet host).
Every deep scenario stands alone: it closes all viewer windows first, and
starts the app again if the scenario before ended it.  The actions go
through the test protocol (`wtpdrive.m`, built into `/tmp/ab-cache` on first
use from `Tests/Contract/WTPClient.m`), which both apps answer, so the same
action is measured in each; scrolling uses real wheel events.

`wall` runs from the call of the action to the moment the app burns no CPU
any more, `cpu` is utime+stime of the app over that span (all threads),
`rss` is the resident size at the end (current, not the peak).  The notes
hold: `idle` (ms until the app's own `-waitForIdle:` answers), `grow` (MB
the action added), `kept` (MB still held after the window was closed and the
app settled), `helpers` (CPU ms of the session's other processes, such as a
copy helper), and per scenario:

| name | measures |
|---|---|
| launch_cold | launch after `drop_caches` until the Desktop window is mapped; cpu until idle. Notes: `settled`, `pss` (MB, from smaps_rollup), `threads`, `xwindows` and `xpixmap_mb` (windows and pixmap memory the X server holds for the app, from `xrestop`) |
| launch_warm | the app ended and launched again in the same session |
| first_window | a fresh launch, then the first folder window (100 files): what is set up on first use |
| idle | the app left alone for 60 s (`AB_IDLE_SECONDS`): cpu, and `wakeups_per_s` (context switches of all its threads) |
| open_N_VIEW | N of 100, 1000, 10000, 50000; VIEW of icon, list, column: open the folder in that view until idle (`to_window`: ms until the open call returned), then close it (`kept`). The view is the one the folder was last shown in, which both apps keep |
| scroll_10000_VIEW | 150 wheel clicks down and 150 up; wall is mostly the pacing, compare cpu |
| resize_1000_icons | a window of 1,000 icons set to 20 sizes, each until idle; compare cpu |
| sort_10000_COLUMN | View > Sort By > Name, Date Modified, Size, Kind in list view |
| thumbnails_500 | open a folder of 500 pictures (1600x1200 JPEG, 20 distinct ones) until idle, then scroll through it (`scroll_cpu`, `scroll_wall`) |
| select_all_10000 | Edit > Select All in 10,000 icons |
| type_select_10000 | nine characters typed into 10,000 icons |
| arrow_keys_10000_VIEW | the Down key 20 times, each until idle; compare cpu |
| change_10_in_10000_VIEW | ten files created 200 ms apart in the open folder (icon, list) |
| copy_10000 | Copy and Paste of 10,000 files of 64 bytes; `cp_a` is a plain `cp -a` of the same folder, `copied` the time until all files exist |
| copy_huge | Copy and Paste of one file of 2048 MB (`AB_HUGE_MB`) of random bytes, compared with `cmp`; needs twice that plus 3 GB free; `cp_a`, `copied`, `mb_per_s` |

Environment: `AB_OLD_APP` and `AB_NEW_APP` name the binaries (in-chroot
paths; by default the builds of this checkout, a linked worktree included,
and the installed Workspace when the tree has no old build; a WorkspaceNext
built in a tree runs against that tree's frameworks).
`AB_DEEP_MAX_FILES=10000` skips the 50,000-file rows, `AB_RSS_LIMIT_MB`
(4096) ends an app that grows past it.  `AB_PROFILE=<dir>` records every
measured span with `perf record` (dwarf call graphs, `AB_PROFILE_HZ`,
default 299) into `<dir>/<app>-<scenario>.data` (`-2` for a scenario's
second span); a launch is recorded for the whole system.  `perf report`
has to run where the binaries are, so name a directory the chroot sees
(such as `/gershwin/tmp/ab-cache/profile`) and read a file by its path in
the chroot:

    gershwin "perf report -i /tmp/ab-cache/profile/new-open_10000_list.data \
        --no-children --comm WorkspaceNext | head -80"

and do not take table numbers from a profiled run.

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
