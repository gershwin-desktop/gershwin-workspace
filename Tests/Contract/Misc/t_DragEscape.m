/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DragEscape.m - Escape typed once during a drag made with the pointer
 * cancels it, however briefly the key is down: the release afterwards drops
 * nothing (S-CORE-096).  A drag from each kind of view, from the Desktop and
 * onto the Trash in the Dock. */

#import "../DragSupport.h"
#import "MiscSupport.h"
#import "Testing.h"
#import "WTPExpect.h"

#define DESTR(x) WTPStr(x)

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

static NSNumber *Open(WTPClient *c, NSString *dir, NSString *type, NSRect frame)
{
  NSDictionary *a = [c.app openFolder:dir newBrowser:YES];
  NSNumber *w;

  [c waitUntilIdle:20.0];
  w = [NSNumber numberWithInteger:[[a objectForKey:WTPKeyWindow] integerValue]];
  [c.app setViewType:type ofWindow:w];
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

  return NSMakePoint(NSMaxX(f) - 60, NSMinY(f) + 60);
}

/* Presses at from, drags to to, types Escape once as a quick tap, moves on
 * a little and releases there. */
static void DragWithEscape(WTPClient *c, NSPoint from, NSPoint to)
{
  DGPressAndMove(from, to);
  usleep(400000);
  DGXdo(@"key Escape");
  usleep(500000);
  DGMoveTo(to, NSMakePoint(to.x - 8, to.y - 8));
  DGRelease();
  [c waitUntilIdle:20.0];
  usleep(800000);
}

/* Where an item is grabbed; the old application gives no frames for the
 * rows of its list and column views, so there it is where the first row
 * sits. */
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

static NSDictionary *TrashTile(WTPClient *c)
{
  for (NSDictionary *tile in MSPlain([c.app dockTiles])) {
    if ([[tile objectForKey:WTPTileName] isEqual:@"Trash"]) {
      return tile;
    }
  }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  WTPClient *client = [WTPClient connectWithTimeout:3.0];
  NSString *root = MSFreshRoot(@"dragesc");
  NSString *from = [root stringByAppendingPathComponent:@"from"];
  NSString *to = [root stringByAppendingPathComponent:@"to"];
  NSArray *types = [NSArray arrayWithObjects:WTPViewTypeIcon, WTPViewTypeList, WTPViewTypeColumn, nil];

#define NEEDS_APP                                                                                  \
  if (client == nil) {                                                                             \
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")                     \
  }

  [fm createDirectoryAtPath:from withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createDirectoryAtPath:to withIntermediateDirectories:YES attributes:nil error:NULL];
  MSWriteFile(from, @"a.txt", @"a");
  [client waitUntilIdle:20.0];

  for (NSString *type in types) {
    char set[80];

    snprintf(set, sizeof(set), "S-CORE-096 Escape cancels a drag from %s view", [type UTF8String]);
    START_SET(set)
    NEEDS_APP;
    NSNumber *b = Open(client, to, WTPViewTypeIcon, NSMakeRect(420, 120, 370, 330));
    NSNumber *a = Open(client, from, type, NSMakeRect(2, 120, 400, 330));
    usleep(800000);
    DragWithEscape(client, GrabPoint(client, a, @"a.txt", type), EmptyIn(client, b));
    BOOL kept = [Listing(from) isEqual:@"a.txt"] && [Listing(to) length] == 0;

    if ([type isEqual:WTPViewTypeIcon]) {
      PASS(kept, "S-CORE-096 after a tap of Escape the release moves nothing (icon view; to: %s)",
           DESTR(Listing(to)))
    }
    else {
      /* The old application cancels only drags out of its icon views. */
      WTP_PASS_FIXED(kept, "S-CORE-096",
                     "after a tap of Escape the release moves nothing (%s view; to: %s)",
                     [type UTF8String], DESTR(Listing(to)));
    }
    if (![Listing(from) isEqual:@"a.txt"]) {
      [fm moveItemAtPath:[to stringByAppendingPathComponent:@"a.txt"]
                  toPath:[from stringByAppendingPathComponent:@"a.txt"]
                   error:NULL];
    }
    Close(client, a);
    Close(client, b);
    END_SET(set)
  }

  START_SET("S-CORE-096 Escape cancels a drag onto the Trash in the Dock")
  NEEDS_APP;
  NSDictionary *tile = TrashTile(client);
  NSRect trash = NSRectFromString([tile objectForKey:WTPTileFrame]);
  NSNumber *a = Open(client, from, WTPViewTypeIcon, NSMakeRect(2, 160, 400, 330));
  usleep(800000);

  PASS(tile != nil && !NSIsEmptyRect(trash), "the Dock shows the Trash")
  DragWithEscape(client, DGItemPoint(client, a, @"a.txt"),
                 NSMakePoint(NSMidX(trash), NSMidY(trash)));
  PASS([Listing(from) isEqual:@"a.txt"],
       "S-CORE-096 after a tap of Escape the release over the Trash trashes nothing (from: %s)",
       DESTR(Listing(from)))
  Close(client, a);
  END_SET("S-CORE-096 Escape cancels a drag onto the Trash in the Dock")

  START_SET("S-CORE-096 Escape cancels a drag from the Desktop")
  NEEDS_APP;
  NSString *home = [[[NSProcessInfo processInfo] environment] objectForKey:@"WTP_HOME"];
  NSString *desk = [(home != nil ? home : NSHomeDirectory()) stringByAppendingPathComponent:@"Desktop"];
  NSString *name = [NSString stringWithFormat:@"dragesc-%d.txt", (int)getpid()];
  NSNumber *dn = nil;

  [fm createDirectoryAtPath:desk withIntermediateDirectories:YES attributes:nil error:NULL];
  MSWriteFile(desk, name, @"d");
  usleep(2000000);
  [client waitUntilIdle:10.0];
  for (NSDictionary *w in MSPlain([client.app windows])) {
    if ([[w objectForKey:WTPWindowKind] isEqual:WTPKindDesktop]) {
      dn = [w objectForKey:WTPWindowNumber];
    }
  }
  NSNumber *b = Open(client, to, WTPViewTypeIcon, NSMakeRect(2, 160, 400, 330));
  usleep(800000);
  NSPoint grab = dn != nil ? DGItemPoint(client, dn, name) : NSZeroPoint;

  PASS(grab.x > 0 && grab.y > 0, "the file is shown on the Desktop")
  DragWithEscape(client, grab, EmptyIn(client, b));
  PASS([fm fileExistsAtPath:[desk stringByAppendingPathComponent:name]] && [Listing(to) length] == 0,
       "S-CORE-096 after a tap of Escape the release moves nothing off the Desktop (to: %s)",
       DESTR(Listing(to)))
  Close(client, b);
  [fm removeItemAtPath:[desk stringByAppendingPathComponent:name] error:NULL];
  [fm removeItemAtPath:[to stringByAppendingPathComponent:name] error:NULL];
  END_SET("S-CORE-096 Escape cancels a drag from the Desktop")

  [fm removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
