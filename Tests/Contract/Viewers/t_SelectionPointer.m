/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_SelectionPointer.m - selection by real X pointer and key events in
 * folder windows: the first click into a window that is not key
 * (S-CORE-056), Shift-click after Command-click (S-CORE-058), Shift-arrow
 * onto a selected icon (S-CORE-067) and a band that rests outside the view
 * (S-CORE-061).  The test protocol's own mouse delivers inside the
 * application and sees none of this. */

#import "../Shell/ShellHelpers.h"
#import "ViewersCommon.h"

static int Height;

static NSPoint XPoint(NSRect r)
{
  return NSMakePoint(NSMidX(r), Height - NSMidY(r));
}

/* The centre of a named item's icon; in a row of text a point near its
 * start, which the name covers. */
static NSPoint ItemPointNow(WTPClient *c, NSNumber *w, NSString *name)
{
  NSDictionary *item = ShItemNamed(c, w, name);

  if ([[[c windowNumbered:w] objectForKey:WTPWindowViewType] isEqual:WTPViewTypeIcon]) {
    return XPoint(NSRectFromString([item objectForKey:WTPItemIconFrame]));
  }
  NSRect row = NSRectFromString([item objectForKey:WTPItemFrame]);
  return NSMakePoint(NSMinX(row) + 30, Height - NSMidY(row));
}

/* Where an item is once its window has stopped laying it out: after a
 * resize or a change of view the icons are placed again, and a point read
 * before that may lie on another item or outside the window. */
static NSPoint ItemPoint(WTPClient *c, NSNumber *w, NSString *name)
{
  NSPoint last = ItemPointNow(c, w, name);
  int round;

  for (round = 0; round < 20; round++) {
    NSPoint now;

    [NSThread sleepForTimeInterval:0.15];
    now = ItemPointNow(c, w, name);
    if (NSEqualPoints(now, last)) {
      break;
    }
    last = now;
  }
  return last;
}

static void Pause(WTPClient *c)
{
  /* Longer than the double click interval, so no two clicks join. */
  [NSThread sleepForTimeInterval:0.8];
  [c waitUntilIdle:10.0];
}

static void Click(WTPClient *c, NSPoint p, NSString *modifier)
{
  if (modifier != nil) {
    ShX([@"keydown " stringByAppendingString:modifier]);
  }
  ShX([NSString stringWithFormat:@"mousemove %d %d click 1", (int)p.x, (int)p.y]);
  if (modifier != nil) {
    [NSThread sleepForTimeInterval:0.2];
    ShX([@"keyup " stringByAppendingString:modifier]);
  }
  Pause(c);
}

/* A real drag: the button goes down on from, moves in steps and comes up
 * on to. */
static void Drag(WTPClient *c, NSPoint from, NSPoint to)
{
  ShX([NSString stringWithFormat:@"mousemove %d %d mousedown 1", (int)from.x, (int)from.y]);
  [NSThread sleepForTimeInterval:0.3];
  for (int i = 1; i <= 10; i++) {
    ShX([NSString stringWithFormat:@"mousemove %d %d", (int)(from.x + (to.x - from.x) * i / 10),
                                   (int)(from.y + (to.y - from.y) * i / 10)]);
    [NSThread sleepForTimeInterval:0.08];
  }
  [NSThread sleepForTimeInterval:0.5];
  ShX(@"mouseup 1");
  [NSThread sleepForTimeInterval:1.0];
  Pause(c);
}

static void Key(WTPClient *c, NSString *chord)
{
  ShX([@"key " stringByAppendingString:chord]);
  Pause(c);
}

static NSString *Selected(WTPClient *c, NSNumber *w)
{
  NSMutableArray *names = [NSMutableArray array];

  for (NSDictionary *item in ShItems(c, w)) {
    if ([[item objectForKey:WTPItemSelected] boolValue]) {
      [names addObject:[[item objectForKey:WTPItemName] stringByDeletingPathExtension]];
    }
  }
  return [[names sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "];
}

/* The colour of one pixel of the screen. */
static void Pixel(NSPoint p, int *red, int *green, int *blue)
{
  NSString *shot = [NSTemporaryDirectory() stringByAppendingPathComponent:@"wtp-selptr.png"];
  NSString *text = ShSh([NSString stringWithFormat:@"DISPLAY=%@ import -window root %@ && "
                                                   @"convert %@ -crop 1x1+%d+%d +repage -depth 8 txt:-",
                                                   ShDisplay(), shot, shot, (int)p.x, (int)p.y],
                        NULL);
  NSRange hash = [text rangeOfString:@"#" options:NSBackwardsSearch];
  unsigned value = 0;

  *red = *green = *blue = -1;
  if (hash.location != NSNotFound &&
      [[NSScanner scannerWithString:[text substringWithRange:NSMakeRange(hash.location + 1, 6)]]
          scanHexInt:&value]) {
    *red = value >> 16;
    *green = (value >> 8) & 0xff;
    *blue = value & 0xff;
  }
}

static NSNumber *Open(WTPClient *c, NSString *folder, NSString *viewType, NSRect frame)
{
  NSNumber *w = [ShPlain([c.app openFolder:folder newBrowser:NO]) objectForKey:WTPKeyWindow];

  [c waitUntilIdle:20.0];
  [c.app setFrame:NSStringFromRect(frame) ofWindow:w];
  [c.app setViewType:viewType ofWindow:w];
  Pause(c);
  return w;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("selection with the real pointer")
  client = [WTPClient connectWithTimeout:30.0];
  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  NSString *geometry = [ShX(@"getdisplaygeometry")
      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([geometry length] == 0) {
    SKIP("xdotool cannot reach the display of the application")
  }
  Height = [[[geometry componentsSeparatedByString:@" "] lastObject] intValue];
  [client waitUntilIdle:20.0];
  /* Windows and panels left by other tests would lie under the pointer. */
  ShCloseViewersUnder(client, @"/");
  for (NSDictionary *panel in ShWindowsOfKind(client, WTPKindPanel)) {
    /* The menu bar carries the application's name. */
    if (![[panel objectForKey:WTPWindowTitle] isEqual:@"Workspace"]) {
      [client.app closeWindow:[panel objectForKey:WTPWindowNumber]];
    }
  }
  [client waitUntilIdle:10.0];

  NSString *root = VTempRoot(@"selptr");
  NSString *few = VMkdir(root, @"few"), *other = VMkdir(root, @"other");
  NSString *many = VMkdir(root, @"many");
  for (int i = 1; i <= 8; i++) {
    VTouch(few, [NSString stringWithFormat:@"r%d.txt", i]);
  }
  VTouch(other, @"o1.txt");
  VTouch(few, @"d1.txt");
  VTouch(few, @"d2.txt");
  for (int i = 0; i < 120; i++) {
    VTouch(many, [NSString stringWithFormat:@"m%03d.txt", i]);
  }

  /* S-CORE-056: one click in a window that is not key selects. */
  NSNumber *left = Open(client, few, WTPViewTypeIcon, NSMakeRect(5, 60, 560, 480));
  NSNumber *right = Open(client, other, WTPViewTypeIcon, NSMakeRect(570, 60, 225, 480));
  /* The application may make the other window wider than asked (its least
   * width follows settings earlier tests leave behind) and keep it on the
   * screen by moving it left, over this one.  A click meant for the other
   * window would then land here, so this one ends where the other begins. */
  NSRect rightFrame = NSRectFromString([[client windowNumbered:right] objectForKey:WTPWindowFrame]);
  if (NSMinX(rightFrame) < 5 + 560 + 5) {
    [client.app setFrame:NSStringFromRect(NSMakeRect(5, 60, NSMinX(rightFrame) - 10, 480))
                ofWindow:left];
    Pause(client);
  }
  for (NSString *viewType in @[ WTPViewTypeIcon, WTPViewTypeList, WTPViewTypeColumn ]) {
    [client.app setViewType:viewType ofWindow:left];
    Pause(client);
    if ([viewType isEqual:WTPViewTypeColumn]) {
      /* The columns need the whole width; the other window then lies over
       * the right part of this one. */
      [client.app setFrame:NSStringFromRect(NSMakeRect(5, 60, 790, 480)) ofWindow:left];
      Pause(client);
    }
    [client.app selectItems:@[ @"r5.txt" ] inWindow:left];
    if ([viewType isEqual:WTPViewTypeColumn]) {
      [client.app selectItems:@[ @"o1.txt" ] inWindow:right];
      Pause(client);
    }
    else {
      Click(client, ItemPoint(client, right, @"o1.txt"), nil);
    }
    PASS([[[client windowNumbered:right] objectForKey:WTPWindowKey] boolValue],
         "the other window is key before the click (%s)", [viewType UTF8String]);
    Click(client, ItemPoint(client, left, @"r2.txt"), nil);
    PASS([[[client windowNumbered:left] objectForKey:WTPWindowKey] boolValue],
         "S-CORE-056 the clicked window becomes key (%s)", [viewType UTF8String]);
    if ([viewType isEqual:WTPViewTypeColumn]) {
      /* The old column view only activates on the first click, unlike its
       * icon and list views; all three select here. */
      WTP_PASS_FIXED([Selected(client, left) isEqual:@"r2"], "S-CORE-056",
                     "the first click into a column window that is not key selects the item");
    }
    else {
      PASS_EQUAL(Selected(client, left), @"r2",
                 "S-CORE-056 the first click into a window that is not key selects the item");
    }
  }

  /* S-CORE-084: a drag starts in a window that is not key. */
  int which = 0;
  for (NSString *viewType in @[ WTPViewTypeIcon, WTPViewTypeList ]) {
    NSString *name = [NSString stringWithFormat:@"d%d.txt", ++which];
    [client.app setViewType:viewType ofWindow:left];
    [client.app setFrame:NSStringFromRect(NSMakeRect(5, 60, 560, 480)) ofWindow:left];
    Pause(client);
    [client.app selectItems:@[] inWindow:left];
    Click(client, ItemPoint(client, right, @"o1.txt"), nil);
    NSRect into = NSRectFromString([[client windowNumbered:right] objectForKey:WTPWindowFrame]);
    Drag(client, ItemPoint(client, left, name),
         NSMakePoint(NSMaxX(into) - 30, Height - NSMinY(into) - 100));
    PASS([[NSFileManager defaultManager]
             fileExistsAtPath:[other stringByAppendingPathComponent:name]],
         "S-CORE-084 a drag from a window that is not key moves the file (%s)",
         [viewType UTF8String]);
  }

  /* S-CORE-075: the click that brings a window forward names nothing. */
  [client.app setViewType:WTPViewTypeIcon ofWindow:left];
  [client.app setFrame:NSStringFromRect(NSMakeRect(5, 60, 560, 480)) ofWindow:left];
  Pause(client);
  [client.app selectItems:@[ @"r2.txt" ] inWindow:left];
  Click(client, ItemPoint(client, right, @"o1.txt"), nil);
  NSRect label = NSRectFromString([ShItemNamed(client, left, @"r2.txt")
      objectForKey:WTPItemLabelFrame]);
  Click(client, XPoint(label), nil);
  [NSThread sleepForTimeInterval:1.0];
  Key(client, @"z");
  Key(client, @"Return");
  PASS([[NSFileManager defaultManager]
           fileExistsAtPath:[few stringByAppendingPathComponent:@"r2.txt"]],
       "S-CORE-075 a click on a name in a window that is not key starts no rename");
  Key(client, @"Escape");

  /* S-CORE-058: Shift-click after Command-click keeps the rest. */
  for (NSString *viewType in @[ WTPViewTypeList, WTPViewTypeColumn ]) {
    [client.app setViewType:viewType ofWindow:left];
    /* Wide enough for every column to show. */
    [client.app setFrame:NSStringFromRect(NSMakeRect(5, 60, 790, 480)) ofWindow:left];
    Pause(client);
    [client.app selectItems:@[] inWindow:left];
    Click(client, ItemPoint(client, left, @"r1.txt"), nil);
    Click(client, ItemPoint(client, left, @"r5.txt"), @"alt");
    Click(client, ItemPoint(client, left, @"r7.txt"), @"shift");
    PASS_EQUAL(Selected(client, left), @"r1 r5 r6 r7",
               "S-CORE-058 Shift-click adds the range and keeps the separate item");
    Click(client, ItemPoint(client, left, @"r6.txt"), @"shift");
    PASS_EQUAL(Selected(client, left), @"r1 r5 r6",
               "S-CORE-058 a second Shift-click shortens only the range");
    Click(client, ItemPoint(client, left, @"r3.txt"), @"shift");
    PASS_EQUAL(Selected(client, left), @"r1 r3 r4 r5",
               "S-CORE-058 a Shift-click on the other side of the anchor turns the range");
  }

  /* S-CORE-067: Shift-arrow onto a selected icon moves the cursor. */
  NSString *three = VMkdir(root, @"three");
  for (int i = 1; i <= 3; i++) {
    VTouch(three, [NSString stringWithFormat:@"r%d.txt", i]);
  }
  NSNumber *wide = Open(client, three, WTPViewTypeIcon, NSMakeRect(5, 60, 790, 480));
  Click(client, ItemPoint(client, wide, @"r2.txt"), nil);
  /* The icons stand in a row or in a column; step along it. */
  NSRect first = NSRectFromString([ShItemNamed(client, wide, @"r1.txt")
      objectForKey:WTPItemIconFrame]);
  NSRect last = NSRectFromString([ShItemNamed(client, wide, @"r3.txt")
      objectForKey:WTPItemIconFrame]);
  BOOL row = NSMidY(first) == NSMidY(last);
  PASS(row || NSMidX(first) == NSMidX(last), "the three icons stand in one line");
  NSString *forward = row ? @"shift+Right" : @"shift+Down";
  NSString *back = row ? @"shift+Left" : @"shift+Up";
  Key(client, forward);
  PASS_EQUAL(Selected(client, wide), @"r2 r3", "S-CORE-067 Shift-arrow adds the next icon");
  Key(client, back);
  Key(client, back);
  PASS_EQUAL(Selected(client, wide), @"r1 r2 r3",
             "S-CORE-067 Shift-arrow onto a selected icon moves on from it");
  /* S-CORE-054: the plate behind a selected icon has rounded corners. */
  int red, green, blue;
  NSRect plate = NSInsetRect(first, -3, -3);
  Pixel(NSMakePoint(NSMinX(plate) + 1, Height - NSMidY(plate)), &red, &green, &blue);
  PASS(red < 240 && red > 0, "the plate stands behind the selected icon (%d)", red);
  Pixel(NSMakePoint(NSMinX(plate), Height - NSMaxY(plate)), &red, &green, &blue);
  PASS(red > 250 && green > 250 && blue > 250, "the plate's corner is rounded (%d %d %d)", red,
       green, blue);

  /* S-CORE-061: a band resting below the view keeps scrolling. */
  NSNumber *tall = Open(client, many, WTPViewTypeIcon, NSMakeRect(5, 200, 390, 340));
  NSRect frame = NSRectFromString([[client windowNumbered:tall] objectForKey:WTPWindowFrame]);
  first = NSRectFromString([ShItemNamed(client, tall, @"m000.txt")
      objectForKey:WTPItemIconFrame]);
  NSPoint from = NSMakePoint(NSMinX(first) - 12, Height - NSMaxY(first) - 2);
  NSPoint below = NSMakePoint(from.x + 100, Height - NSMinY(frame) + 30);
  ShX([NSString stringWithFormat:@"mousemove %d %d mousedown 1", (int)from.x, (int)from.y]);
  [NSThread sleepForTimeInterval:0.3];
  ShX([NSString stringWithFormat:@"mousemove %d %d", (int)from.x + 40, (int)from.y + 40]);
  [NSThread sleepForTimeInterval:0.3];
  ShX([NSString stringWithFormat:@"mousemove %d %d", (int)below.x, (int)below.y]);
  [NSThread sleepForTimeInterval:3.0];
  /* A grey outline over a faint grey wash. */
  int red2, green2, blue2;
  NSPoint inside = NSMakePoint(from.x + 3, Height - NSMidY(frame));
  Pixel(inside, &red2, &green2, &blue2);
  PASS(red2 > 0 && abs(red2 - blue2) < 20, "S-CORE-061 the band's wash is grey (%d %d %d)", red2,
       green2, blue2);
  /* The outline is one pixel wide, at the pointer's side of the band. */
  BOOL outlined = NO;
  for (int dx = -4; dx <= 0 && !outlined; dx++) {
    Pixel(NSMakePoint(below.x + dx, inside.y), &red2, &green2, &blue2);
    outlined = red2 > 0 && red2 < 200 && abs(red2 - blue2) < 20;
  }
  PASS(outlined, "S-CORE-061 the band has a grey outline");
  ShX(@"mouseup 1");
  Pause(client);
  NSPoint offset = NSPointFromString(
      [[client windowNumbered:tall] objectForKey:WTPWindowScrollOffset]);
  NSUInteger count = 0;
  for (NSDictionary *item in ShItems(client, tall)) {
    count += [[item objectForKey:WTPItemSelected] boolValue] ? 1 : 0;
  }
  PASS(offset.y > NSHeight(frame) * 2,
       "S-CORE-061 the view scrolls while the pointer rests below it (offset %.0f)", offset.y);
  PASS(count > 20, "S-CORE-061 the band reaches what scrolled into view (%d selected)",
       (int)count);

  ShCloseViewersUnder(client, root);
  VRemove(root);
  END_SET("selection with the real pointer")

  [pool release];
  return 0;
}
