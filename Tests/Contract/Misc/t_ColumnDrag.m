/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ColumnDrag.m - drags made with the pointer itself out of a column view,
 * as out of the icon and list views, and the picture a drag shows: the
 * dragged icons with their names under them (S-CORE-085). */

#import "../DragSupport.h"
#import "MiscSupport.h"
#import "Testing.h"
#import "WTPExpect.h"
#import <sys/stat.h>

#define CDSTR(x) WTPStr(x)

static BOOL Exists(NSString *path)
{
  struct stat st;

  return lstat([path fileSystemRepresentation], &st) == 0;
}

static BOOL Poll(BOOL (^cond)(void), NSTimeInterval secs)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow:secs];

  while (!cond() && [until timeIntervalSinceNow] > 0) {
    usleep(200000);
  }
  return cond();
}

static NSNumber *Open(WTPClient *c, NSString *dir, NSRect frame, NSString *viewType)
{
  NSDictionary *a = [c.app openFolder:dir newBrowser:YES];
  NSNumber *w;

  [c waitUntilIdle:20.0];
  w = [NSNumber numberWithInteger:[[a objectForKey:WTPKeyWindow] integerValue]];
  [c.app setViewType:viewType ofWindow:w];
  [c.app setFrame:NSStringFromRect(frame) ofWindow:w];
  [c waitUntilIdle:20.0];
  return w;
}

static void Close(WTPClient *c, NSNumber *w)
{
  [c.app closeWindow:w];
  [c waitUntilIdle:10.0];
}

/* A point of a window's items that holds nothing. */
static NSPoint EmptyIn(WTPClient *c, NSNumber *w)
{
  NSRect f = NSRectFromString([[c windowNumbered:w] objectForKey:WTPWindowFrame]);

  return NSMakePoint(NSMaxX(f) - 110, NSMinY(f) + 150);
}

/* Where an item is grabbed.  The old application's protocol gives no item
 * frames in the list and column views; there the only item sits in the
 * first row, measured on its screen from the window's top left. */
static NSPoint GrabPoint(WTPClient *c, NSNumber *w, NSString *name, NSString *viewType)
{
  NSRect r = DGItemRect(c, w, name, WTPItemIconFrame);
  NSRect f;

  if (!NSIsEmptyRect(r)) {
    return NSMakePoint(NSMidX(r), NSMidY(r));
  }
  f = NSRectFromString([[c windowNumbered:w] objectForKey:WTPWindowFrame]);
  if ([viewType isEqual:WTPViewTypeList]) {
    return NSMakePoint(NSMinX(f) + 205, NSMaxY(f) - 90);
  }
  return NSMakePoint(NSMinX(f) + 180, NSMaxY(f) - 73);
}

typedef struct {
  NSString *root, *from, *to;
  NSNumber *a, *b;
} Pair;

/* A source window in the given view and an icon view target beside it;
 * the source is the key window a drag starts in. */
static Pair MakePair(WTPClient *c, NSString *viewType, NSString *tag)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  Pair p;

  p.root = MSFreshRoot(tag);
  p.from = [p.root stringByAppendingPathComponent:@"from"];
  p.to = [p.root stringByAppendingPathComponent:@"to"];
  [fm createDirectoryAtPath:p.from withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createDirectoryAtPath:p.to withIntermediateDirectories:YES attributes:nil error:NULL];
  MSWriteFile(p.from, @"cd.txt", @"cd");
  p.b = Open(c, p.to, NSMakeRect(300, 90, 496, 430), WTPViewTypeIcon);
  p.a = Open(c, p.from, NSMakeRect(2, 90, 470, 430), viewType);
  usleep(800000);
  return p;
}

static void Finish(WTPClient *c, Pair p)
{
  Close(c, p.a);
  Close(c, p.b);
  [[NSFileManager defaultManager] removeItemAtPath:p.root error:NULL];
}

/* The box the drag picture covers on the screen, in root coordinates, while
 * the item is held over empty space of the target; the drag is then given
 * up with Escape, so nothing moves. */
static NSRect PictureBox(WTPClient *c, Pair p, NSString *viewType, NSString *scratch)
{
  NSString *before = [scratch stringByAppendingPathComponent:@"cd-before.png"];
  NSString *during = [scratch stringByAppendingPathComponent:@"cd-during.png"];
  NSPoint from = GrabPoint(c, p.a, @"cd.txt", viewType);
  NSPoint to = EmptyIn(c, p.b);
  NSPoint root = DGRootPoint(to);
  NSRect crop = NSMakeRect(root.x - 100, root.y - 100, 200, 200);
  NSRect box;

  DGXdo(@"mousemove 1 599");
  usleep(500000);
  DGScreenshot(before);
  DGPressAndMove(from, to);
  /* The pointer itself leaves the crop, so only the picture differs. */
  usleep(600000);
  DGScreenshot(during);
  DGXdo(@"keydown Escape sleep 0.2 keyup Escape");
  DGRelease();
  box = DGChangedBox(before, during, crop);
  return box;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client = [WTPClient connectWithTimeout:3.0];
  NSString *scratch = MSFreshRoot(@"cdshots");

#define NEEDS_APP                                                                                  \
  if (client == nil) {                                                                             \
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")                     \
  }                                                                                                \
  DGXdo(@"keyup 64 keyup 108 keyup 37 keyup Escape mouseup 1")

  START_SET("S-CORE-084 an item is dragged out of a column view")
  NEEDS_APP;
  Pair p = MakePair(client, WTPViewTypeColumn, @"cdmove");
  NSString *src = [p.from stringByAppendingPathComponent:@"cd.txt"];
  NSString *dst = [p.to stringByAppendingPathComponent:@"cd.txt"];

  DGDrag(GrabPoint(client, p.a, @"cd.txt", WTPViewTypeColumn), EmptyIn(client, p.b), @"");
  [client waitUntilIdle:20.0];
  Poll(
      ^BOOL {
        return Exists(dst);
      },
      8.0);
  PASS(!Exists(src) && Exists(dst),
       "S-CORE-084 a drag from a column to another window moves the file there "
       "(source %s, target %s)",
       Exists(src) ? "kept" : "gone", Exists(dst) ? "has it" : "empty")
  Finish(client, p);
  END_SET("S-CORE-084 an item is dragged out of a column view")

  START_SET("S-CORE-085 the drag picture shows the icon with its name")
  NEEDS_APP;
  /* Measured on the old application: out of the icon view the icon and its
   * name in its selected pill (48 point icons: 34 by 67), out of the list
   * and the column view the small icon alone (12 by 16). */
  NSString *types[] = { WTPViewTypeIcon, WTPViewTypeList, WTPViewTypeColumn };
  for (unsigned i = 0; i < 3; i++) {
    Pair p = MakePair(client, types[i], @"cdpic");
    NSRect icon = DGItemRect(client, p.a, @"cd.txt", WTPItemIconFrame);
    NSRect box = PictureBox(client, p, types[i], scratch);

    if (i == 0) {
      PASS(NSHeight(box) >= NSHeight(icon) + 12,
           "S-CORE-085 a drag from the icon view shows the name under the icon "
           "(picture %s, icon %s)",
           CDSTR(NSStringFromRect(box)), CDSTR(NSStringFromRect(icon)))
    }
    else {
      PASS(!NSIsEmptyRect(box) && NSHeight(box) <= 24 && NSWidth(box) <= 24,
           "S-CORE-085 a drag from the %s view shows the small icon alone (picture %s)",
           [types[i] UTF8String], CDSTR(NSStringFromRect(box)))
    }
    Finish(client, p);
  }
  END_SET("S-CORE-085 the drag picture shows the icon with its name")

  [[NSFileManager defaultManager] removeItemAtPath:scratch error:NULL];
  [pool release];
  return 0;
}
