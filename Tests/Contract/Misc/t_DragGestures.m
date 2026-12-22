/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DragGestures.m - drags made with the pointer itself, in icon views: what
 * the keys held do, what Escape does, what a folder under the drag looks
 * like, what is selected and where after a drop, the drag picture and the
 * sidebar (S-CORE-084 to S-CORE-097). */

#import "../DragSupport.h"
#import "MiscSupport.h"
#import "Testing.h"
#import "WTPExpect.h"
#include <X11/Xlib.h>
#include <X11/extensions/Xfixes.h>
#import <sys/stat.h>

#define DGSTR(x) WTPStr(x)

/* A number telling the pointer's picture apart from another. */
static unsigned long CursorPicture(void)
{
  Display *display = XOpenDisplay([DGDisplay() UTF8String]);
  unsigned long sum = 5381;

  if (display != NULL) {
    XFixesCursorImage *c = XFixesGetCursorImage(display);
    if (c != NULL) {
      for (int i = 0; i < c->width * c->height; i++) {
        sum = sum * 33 + (c->pixels[i] & 0xffffffffUL);
      }
      XFree(c);
    }
    XCloseDisplay(display);
  }
  return sum;
}

static BOOL Poll(BOOL (^cond)(void), NSTimeInterval secs)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow:secs];

  while (!cond() && [until timeIntervalSinceNow] > 0) {
    usleep(200000);
  }
  return cond();
}

static BOOL Exists(NSString *path)
{
  struct stat st;

  return lstat([path fileSystemRepresentation], &st) == 0;
}

static BOOL IsLink(NSString *path)
{
  struct stat st;

  return lstat([path fileSystemRepresentation], &st) == 0 && S_ISLNK(st.st_mode);
}

static NSNumber *Open(WTPClient *c, NSString *dir, NSRect frame)
{
  NSDictionary *a = [c.app openFolder:dir newBrowser:YES];
  NSNumber *w;

  [c waitUntilIdle:20.0];
  w = [NSNumber numberWithInteger:[[a objectForKey:WTPKeyWindow] integerValue]];
  [c.app setViewType:WTPViewTypeIcon ofWindow:w];
  [c.app setFrame:NSStringFromRect(frame) ofWindow:w];
  [c waitUntilIdle:20.0];
  return w;
}

static void Close(WTPClient *c, NSNumber *w)
{
  [c.app closeWindow:w];
  [c waitUntilIdle:10.0];
}

static NSRect Frame(WTPClient *c, NSNumber *w)
{
  return NSRectFromString([[c windowNumbered:w] objectForKey:WTPWindowFrame]);
}

/* A point of a window's items that holds nothing. */
static NSPoint EmptyIn(WTPClient *c, NSNumber *w)
{
  NSRect f = Frame(c, w);

  return NSMakePoint(NSMaxX(f) - 80, NSMinY(f) + 130);
}

/* Whether a window on the screen carries this title; the protocol is not
 * asked while a drag is held, as the application may not answer it then. */
static BOOL HasWindowTitled(NSString *title)
{
  return [DGShell([NSString stringWithFormat:@"xwininfo -root -tree | grep -c '\"%@\":'", title])
             intValue] > 0;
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

/* Two folders side by side, the second one the key window a drag starts in. */
typedef struct {
  NSString *from, *to;
  NSNumber *a, *b;
} Pair;

static Pair MakePair(WTPClient *c, NSArray *files, NSString *tag)
{
  NSString *root = MSFreshRoot(tag);
  NSFileManager *fm = [NSFileManager defaultManager];
  Pair p;

  p.from = [root stringByAppendingPathComponent:@"from"];
  p.to = [root stringByAppendingPathComponent:@"to"];
  [fm createDirectoryAtPath:p.from withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createDirectoryAtPath:p.to withIntermediateDirectories:YES attributes:nil error:NULL];
  for (NSString *name in files) {
    if ([name hasSuffix:@"/"]) {
      [fm createDirectoryAtPath:[p.from stringByAppendingPathComponent:name]
          withIntermediateDirectories:YES
                           attributes:nil
                                error:NULL];
    }
    else {
      MSWriteFile(p.from, name, name);
    }
  }
  p.b = Open(c, p.to, NSMakeRect(300, 90, 496, 430));
  p.a = Open(c, p.from, NSMakeRect(2, 90, 470, 430));
  usleep(800000);
  return p;
}

static void Finish(WTPClient *c, Pair p)
{
  Close(c, p.a);
  Close(c, p.b);
  [[NSFileManager defaultManager] removeItemAtPath:[p.from stringByDeletingLastPathComponent]
                                             error:NULL];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  WTPClient *client = [WTPClient connectWithTimeout:3.0];
  NSString *scratch = MSFreshRoot(@"dragshots");

#define NEEDS_APP                                                                                  \
  if (client == nil) {                                                                             \
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")                     \
  }                                                                                                \
  DGXdo(@"keyup 64 keyup 108 keyup 37 keyup Escape mouseup 1")

  START_SET("S-CORE-088 S-ALIAS-203 the keys held choose what a drag does")
  NEEDS_APP;
  /* Keycodes: 64 is the left Alt (Command), 108 the right one (Option),
   * 37 the left Control.  By keysym xdotool presses the left Alt with the
   * right one. */
  struct {
    const char *keys, *what;
  } cases[] = {
    { "", "move" }, { "108", "copy" }, { "64", "link" }, { "64 108", "alias" }, { "37", "move" }
  };
  for (unsigned i = 0; i < 5; i++) {
    Pair p = MakePair(client, [NSArray arrayWithObject:@"a.txt"], @"dgkeys");
    NSString *keys = [NSString stringWithUTF8String:cases[i].keys];
    NSString *src = [p.from stringByAppendingPathComponent:@"a.txt"];
    NSString *what = [NSString stringWithUTF8String:cases[i].what];

    DGDrag(DGItemPoint(client, p.a, @"a.txt"), EmptyIn(client, p.b), keys);
    [client waitUntilIdle:20.0];
    Poll(
        ^BOOL {
          return [Listing(p.to) length] > 0;
        },
        8.0);
    if ([what isEqualToString:@"move"]) {
      PASS(!Exists(src) && [Listing(p.to) isEqual:@"a.txt"] &&
               !IsLink([p.to stringByAppendingPathComponent:@"a.txt"]),
           "S-CORE-088 a drag with keycode '%s' held moves the file (from: %s, to: %s)",
           cases[i].keys, DGSTR(Listing(p.from)), DGSTR(Listing(p.to)))
    }
    else if ([what isEqualToString:@"copy"]) {
      PASS(Exists(src) && [Listing(p.to) isEqual:@"a.txt"] &&
               !IsLink([p.to stringByAppendingPathComponent:@"a.txt"]),
           "S-CORE-088 a drag with Option held copies on the same volume (from: %s, to: %s)",
           DGSTR(Listing(p.from)), DGSTR(Listing(p.to)))
    }
    else if ([what isEqualToString:@"link"]) {
      PASS(Exists(src) && [Listing(p.to) isEqual:@"a.txt"] &&
               IsLink([p.to stringByAppendingPathComponent:@"a.txt"]),
           "S-CORE-088 a drag with Command held makes a symbolic link (from: %s, to: %s)",
           DGSTR(Listing(p.from)), DGSTR(Listing(p.to)))
    }
    else {
      NSString *made = [[[fm contentsOfDirectoryAtPath:p.to error:NULL]
          filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"NOT SELF BEGINSWITH '.'"]]
          lastObject];
      PASS(Exists(src) && [made isEqual:@"a.txt alias"]
               ? YES
               : Exists(src) && [made length] > 5 && [made rangeOfString:@"alias"].length > 0 &&
                     !IsLink([p.to stringByAppendingPathComponent:made]),
           "S-ALIAS-203 a drag with Command and Option makes an alias, no symbolic link (to: %s)",
           DGSTR(Listing(p.to)))
    }
    Finish(client, p);
  }
  END_SET("S-CORE-088 S-ALIAS-203 the keys held choose what a drag does")

  START_SET("S-CORE-096 Escape cancels a drag")
  NEEDS_APP;
  Pair p = MakePair(client, [NSArray arrayWithObjects:@"a.txt", @"fold/", nil], @"dgesc");
  NSPoint from = DGItemPoint(client, p.a, @"a.txt");
  NSPoint to = EmptyIn(client, p.b);

  DGPressAndMove(from, to);
  usleep(400000);
  DGXdo(@"keydown Escape sleep 0.2 keyup Escape");
  usleep(600000);
  DGMoveTo(to, NSMakePoint(to.x - 10, to.y - 10));
  DGRelease();
  [client waitUntilIdle:20.0];
  usleep(1000000);
  PASS([Listing(p.from) isEqual:@"a.txt,fold"] && [Listing(p.to) length] == 0,
       "S-CORE-096 after Escape the release moves nothing (from: %s, to: %s)",
       DGSTR(Listing(p.from)), DGSTR(Listing(p.to)))
  PASS([[client itemNamesInWindow:p.a] count] == 2 && [[client itemNamesInWindow:p.b] count] == 0,
       "S-CORE-096 and both windows are as before")

  /* Over a folder that sprang open: cancelling goes back. */
  from = DGItemPoint(client, p.a, @"a.txt");
  to = DGItemPoint(client, p.a, @"fold");
  DGPressAndMove(from, to);
  usleep(3000000);
  PASS(HasWindowTitled(@"fold"), "S-CORE-093 the folder under the drag springs open")
  DGXdo(@"keydown Escape sleep 0.2 keyup Escape");
  usleep(800000);
  DGRelease();
  [client waitUntilIdle:20.0];
  PASS(Poll(
           ^BOOL {
             return [[[client windowNumbered:p.a] objectForKey:WTPWindowPath] hasSuffix:@"/from"];
           },
           5.0),
       "S-CORE-096 after Escape the window shows its folder again (%s)",
       DGSTR([[client windowNumbered:p.a] objectForKey:WTPWindowPath]))
  PASS([Listing(p.from) isEqual:@"a.txt,fold"] &&
           [Listing([p.from stringByAppendingPathComponent:@"fold"]) length] == 0,
       "S-CORE-096 and nothing was moved (%s)", DGSTR(Listing(p.from)))
  Finish(client, p);
  END_SET("S-CORE-096 Escape cancels a drag")

  START_SET("S-CORE-116 a folder under the drag is highlighted")
  NEEDS_APP;
  Pair p = MakePair(client, [NSArray arrayWithObject:@"a.txt"], @"dghl");
  NSString *before = [scratch stringByAppendingPathComponent:@"hl-before.png"];
  NSString *during = [scratch stringByAppendingPathComponent:@"hl-during.png"];
  NSRect label;
  NSPoint from, to, top;

  MSWriteFile(p.to, @".keep", @"");
  [fm createDirectoryAtPath:[p.to stringByAppendingPathComponent:@"fold"]
      withIntermediateDirectories:NO
                       attributes:nil
                            error:NULL];
  Poll(
      ^BOOL {
        return [client itemNamed:@"fold" inWindow:p.b] != nil;
      },
      10.0);
  usleep(1000000);
  label = DGItemRect(client, p.b, @"fold", WTPItemLabelFrame);
  top = DGRootPoint(NSMakePoint(NSMinX(label), NSMaxY(label)));
  label = NSMakeRect(top.x, top.y, NSWidth(label), NSHeight(label));
  DGScreenshot(before);
  from = DGItemPoint(client, p.a, @"a.txt");
  to = DGItemPoint(client, p.b, @"fold");
  DGPressAndMove(from, to);
  usleep(250000);
  DGScreenshot(during);
  DGXdo(@"keydown Escape sleep 0.2 keyup Escape");
  DGRelease();
  PASS(!NSIsEmptyRect(DGChangedBox(before, during, label)),
       "S-CORE-116 the name of the folder the drag is over is drawn differently (label %s)",
       DGSTR(NSStringFromRect(label)))
  [client waitUntilIdle:20.0];
  PASS([Listing(p.from) isEqual:@"a.txt"], "and the file has not moved (%s)",
       DGSTR(Listing(p.from)))
  Finish(client, p);
  END_SET("S-CORE-116 a folder under the drag is highlighted")

  START_SET("S-CORE-091 dropped items are selected and keep their formation")
  NEEDS_APP;
  Pair p = MakePair(client, [NSArray arrayWithObjects:@"a.txt", @"b.txt", nil], @"dgform");
  NSArray *names = [NSArray arrayWithObjects:@"a.txt", @"b.txt", nil];
  NSPoint at[2], got[2];
  NSMutableArray *selected = [NSMutableArray array];
  NSDictionary *item;

  for (unsigned i = 0; i < 2; i++) {
    at[i] = DGItemPoint(client, p.a, [names objectAtIndex:i]);
  }
  [client.app selectItems:names inWindow:p.a];
  [client waitUntilIdle:10.0];
  DGDrag(at[0], NSMakePoint(525, NSMinY(Frame(client, p.a)) + 200), @"");
  [client waitUntilIdle:20.0];
  Poll(
      ^BOOL {
        return [[client itemNamesInWindow:p.b] count] == 2;
      },
      10.0);
  usleep(800000);
  for (item in WTPPlain([client.app itemsInWindow:p.b])) {
    if ([[item objectForKey:WTPItemSelected] boolValue]) {
      [selected addObject:[item objectForKey:WTPItemName]];
    }
  }
  PASS_EQUAL([selected sortedArrayUsingSelector:@selector(compare:)], names,
             "S-CORE-091 exactly the dropped items are selected in the destination")
  for (unsigned i = 0; i < 2; i++) {
    got[i] = DGItemPoint(client, p.b, [names objectAtIndex:i]);
  }
  PASS(hypot(got[1].x - got[0].x, got[1].y - got[0].y) >= 100,
       "S-CORE-091 the dropped items do not pile up on one another (%s %s)",
       DGSTR(NSStringFromPoint(got[0])), DGSTR(NSStringFromPoint(got[1])))
  WTP_PASS_FIXED(fabs((got[1].x - got[0].x) - (at[1].x - at[0].x)) <= 3 &&
                     fabs((got[1].y - got[0].y) - (at[1].y - at[0].y)) <= 3,
                 "Q-A-0178",
                 "S-CORE-091 and keep their places relative to each other (%s %s, were %s %s)",
                 DGSTR(NSStringFromPoint(got[0])), DGSTR(NSStringFromPoint(got[1])),
                 DGSTR(NSStringFromPoint(at[0])), DGSTR(NSStringFromPoint(at[1])));
  Finish(client, p);
  END_SET("S-CORE-091 dropped items are selected and keep their formation")

  START_SET("S-CORE-085 the drag picture is where the pointer holds it")
  NEEDS_APP;
  Pair p = MakePair(client, [NSArray arrayWithObject:@"a.txt"], @"dgpic");
  NSString *before = [scratch stringByAppendingPathComponent:@"pic-before.png"];
  NSString *during = [scratch stringByAppendingPathComponent:@"pic-during.png"];
  NSPoint from = DGItemPoint(client, p.a, @"a.txt");
  NSPoint to = EmptyIn(client, p.b);
  NSPoint root = DGRootPoint(to);
  NSRect crop = NSMakeRect(root.x - 90, root.y - 90, 180, 180);
  NSRect box;

  DGXdo(@"mousemove 1 599");
  usleep(500000);
  DGScreenshot(before);
  /* The arrow, as it is over an empty part of the folder window. */
  DGXdo([NSString stringWithFormat:@"mousemove %d %d", (int)root.x, (int)root.y]);
  usleep(500000);
  unsigned long arrow = CursorPicture();
  DGXdo(@"mousemove 1 599");
  usleep(500000);
  DGPressAndMove(from, to);
  usleep(600000);
  DGScreenshot(during);
  unsigned long moving = CursorPicture();
  DGXdo(@"keydown Escape sleep 0.2 keyup Escape");
  DGRelease();
  box = DGChangedBox(before, during, crop);
  PASS(moving == arrow, "S-CORE-086 a move keeps the plain arrow")
  PASS(!NSIsEmptyRect(box) && fabs(NSMidX(box) - root.x) <= 6 &&
           fabs(NSMinY(box) -
                (root.y - NSHeight(DGItemRect(client, p.a, @"a.txt", WTPItemIconFrame)) / 2)) <= 8,
       "S-CORE-085 the picture is centred on the pointer as the icon was grabbed "
       "(picture %s, pointer %s)",
       DGSTR(NSStringFromRect(box)), DGSTR(NSStringFromPoint(root)))
  Finish(client, p);
  END_SET("S-CORE-085 the drag picture is where the pointer holds it")

  START_SET("S-VIEW-373 the sidebar takes drops and springs")
  NEEDS_APP;
  NSString *home = NSHomeDirectory();
  NSString *dropped = [home stringByAppendingPathComponent:@"dg-side.txt"];
  Pair p = MakePair(client, [NSArray arrayWithObject:@"dg-side.txt"], @"dgside");
  NSRect f = Frame(client, p.a);
  /* The row of the home folder: the second one below the first header. */
  NSPoint row = NSMakePoint(NSMinX(f) + 70, NSMaxY(f) - 113);

  [fm removeItemAtPath:dropped error:NULL];
  DGDrag(DGItemPoint(client, p.a, @"dg-side.txt"), row, @"");
  [client waitUntilIdle:20.0];
  PASS(Poll(
           ^BOOL {
             return Exists(dropped);
           },
           8.0) &&
           [Listing(p.from) length] == 0,
       "S-VIEW-373 a file dropped on the home row of the sidebar moves home (from: %s)",
       DGSTR(Listing(p.from)))
  MSWriteFile(p.from, @"dg-side2.txt", @"x");
  Poll(
      ^BOOL {
        return [client itemNamed:@"dg-side2.txt" inWindow:p.a] != nil;
      },
      10.0);
  DGPressAndMove(DGItemPoint(client, p.a, @"dg-side2.txt"), row);
  usleep(3000000);
  PASS(HasWindowTitled([home lastPathComponent]),
       "S-VIEW-373 a drag resting on the home row shows home in that window")
  DGXdo(@"keydown Escape sleep 0.2 keyup Escape");
  DGRelease();
  [fm removeItemAtPath:dropped error:NULL];
  Finish(client, p);
  END_SET("S-VIEW-373 the sidebar takes drops and springs")

  [fm removeItemAtPath:scratch error:NULL];
  [pool release];
  return 0;
}
