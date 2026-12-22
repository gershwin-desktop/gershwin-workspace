/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DragEscape.m - Escape typed once during a drag made with the pointer
 * cancels it, however briefly the key is down: the release afterwards drops
 * nothing (S-CORE-096).  A drag from each kind of view, from the Desktop,
 * out of an open Dock stack and onto the Trash in the Dock. */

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

static NSDictionary *TileNamed(WTPClient *c, NSString *name)
{
  for (NSDictionary *tile in MSPlain([c.app dockTiles])) {
    if ([[tile objectForKey:WTPTileName] isEqual:name]) {
      return tile;
    }
  }
  return nil;
}

static NSNumber *DesktopNumber(WTPClient *c)
{
  for (NSDictionary *w in MSPlain([c.app windows])) {
    if ([[w objectForKey:WTPWindowKind] isEqual:WTPKindDesktop]) {
      return [w objectForKey:WTPWindowNumber];
    }
  }
  return nil;
}

/* Keeps a folder shown on the Desktop in the Dock, with a drag of it to
 * beside the Trash; whether it has a tile. */
static BOOL KeepInDock(WTPClient *c, NSString *name)
{
  NSNumber *dn = DesktopNumber(c);
  NSRect trash = NSRectFromString([TrashTile(c) objectForKey:WTPTileFrame]);
  int i;

  for (i = 0; i < 50 && dn != nil && NSIsEmptyRect(DGItemRect(c, dn, name, WTPItemIconFrame)); i++) {
    usleep(200000);
  }
  if (TileNamed(c, name) == nil && dn != nil) {
    NSPoint from = DGItemPoint(c, dn, name);
    NSPoint beside = NSMakePoint(NSMinX(trash) - 6, NSMidY(trash));

    DGPressAndMove(from, NSMakePoint(400, DGScreenHeight() - 300));
    DGMoveTo(NSMakePoint(400, DGScreenHeight() - 300), beside);
    usleep(600000);
    DGRelease();
    DGXdo(@"mousemove 400 300");
    [c waitUntilIdle:10.0];
  }
  for (i = 0; i < 25 && TileNamed(c, name) == nil; i++) {
    usleep(200000);
  }
  return TileNamed(c, name) != nil;
}

static NSSet *WindowNumbers(WTPClient *c)
{
  return [NSSet setWithArray:[MSPlain([c.app windows]) valueForKey:WTPWindowNumber]];
}

/* The window of a stack: one that was not there before the tile was
 * clicked, neither a folder window nor the name label a tile shows under
 * the pointer, which is lower than a row of the stack.  The applications
 * name it differently. */
static NSDictionary *StackWindow(WTPClient *c, NSSet *before)
{
  for (NSDictionary *w in MSPlain([c.app windows])) {
    NSString *kind = [w objectForKey:WTPWindowKind];

    if (![before containsObject:[w objectForKey:WTPWindowNumber]] &&
        ![kind isEqual:WTPKindViewer] && ![kind isEqual:WTPKindDesktop] &&
        ![kind isEqual:WTPKindDock] && [[w objectForKey:WTPWindowVisible] boolValue] &&
        NSHeight(NSRectFromString([w objectForKey:WTPWindowFrame])) > 50) {
      return w;
    }
  }
  return nil;
}

/* Opens the stack of a tile with a click low on the Dock, where the tile
 * stays under the pointer while it grows; the stack's frame, empty when
 * none opened. */
static NSRect OpenStack(WTPClient *c, NSString *name)
{
  NSRect tile = NSRectFromString([TileNamed(c, name) objectForKey:WTPTileFrame]);
  NSSet *before = WindowNumbers(c);
  NSDictionary *stack = nil;
  int i;

  DGXdo([NSString stringWithFormat:@"mousemove %d %d sleep 0.8 click 1", (int)NSMidX(tile),
                                   (int)DGScreenHeight() - 8]);
  for (i = 0; i < 20 && stack == nil; i++) {
    usleep(200000);
    stack = StackWindow(c, before);
  }
  usleep(500000);
  return stack != nil ? NSRectFromString([stack objectForKey:WTPWindowFrame]) : NSZeroRect;
}

/* Where the one item of a stack is grabbed: in a fan, the icon of the row
 * nearest the tile, which stands over the tile (the row above it opens the
 * folder); else the first cell of a grid. */
static NSPoint StackItemPoint(WTPClient *c, NSString *name, NSRect stack)
{
  NSRect tile = NSRectFromString([TileNamed(c, name) objectForKey:WTPTileFrame]);

  if (NSHeight(stack) <= 120) {
    return NSMakePoint(NSMidX(tile), NSMinY(stack) + 28);
  }
  return NSMakePoint(NSMinX(stack) + 56, NSMaxY(stack) - 38);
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

  START_SET("S-CORE-096 Escape cancels a drag out of a Dock stack")
  NEEDS_APP;
  NSString *home = [[[NSProcessInfo processInfo] environment] objectForKey:@"WTP_HOME"];
  NSString *desk = [(home != nil ? home : NSHomeDirectory()) stringByAppendingPathComponent:@"Desktop"];
  NSString *folder = [desk stringByAppendingPathComponent:@"dragesc-stack"];
  NSString *inside = [folder stringByAppendingPathComponent:@"s.txt"];
  NSNumber *b;
  NSSet *plain;
  NSRect stack;

  [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
  MSWriteFile(folder, @"s.txt", @"s");
  [client waitUntilIdle:20.0];
  PASS(KeepInDock(client, @"dragesc-stack"), "the folder has a tile in the Dock")
  b = Open(client, to, WTPViewTypeIcon, NSMakeRect(2, DGScreenHeight() - 380, 380, 300));
  usleep(800000);
  plain = WindowNumbers(client);
  stack = OpenStack(client, @"dragesc-stack");
  PASS(!NSIsEmptyRect(stack), "a click on the tile opens its stack")
  DragWithEscape(client, StackItemPoint(client, @"dragesc-stack", stack), EmptyIn(client, b));
  BOOL kept = [fm fileExistsAtPath:inside] && [Listing(to) length] == 0;
  NSString *moved = Listing(to);

  if (!kept) {
    [fm moveItemAtPath:[to stringByAppendingPathComponent:@"s.txt"] toPath:inside error:NULL];
    [client waitUntilIdle:20.0];
  }
  /* Without Escape the same drag moves the item: the grab was on it. */
  if (StackWindow(client, plain) == nil) {
    stack = OpenStack(client, @"dragesc-stack");
  }
  DGDrag(StackItemPoint(client, @"dragesc-stack", stack), EmptyIn(client, b), @"");
  [client waitUntilIdle:20.0];
  usleep(800000);
  PASS([Listing(to) isEqual:@"s.txt"],
       "a drag out of the stack without Escape moves the item (to: %s)", DESTR(Listing(to)))
  /* The old application does not cancel drags out of its Dock stacks. */
  WTP_PASS_FIXED(kept, "S-CORE-096",
                 "after a tap of Escape the release moves nothing out of the stack (to: %s)",
                 DESTR(moved));
  if (StackWindow(client, plain) != nil) {
    DGXdo(@"key Escape");
  }
  Close(client, b);
  [fm removeItemAtPath:folder error:NULL];
  /* Whatever a failed check left there, so the next sets start clean. */
  for (NSString *n in [fm contentsOfDirectoryAtPath:to error:NULL]) {
    [fm removeItemAtPath:[to stringByAppendingPathComponent:n] error:NULL];
  }
  END_SET("S-CORE-096 Escape cancels a drag out of a Dock stack")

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
