/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DesktopArrange.m - where Desktop icons stay, measured on the old
 * application: an icon keeps its place when others are removed or added, a
 * new item takes the free place, Clean Up puts the icons in name order from
 * the top of the right column with the disk first, and Redo works by key.
 * Cards: S-DESK-019, S-VIEW-019. */

#import "KeyProbe.h"

static NSNumber *dn;
static NSString *desk;

static void Press(NSString *keys)
{
  ShSh([NSString stringWithFormat:@"DISPLAY=%@; export DISPLAY; xdotool key --delay 80 %@",
                                  ShDisplay(), keys],
       NULL);
  [client waitUntilIdle:20.0];
  [NSThread sleepForTimeInterval:1.0];
}

static NSString *FrameOf(NSString *name)
{
  return [[client itemNamed:name inWindow:dn] objectForKey:WTPItemFrame];
}

static NSString *DeskPath(NSString *name)
{
  return [desk stringByAppendingPathComponent:name];
}

static void Settle(void)
{
  [NSThread sleepForTimeInterval:2.0];
  [client waitUntilIdle:20.0];
}

/* The names of the shown icons, column by column from the right, each from
 * the top. */
static NSArray *GridOrder(void)
{
  NSArray *items = WTPPlain([client.app itemsInWindow:dn]);
  NSArray *sorted = [items sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
    NSRect ra = NSRectFromString([a objectForKey:WTPItemFrame]);
    NSRect rb = NSRectFromString([b objectForKey:WTPItemFrame]);

    if (fabs(NSMidX(ra) - NSMidX(rb)) > 30) {
      return NSMidX(ra) > NSMidX(rb) ? NSOrderedAscending : NSOrderedDescending;
    }
    return NSMidY(ra) > NSMidY(rb) ? NSOrderedAscending : NSOrderedDescending;
  }];

  /* other disks mounted on the machine are not ours */
  NSMutableArray *ours = [NSMutableArray arrayWithArray:[sorted valueForKey:WTPItemName]];
  NSUInteger i;

  for (i = [ours count]; i > 0; i--) {
    NSString *n = [ours objectAtIndex:i - 1];

    if (![n isEqual:@"System Disk"] && ![n hasSuffix:@".txt"]) {
      [ours removeObjectAtIndex:i - 1];
    }
  }
  return ours;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Keys: Desktop icon places")
  NSArray *panels, *names, *order, *expected;
  NSString *aa, *bb, *cc, *dd;
  NSUInteger i;
  NSFileManager *fm = [NSFileManager defaultManager];

  client = [WTPClient connectWithTimeout:3.0];
  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  [client waitUntilIdle:20.0];
  desk = [ShHome() stringByAppendingPathComponent:@"Desktop"];
  names = [NSArray arrayWithObjects:@"aa.txt", @"bb.txt", @"cc.txt", @"dd.txt", nil];
  for (i = 0; i < [names count]; i++) {
    ShWrite(DeskPath([names objectAtIndex:i]), @"a");
  }
  Settle();
  dn = [[ShWindowsOfKind(client, WTPKindDesktop) objectAtIndex:0] objectForKey:WTPWindowNumber];
  panels = ShWindowsOfKind(client, WTPKindPanel);
  for (i = 0; i < [panels count]; i++) {
    [client.app pressButton:@"OK" inWindow:[[panels objectAtIndex:i] objectForKey:WTPWindowNumber]];
  }
  [NSThread sleepForTimeInterval:1.0];

  aa = FrameOf(@"aa.txt");
  bb = FrameOf(@"bb.txt");
  cc = FrameOf(@"cc.txt");
  dd = FrameOf(@"dd.txt");
  PASS(aa != nil && bb != nil && cc != nil && dd != nil, "the Desktop shows the icons")

  [fm removeItemAtPath:DeskPath(@"bb.txt") error:NULL];
  PASS(VPOLL(10.0, FrameOf(@"bb.txt") == nil), "the removed item leaves the Desktop")
  Settle();
  PASS([FrameOf(@"aa.txt") isEqual:aa] && [FrameOf(@"cc.txt") isEqual:cc] &&
           [FrameOf(@"dd.txt") isEqual:dd],
       "the other icons stay where they were, the gap stays open (cc %s -> %s)", WTPStr(cc),
       WTPStr(FrameOf(@"cc.txt")))
  ShWrite(DeskPath(@"ee.txt"), @"e");
  PASS(VPOLL(10.0, FrameOf(@"ee.txt") != nil), "the new item shows")
  Settle();
  PASS([FrameOf(@"ee.txt") isEqual:bb], "the new item takes the free place (%s, %s)", WTPStr(bb),
       WTPStr(FrameOf(@"ee.txt")))
  PASS([FrameOf(@"aa.txt") isEqual:aa] && [FrameOf(@"cc.txt") isEqual:cc] &&
           [FrameOf(@"dd.txt") isEqual:dd],
       "and nothing else moves")

  /* Clean Up: name order from the top of the right column, the disk first */
  {
    NSRect r = NSRectFromString(FrameOf(@"aa.txt"));

    /* a real drag: screen y runs down, the protocol's up */
    ShSh([NSString
             stringWithFormat:@"DISPLAY=%@; export DISPLAY; xdotool mousemove %d %d mousedown 1 "
                              @"mousemove %d %d sleep 0.2 mousemove 250 300 sleep 0.2 mouseup 1",
                              ShDisplay(), (int)NSMidX(r), (int)(600 - NSMidY(r)),
                              (int)NSMidX(r) - 40, (int)(600 - NSMidY(r)) + 10],
         NULL);
  }
  Settle();
  PASS(![FrameOf(@"aa.txt") isEqual:aa], "an icon dragged away lies where it was put")
  PASS(VMenu(client, @"View > Clean Up"), "Clean Up is chosen")
  Settle();
  expected =
      [NSArray arrayWithObjects:@"System Disk", @"aa.txt", @"cc.txt", @"dd.txt", @"ee.txt", nil];
  order = GridOrder();
  PASS([order isEqual:expected], "S-VIEW-019 Clean Up sorts by name, the disk first (%s)",
       [[order componentsJoinedByString:@","] UTF8String])
  aa = FrameOf(@"aa.txt");
  cc = FrameOf(@"cc.txt");
  VMenu(client, @"View > Clean Up");
  Settle();
  PASS([GridOrder() isEqual:expected] && [FrameOf(@"aa.txt") isEqual:aa] &&
           [FrameOf(@"cc.txt") isEqual:cc],
       "a second Clean Up moves nothing")

  /* Undo and Redo by key */
  ShSh([NSString stringWithFormat:@"DISPLAY=%@; export DISPLAY; xdotool mousemove 400 400 click 1",
                                  ShDisplay()],
       NULL);
  [NSThread sleepForTimeInterval:1.0];
  [client.app selectItems:[NSArray arrayWithObject:@"cc.txt"] inWindow:dn];
  [client waitUntilIdle:20.0];
  VMenu(client, @"File > Duplicate");
  PASS(VPOLL(10.0, [fm fileExistsAtPath:DeskPath(@"cc copy.txt")]), "the icon is duplicated")
  Settle();
  Press(@"alt+z");
  PASS(VPOLL(10.0, ![fm fileExistsAtPath:DeskPath(@"cc copy.txt")]), "Command-Z undoes it")
  Settle();
  Press(@"alt+shift+z");
  PASS(VPOLL(10.0, [fm fileExistsAtPath:DeskPath(@"cc copy.txt")]), "Command-Shift-Z redoes it")

  names =
      [NSArray arrayWithObjects:@"aa.txt", @"cc.txt", @"cc copy.txt", @"dd.txt", @"ee.txt", nil];
  for (i = 0; i < [names count]; i++) {
    [fm removeItemAtPath:DeskPath([names objectAtIndex:i]) error:NULL];
  }
  END_SET("Keys: Desktop icon places")

  [pool release];
  return 0;
}
