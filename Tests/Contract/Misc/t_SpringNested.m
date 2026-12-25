/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_SpringNested.m - one real pointer drag from the desktop through two
 * folders that spring open, one inside the other, dropped into the
 * innermost one: the windows sprung for the drag stay open while the
 * pointer works its way down (S-CORE-095), and the file arrives where it
 * was released (S-CORE-096).  Space springs a folder at once (S-CORE-093).
 * A folder that springs open in the window the drag started from takes the
 * file dropped on its background (S-CORE-096), and a drag from another
 * program springs a desktop folder and drops in the window it opened, also
 * the next time (S-CORE-117). */

#import "../DragSupport.h"
#import "MiscSupport.h"
#import "Testing.h"
#import "WTPExpect.h"
#import <AppKit/AppKit.h>

#define SNSTR(x) WTPStr(x)

static BOOL Poll(BOOL (^cond)(void), NSTimeInterval secs)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow:secs];

  while (!cond() && [until timeIntervalSinceNow] > 0) {
    usleep(200000);
  }
  return cond();
}

static NSString *Listing(NSString *dir)
{
  NSMutableArray *names = [NSMutableArray array];

  for (NSString *n in [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL]
           sortedArrayUsingSelector:@selector(compare:)]) {
    if (![n hasPrefix:@"."]) {
      [names addObject:n];
    }
  }
  return [names componentsJoinedByString:@","];
}

/* The screen rect (origin bottom left) of the shown application window
 * carrying title, as the X server has it; NSZeroRect when none does.  The
 * window manager's frame keeps the first title a window had, so only
 * windows with the application's class count.  The protocol is not asked
 * while a drag is held, as the application may not answer it then. */
static NSRect XFrame(NSString *title)
{
  NSString *out = DGShell([NSString
      stringWithFormat:@"for id in $(xwininfo -root -tree | grep '\"%@\": (\"' | "
                       @"awk '{print $1}'); do xwininfo -id $id | "
                       @"awk '/Absolute upper-left X/{x=$4} /Absolute upper-left Y/{y=$4} "
                       @"/Width:/{w=$2} /Height:/{h=$2} /Map State: IsViewable/{v=1} "
                       @"END{if (v) print x, y, w, h}'; done | head -n 1",
                       title]);
  int x = 0, y = 0, w = 0, h = 0;

  if (sscanf([out UTF8String], "%d %d %d %d", &x, &y, &w, &h) != 4 || w <= 0 || h <= 0) {
    return NSZeroRect;
  }
  return NSMakeRect(x, DGScreenHeight() - y - h, w, h);
}

static BOOL Shown(NSString *title)
{
  return !NSIsEmptyRect(XFrame(title));
}

static NSNumber *Desktop(WTPClient *c)
{
  for (NSDictionary *w in MSPlain([c.app windows])) {
    if ([[w objectForKey:WTPWindowKind] isEqual:WTPKindDesktop]) {
      return [w objectForKey:WTPWindowNumber];
    }
  }
  return nil;
}

/* Opens dir in a window of its own at frame, icons, and answers where the
 * icon of name sits from the top left of the window's X frame; the window
 * closes again and opens there the next time. */
static NSPoint Measure(WTPClient *c, NSString *dir, NSRect frame, NSString *name)
{
  NSNumber *w = [[c.app openFolder:dir newBrowser:NO] objectForKey:WTPKeyWindow];
  NSPoint icon, offset = NSZeroPoint;
  NSRect x;

  [c waitUntilIdle:20.0];
  [c.app setViewType:WTPViewTypeIcon ofWindow:w];
  [c.app setFrame:NSStringFromRect(frame) ofWindow:w];
  [c waitUntilIdle:20.0];
  usleep(600000);
  x = XFrame([dir lastPathComponent]);
  if (name != nil && !NSIsEmptyRect(x)) {
    icon = DGItemPoint(c, w, name);
    offset = NSMakePoint(icon.x - NSMinX(x), icon.y - NSMaxY(x));
  }
  [c.app closeWindow:w];
  [c waitUntilIdle:10.0];
  usleep(400000);
  return offset;
}

/* Where in the window titled title the offset Measure gave lies now. */
static NSPoint At(NSString *title, NSPoint offset)
{
  NSRect x = XFrame(title);

  return NSMakePoint(NSMinX(x) + offset.x, NSMaxY(x) + offset.y);
}

/* An empty spot of the window titled title, near its lower right. */
static NSPoint EmptyAt(NSString *title)
{
  NSRect x = XFrame(title);

  return NSMakePoint(NSMaxX(x) - 50, NSMinY(x) + 60);
}

/* Run as another program (the test started again with --drag-source): a
 * window titled sn-source whose content starts a file drag of path, as a
 * user drags a file out of any application. */
@interface SNSourceView : NSView
{
  NSString *path;
}
- (id)initWithFrame:(NSRect)frame path:(NSString *)aPath;
@end

@implementation SNSourceView

- (id)initWithFrame:(NSRect)frame path:(NSString *)aPath
{
  if ((self = [super initWithFrame:frame]) != nil) {
    path = [aPath copy];
  }
  return self;
}

- (void)dealloc
{
  [path release];
  [super dealloc];
}

- (void)drawRect:(NSRect)rect
{
  [[NSColor orangeColor] set];
  NSRectFill([self bounds]);
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
  return YES;
}

- (NSDragOperation)draggingSourceOperationMaskForLocal:(BOOL)local
{
  return NSDragOperationCopy | NSDragOperationMove | NSDragOperationLink;
}

- (void)mouseDown:(NSEvent *)event
{
}

- (void)mouseDragged:(NSEvent *)event
{
  NSPasteboard *board = [NSPasteboard pasteboardWithName:NSDragPboard];
  NSImage *image = [[NSWorkspace sharedWorkspace] iconForFile:path];

  [board declareTypes:[NSArray arrayWithObject:NSFilenamesPboardType] owner:nil];
  [board setPropertyList:[NSArray arrayWithObject:path] forType:NSFilenamesPboardType];
  [image setSize:NSMakeSize(32, 32)];
  [self dragImage:image
               at:[self convertPoint:[event locationInWindow] fromView:nil]
           offset:NSZeroSize
            event:event
       pasteboard:board
           source:self
        slideBack:NO];
}

@end

static int SourceMain(const char *path)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSWindow *window;
  SNSourceView *view;

  [NSApplication sharedApplication];
  /* Wide enough that the title is not shortened. */
  window = [[NSWindow alloc] initWithContentRect:NSMakeRect(10, 40, 160, 90)
                                       styleMask:NSTitledWindowMask
                                         backing:NSBackingStoreBuffered
                                           defer:NO];
  view = [[SNSourceView alloc] initWithFrame:NSMakeRect(0, 0, 160, 90)
                                        path:[NSString stringWithUTF8String:path]];
  [window setTitle:@"sn-source"];
  [window setContentView:view];
  [view release];
  [window orderFrontRegardless];
  [NSApp run];
  [pool release];
  return 0;
}

/* The other program, started with the display the test drives. */
static NSTask *StartSource(NSString *path)
{
  NSMutableDictionary *env =
      [[[[NSProcessInfo processInfo] environment] mutableCopy] autorelease];
  NSTask *task = [[[NSTask alloc] init] autorelease];

  [env setObject:DGDisplay() forKey:@"DISPLAY"];
  [task setLaunchPath:[[NSBundle mainBundle] executablePath]];
  [task setArguments:[NSArray arrayWithObjects:@"--drag-source", path, nil]];
  [task setEnvironment:env];
  [task launch];
  return task;
}

/* The middle of the shown window titled title. */
static NSPoint Middle(NSString *title)
{
  NSRect x = XFrame(title);

  return NSMakePoint(NSMidX(x), NSMidY(x));
}

/* One drag of the source's file onto the desktop folder at onFolder: rests
 * there until the folder's window shows, then drops on that window's
 * background.  Whether the window showed. */
static BOOL DragFromSource(NSPoint onFolder, NSString *folderTitle)
{
  NSPoint from = Middle(@"sn-source");
  BOOL sprang;

  DGPressAndMove(from, onFolder);
  sprang = Poll(
      ^BOOL {
        return Shown(folderTitle);
      },
      4.0);
  usleep(500000);
  if (sprang) {
    DGMoveTo(onFolder, EmptyAt(folderTitle));
    usleep(800000);
  }
  DGRelease();
  return sprang;
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool;
  NSFileManager *fm;
  WTPClient *client;

  if (argc == 3 && strcmp(argv[1], "--drag-source") == 0) {
    return SourceMain(argv[2]);
  }
  pool = [NSAutoreleasePool new];
  fm = [NSFileManager defaultManager];
  client = [WTPClient connectWithTimeout:3.0];
  NSString *desk = [NSHomeDirectory() stringByAppendingPathComponent:@"Desktop"];
  NSString *outer = [desk stringByAppendingPathComponent:@"sn-outer"];
  NSString *middle = [outer stringByAppendingPathComponent:@"sn-middle"];
  NSString *inner = [middle stringByAppendingPathComponent:@"sn-inner"];
  NSString *file = [desk stringByAppendingPathComponent:@"sn-file.txt"];
  NSPoint toMiddle, toInner, from, onOuter, onMiddle, onInner, drop;
  NSNumber *dn;

#define NEEDS_APP                                                                                  \
  if (client == nil) {                                                                             \
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")                     \
  }                                                                                                \
  DGXdo(@"keyup space keyup Escape mouseup 1")

  START_SET("S-CORE-095 a drag works its way down through folders that spring open")
  NEEDS_APP;
  [fm removeItemAtPath:outer error:NULL];
  [fm createDirectoryAtPath:inner withIntermediateDirectories:YES attributes:nil error:NULL];
  MSWriteFile(desk, @"sn-file.txt", @"x");
  /* The inner folder must not sit where the middle one did: a browsing
   * window that moves down would find it under the resting pointer. */
  MSWriteFile(middle, @"a-pad.txt", @"x");
  [client waitUntilIdle:20.0];
  /* Each window opens where it was last, away from the desktop's icons;
   * all at one frame, so a browsing window that moves down shows the next
   * folder as its own window would. */
  toMiddle = Measure(client, outer, NSMakeRect(120, 130, 460, 330), @"sn-middle");
  toInner = Measure(client, middle, NSMakeRect(120, 130, 460, 330), @"sn-inner");
  Measure(client, inner, NSMakeRect(120, 130, 460, 330), nil);
  dn = Desktop(client);
  Poll(
      ^BOOL {
        return [client itemNamed:@"sn-file.txt" inWindow:dn] != nil &&
               [client itemNamed:@"sn-outer" inWindow:dn] != nil;
      },
      10.0);
  from = DGItemPoint(client, dn, @"sn-file.txt");
  onOuter = DGItemPoint(client, dn, @"sn-outer");

  DGPressAndMove(from, onOuter);
  PASS(Poll(
           ^BOOL {
             return Shown(@"sn-outer");
           },
           4.0),
       "S-CORE-093 the desktop folder under the drag springs open")
  /* The pointer takes its time on the way into the new window. */
  usleep(700000);
  onMiddle = At(@"sn-outer", toMiddle);
  DGMoveTo(onOuter, onMiddle);
  PASS(Poll(
           ^BOOL {
             return Shown(@"sn-middle");
           },
           4.0),
       "S-CORE-093 the folder in the sprung window springs open in turn")
  usleep(700000);
  PASS(Shown(@"sn-middle"),
       "S-CORE-095 the window showing it stays open while the pointer is over it")
  onInner = At(@"sn-middle", toInner);
  DGMoveTo(onMiddle, onInner);
  /* Space springs the folder under the pointer without waiting: the
   * window is there well before the delay and the flash (0.74 s) are over. */
  usleep(50000);
  DGXdo(@"keydown space sleep 0.05 keyup space");
  WTP_PASS_FIXED(Poll(
                     ^BOOL {
                       return Shown(@"sn-inner");
                     },
                     0.3),
                 "Q-A-0306", "S-CORE-093 Space springs the folder under the pointer at once");
  Poll(
      ^BOOL {
        return Shown(@"sn-inner");
      },
      4.0);
  usleep(700000);
  /* A browsing window moves down, a spatial one opens a window per level:
   * either way the chain down to the innermost folder is still there. */
  PASS(Shown(@"sn-inner") && (Shown(@"sn-middle") || !Shown(@"sn-outer")),
       "S-CORE-095 the chain of sprung windows is open while the pointer is in the last")
  drop = EmptyAt(@"sn-inner");
  DGMoveTo(onInner, drop);
  usleep(800000);
  PASS(Shown(@"sn-inner"), "S-CORE-095 the innermost window stays while the pointer is over it")
  DGRelease();
  [client waitUntilIdle:20.0];
  PASS(Poll(
           ^BOOL {
             return [Listing(inner) isEqual:@"sn-file.txt"];
           },
           8.0) &&
           ![fm fileExistsAtPath:file],
       "S-CORE-096 the file dropped there moves into the innermost folder (inner: %s)",
       SNSTR(Listing(inner)))
  PASS(Poll(
           ^BOOL {
             return Shown(@"sn-inner") && !Shown(@"sn-outer") && !Shown(@"sn-middle");
           },
           4.0),
       "S-CORE-096 the window dropped in stays open, the others sprung for the drag close")

  /* Back to where the drag started: the sprung windows close. */
  [client.app closeWindow:[[client windowForPath:inner] objectForKey:WTPWindowNumber]];
  [client waitUntilIdle:10.0];
  [fm moveItemAtPath:[inner stringByAppendingPathComponent:@"sn-file.txt"] toPath:file error:NULL];
  Poll(
      ^BOOL {
        return [client itemNamed:@"sn-file.txt" inWindow:dn] != nil;
      },
      10.0);
  from = DGItemPoint(client, dn, @"sn-file.txt");
  DGPressAndMove(from, onOuter);
  Poll(
      ^BOOL {
        return Shown(@"sn-outer");
      },
      4.0);
  onMiddle = At(@"sn-outer", toMiddle);
  DGMoveTo(onOuter, onMiddle);
  DGMoveTo(onMiddle, from);
  PASS(Poll(
           ^BOOL {
             return !Shown(@"sn-outer");
           },
           3.0),
       "S-CORE-095 a sprung window closes when the pointer goes back where the drag started")
  DGXdo(@"keydown Escape sleep 0.2 keyup Escape");
  DGRelease();
  [client waitUntilIdle:20.0];
  PASS([fm fileExistsAtPath:file] && [Listing(inner) length] == 0,
       "S-CORE-096 and a cancelled drag moves nothing")
  END_SET("S-CORE-095 a drag works its way down through folders that spring open")

  START_SET("S-CORE-096 a folder that springs open in the drag's own window takes the drop")
  NEEDS_APP;
  {
    NSString *moved = [outer stringByAppendingPathComponent:@"sn-in.txt"];
    NSNumber *w;
    NSPoint grab, onSub;

    [fm removeItemAtPath:outer error:NULL];
    [fm createDirectoryAtPath:inner withIntermediateDirectories:YES attributes:nil error:NULL];
    /* The pointer rests on the second place: in the folder that springs
     * open a file sits there, not a folder that would spring on. */
    MSWriteFile(middle, @"a-pad.txt", @"x");
    MSWriteFile(middle, @"b-pad.txt", @"x");
    MSWriteFile(outer, @"sn-in.txt", @"x");
    [client waitUntilIdle:20.0];
    w = [[client.app openFolder:outer newBrowser:NO] objectForKey:WTPKeyWindow];
    [client waitUntilIdle:20.0];
    [client.app setViewType:WTPViewTypeIcon ofWindow:w];
    [client.app setFrame:NSStringFromRect(NSMakeRect(120, 130, 460, 330)) ofWindow:w];
    [client waitUntilIdle:20.0];
    usleep(600000);
    grab = DGItemPoint(client, w, @"sn-in.txt");
    onSub = DGItemPoint(client, w, @"sn-middle");
    DGPressAndMove(grab, onSub);
    PASS(Poll(
             ^BOOL {
               return Shown(@"sn-middle");
             },
             4.0),
         "S-CORE-093 the folder under the drag springs open")
    usleep(300000);
    drop = EmptyAt(@"sn-middle");
    DGMoveTo(onSub, drop);
    usleep(800000);
    DGRelease();
    [client waitUntilIdle:20.0];
    WTP_PASS_FIXED(Poll(
                       ^BOOL {
                         return [[Listing(middle) componentsSeparatedByString:@","]
                                    containsObject:@"sn-in.txt"] &&
                                ![fm fileExistsAtPath:moved];
                       },
                       8.0),
                   "Q-A-0306",
                   "S-CORE-096 the file dropped on the background of the folder that sprang "
                   "open moves into it (middle: %s)",
                   SNSTR(Listing(middle)));
    PASS(Shown(@"sn-middle"), "S-CORE-096 the window the file was dropped in stays at that folder")
    [client.app closeWindow:[[client windowForPath:middle] objectForKey:WTPWindowNumber]];
    [client.app closeWindow:[[client windowForPath:outer] objectForKey:WTPWindowNumber]];
    [client waitUntilIdle:10.0];
  }
  END_SET("S-CORE-096 a folder that springs open in the drag's own window takes the drop")

  /* Last: the old application crashes here, which would take every later
   * test with it. */
  START_SET("S-CORE-117 a drag from another program springs a folder and drops in its window")
  NEEDS_APP;
  if (WTPTargetIsOldApp()) {
    WTP_PASS_FIXED(NO, "Q-A-0306",
                   "S-CORE-117 a drag from another program that enters a second of the "
                   "application's windows does not crash it");
  }
  else {
    NSString *src = [NSHomeDirectory() stringByAppendingPathComponent:@"sn-foreign-src"];
    NSString *srcFile = [src stringByAppendingPathComponent:@"sn-foreign.txt"];
    NSString *target = [desk stringByAppendingPathComponent:@"sn-foreign"];
    NSString *arrived = [target stringByAppendingPathComponent:@"sn-foreign.txt"];
    NSTask *source;
    NSPoint onTarget;
    int round;

    [fm removeItemAtPath:target error:NULL];
    [fm removeItemAtPath:src error:NULL];
    [fm createDirectoryAtPath:target withIntermediateDirectories:YES attributes:nil error:NULL];
    [fm createDirectoryAtPath:src withIntermediateDirectories:YES attributes:nil error:NULL];
    MSWriteFile(src, @"sn-foreign.txt", @"x");
    [client waitUntilIdle:20.0];
    Measure(client, target, NSMakeRect(120, 130, 460, 330), nil);
    dn = Desktop(client);
    Poll(
        ^BOOL {
          return [client itemNamed:@"sn-foreign" inWindow:dn] != nil;
        },
        10.0);
    onTarget = DGItemPoint(client, dn, @"sn-foreign");
    source = StartSource(srcFile);
    PASS(Poll(
             ^BOOL {
               return Shown(@"sn-source");
             },
             15.0),
         "the other program shows its window")
    /* The first drag crosses from the desktop into the window it sprang
     * open; the second shows that drags keep working afterwards. */
    for (round = 1; round <= 2; round++) {
      PASS(DragFromSource(onTarget, @"sn-foreign"),
           "S-CORE-117 a drag from another program springs the desktop folder (drag %d)", round)
      [client waitUntilIdle:20.0];
      PASS(Desktop(client) != nil, "S-CORE-117 the application is still running (drag %d)",
           round)
      PASS(Poll(
               ^BOOL {
                 return [fm fileExistsAtPath:arrived];
               },
               8.0),
           "S-CORE-117 the file dropped in the window that sprang open arrives there (drag %d)",
           round)
      [fm moveItemAtPath:arrived toPath:srcFile error:NULL];
      [client.app closeWindow:[[client windowForPath:target] objectForKey:WTPWindowNumber]];
      [client waitUntilIdle:10.0];
      usleep(500000);
    }
    [source terminate];
    [source waitUntilExit];
    [fm removeItemAtPath:target error:NULL];
    [fm removeItemAtPath:src error:NULL];
  }
  END_SET("S-CORE-117 a drag from another program springs a folder and drops in its window")

  [fm removeItemAtPath:outer error:NULL];
  [fm removeItemAtPath:file error:NULL];
  [pool release];
  return 0;
}
