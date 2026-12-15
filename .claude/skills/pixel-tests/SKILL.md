---
name: pixel-tests
description: Write or fix ObjectTesting tests that draw a view (FSNIcon, plates, labels, progress rows) into a bitmap and measure its pixels. Use when a drawing change in FSNode, Operation or Workspace needs a red-first test, or when such a test passes locally but fails in CI.
---

# Pixel-measuring tests

Drawing changes (name plates, label spacing, badges, selection looks) are
tested by drawing the real view offscreen and measuring rows and columns of
the result. Examples: `Tests/FSNodeIcons/t_FSNIconSelectionLook.m`,
`Tests/FSNodeIcons/t_FSNNamePlateCentered.m`.

## Drawing the view

```objc
[NSApplication sharedApplication];
win = [[NSWindow alloc] initWithContentRect:frame styleMask:NSBorderlessWindowMask
                                    backing:NSBackingStoreBuffered defer:NO];
[[win contentView] addSubview:container];   // stub container, see below
[container addSubview:icon];
[icon lockFocus];
[[NSColor whiteColor] set];
NSRectFill([icon bounds]);
[icon drawRect:[icon bounds]];
rep = [[[NSBitmapImageRep alloc] initWithFocusedViewRect:[icon bounds]] autorelease];
[icon unlockFocus];
```

- The window is never ordered in, so no window manager is needed.
- Bitmap row 0 is the view's TOP. For a non-flipped view, row = `pixelsHigh - 1 - y`.
- Convert every pixel with `colorUsingColorSpaceName:NSCalibratedRGBColorSpace` before
  reading components.
- A stub container (an `NSView` subclass in the test) answers what the icon asks
  of its container: `backgroundColor`, `drawsSelectionInactive`.

## Rules that keep the test honest

- **Compare with the code's own colors and measures**, not literals:
  `FSNSelectionPlateColor(YES)`, `FSNNamePlateHeight(font)`, `FSNWrappedLinePitch(font)`.
  Themes differ between the live desktop (Eau) and CI (default theme), so the
  test must hold for either.
- **CI runs the default GNUstep theme, not Eau.** Check both locally before
  pushing by running the built tool with `-GSTheme GNUstep`. In that theme the
  plate falls back to system colors. Fill the background with a color that
  neither the plate nor its text has (magenta), and look for text by the
  plate's text color (`FSNSelectionPlateTextColor(YES)`), not by "white".
- **Scan only the region under test.** Start below the icon image
  (`[icon iconBounds]`), and look for text only between the plate's left and
  right edges on the row. The icon image's colors depend on the icon theme. On
  the CI runners they matched the selection color, so a whole-bitmap scan
  found a "plate" inside the image.
- **Pick test strings for what they measure.** Capitals only ("SYSTEM DISK")
  give cap height to baseline. Lower case without dotted letters
  ("pygmy spy") gives x-height to descender tips. An `i` or `j` dot counts as
  a separate run of text rows.
- **Thresholds:** plate color within 0.05 on red and blue; text white above 0.85
  on all three components. Anti-aliased edges fall in between, so assert room
  of at least 1 px, not exact edges, unless the code places them exactly.
- **NSLog the measured rows** (plate top and bottom, text runs) in the
  measuring helper. The CI log then shows the numbers when an assertion
  fails, which saves a guessing round.

## Fonts

Labels use `[NSFont systemFontOfSize:]`, which is Inter-Medium on Gershwin
(`NSFont` in `GlobalDefaults/NSGlobalDomain.plist`). Fontconfig only finds Inter
with `FONTCONFIG_PATH=/System/Library/Preferences` and
`FONTCONFIG_FILE=/System/Library/Preferences/fonts.conf`. `Tests/run-suites.sh`
sets both and stops when Inter is missing. When you run one test with
`gnustep-tests`, export them yourself. Without them a fallback font with other
metrics is measured.

Inter-Medium metrics (`ascender`/`descender`/`capHeight`/`defaultLineHeightForFont`):

| pt | asc | desc | cap | line height |
|----|-----|------|-----|-------------|
| 10 | 10  | -3   | 8   | 12          |
| 12 | 12  | -3   | 9   | 15          |
| 14 | 14  | -4   | 11  | 17          |

## Workflow

1. Write the test and see it fail for the reason you expect (red). Stash only the
   implementation files (`git stash push <files>`), not the test.
2. Implement, rebuild the framework (`gmake` in `FSNode/`), and rerun the single test.
   The test tools link against the build tree, not the installed framework.
3. Run the affected suites through `sh Tests/run-suites.sh <Suite>`. This is the same
   path CI takes, with a private Xvfb and the font environment.
4. Install, restart Workspace, and compare a screenshot of the live desktop
   with the test's numbers. Measure plate and text rows in the screenshot the
   same way as the test does.
