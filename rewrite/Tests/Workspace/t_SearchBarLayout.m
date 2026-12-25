/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The layout of the search bar (S-SRCH-017): at any width and scale no
 * widget overlaps another, the text of every widget sits on one centre
 * line, the count gives way first, and resizing step by step never hides
 * and shows a widget again or moves one back and forth.  The layout
 * routine is checked on its own at several scales, then the real bar of
 * the controller is resized and drawn. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWSearchBarLayout.h"
#import "GWSearchController.h"
#import "Testing.h"
#import <objc/runtime.h>

/* What the controller takes from the rest of the application. */
void GWSaveSearchSpec(GWSearchSpec *spec, NSString *suggestedName) {}

@interface LayoutHost : NSObject <GWSearchHost>
@property (nonatomic, copy) NSString *folder;
@end

@implementation LayoutHost
- (NSString *)searchFolderPath
{
  return _folder;
}
- (void)searchDidChange
{
}
- (void)searchShouldEnd
{
}
@end

@interface GWSearchController (Testing)
- (void)addRow:(id)sender;
- (void)updateState;
@end

/* Makes the query say it is gathering, as it does while results arrive. */
static void SetGathering(GWMetadataQuery *query, BOOL gathering)
{
  Ivar ivar = class_getInstanceVariable([query class], "_gathering");
  *(BOOL *)((char *)(__bridge void *)query + ivar_getOffset(ivar)) = gathering;
}

static id FieldOf(id object, const char *name)
{
  Ivar ivar = class_getInstanceVariable([object class], name);
  return ivar != NULL ? object_getIvar(object, ivar) : nil;
}

static BOOL Shown(NSRect frame)
{
  return NSWidth(frame) > 0 && NSHeight(frame) > 0;
}

/* Two frames share at least a pixel. */
static BOOL Overlap(NSRect a, NSRect b)
{
  return Shown(a) && Shown(b) && NSMinX(a) < NSMaxX(b) && NSMinX(b) < NSMaxX(a) &&
         NSMinY(a) < NSMaxY(b) && NSMinY(b) < NSMaxY(a);
}

static BOOL OnGrid(CGFloat v, CGFloat scale)
{
  return fabs(v * scale - round(v * scale)) < 0.001;
}

/* The scope line as the controller builds it: label, scope, match, then
 * spinner, count, Stop, Save and add at the right. */
static const NSUInteger LineCount = 8;
static void SampleLine(GWSearchBarItem *items)
{
  GWSearchBarItem sample[] = {
    { 44, 14, NO, 0 },  { 220, 20, NO, 0 }, { 130, 20, NO, 0 }, { 16, 16, YES, 2 },
    { 52, 14, YES, 1 }, { 50, 20, YES, 0 }, { 50, 20, YES, 0 }, { 24, 20, YES, 0 },
  };
  memcpy(items, sample, sizeof(sample));
}

/* The bar's visible widgets, in the order the bar holds them. */
static NSArray *Widgets(NSView *bar)
{
  NSMutableArray *found = [NSMutableArray array];
  for (NSView *view in [bar subviews]) {
    if (![view isHidden] && [view superview] == bar && Shown([view frame]) &&
        ([view isKindOfClass:[NSControl class]] ||
         [view isKindOfClass:[NSProgressIndicator class]])) {
      [found addObject:view];
    }
  }
  return found;
}

/* A pixel of the drawing, as one number per channel summed. */
static int Sum(NSBitmapImageRep *rep, NSInteger x, NSInteger y)
{
  NSUInteger p[4] = { 0, 0, 0, 0 };
  [rep getPixel:p atX:x y:y];
  return (int)(p[0] + p[1] + p[2]);
}

/* The bar drawn as it is shown. */
static NSBitmapImageRep *Drawn(NSView *bar)
{
  [[bar window] display];
  [bar lockFocus];
  NSBitmapImageRep *rep =
      [[[NSBitmapImageRep alloc] initWithFocusedViewRect:[bar bounds]] autorelease];
  [bar unlockFocus];
  return rep;
}

/* Takes the text off a widget, or puts it back from saved. */
static id SwapText(NSView *view, id saved)
{
  id old = nil;
  if ([view isKindOfClass:[NSSegmentedControl class]]) {
    NSSegmentedControl *control = (NSSegmentedControl *)view;
    NSMutableArray *labels = [NSMutableArray array];
    for (NSInteger i = 0; i < [control segmentCount]; i++) {
      [labels addObject:[control labelForSegment:i] ?: @""];
      [control setLabel:saved != nil ? [saved objectAtIndex:i] : @"" forSegment:i];
    }
    old = labels;
  }
  else if ([view isKindOfClass:[NSButton class]]) {
    old = [(NSButton *)view title];
    [(NSButton *)view setTitle:saved ?: @""];
  }
  else if ([view isKindOfClass:[NSTextField class]]) {
    old = [(NSTextField *)view stringValue];
    [(NSTextField *)view setStringValue:saved ?: @""];
  }
  return old;
}

/* The top row of a widget's text: the first row where the bar drawn with
 * the text differs from the bar drawn without it.  Bezels and their
 * gradients are the same in both, so only glyphs count. */
static NSInteger TextTop(NSBitmapImageRep *with, NSBitmapImageRep *without, NSRect frame,
                         CGFloat scale)
{
  NSInteger x0 = MAX((NSInteger)floor(NSMinX(frame) * scale), 0);
  NSInteger x1 = MIN((NSInteger)ceil(NSMaxX(frame) * scale), [with pixelsWide]);
  NSInteger y0 = MAX((NSInteger)floor(NSMinY(frame) * scale) - 3, 0);
  NSInteger y1 = MIN((NSInteger)ceil(NSMaxY(frame) * scale) + 3, [with pixelsHigh]);
  for (NSInteger y = y0; y < y1; y++) {
    for (NSInteger x = x0; x < x1; x++) {
      if (abs(Sum(with, x, y) - Sum(without, x, y)) > 90) {
        return y;
      }
    }
  }
  return -1;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-SRCH-017 the layout routine")
  GWSearchBarItem items[LineCount];
  NSRect frames[LineCount];
  SampleLine(items);
  CGFloat scales[] = { 1, 1.5, 2 };
  BOOL apart = YES, centred = YES, grid = YES, order = YES, inLine = YES;
  for (int s = 0; s < 3; s++) {
    CGFloat scale = scales[s];
    for (CGFloat width = 0; width <= 1400; width += 1) {
      GWSearchBarLayOutLine(width, scale, items, LineCount, frames);
      CGFloat centre = -1;
      for (NSUInteger i = 0; i < LineCount; i++) {
        if (!Shown(frames[i])) {
          continue;
        }
        for (NSUInteger j = i + 1; j < LineCount; j++) {
          if (Overlap(frames[i], frames[j])) {
            apart = NO;
            NSLog(@"width %g scale %g: %lu %@ overlaps %lu %@", width, scale, (unsigned long)i,
                  NSStringFromRect(frames[i]), (unsigned long)j, NSStringFromRect(frames[j]));
          }
          if (Shown(frames[j]) && NSMinX(frames[j]) < NSMaxX(frames[i])) {
            order = NO;
          }
        }
        if (centre < 0) {
          centre = NSMidY(frames[i]);
        }
        /* Within a device pixel of each other. */
        if (fabs(NSMidY(frames[i]) - centre) * scale > 1) {
          centred = NO;
        }
        if (!OnGrid(NSMinX(frames[i]), scale) || !OnGrid(NSMinY(frames[i]), scale)) {
          grid = NO;
        }
        if (NSMinY(frames[i]) < 0 || NSMaxY(frames[i]) > GWSearchBarLineHeight) {
          inLine = NO;
        }
      }
      /* The count gives way before the spinner, nothing else ever. */
      if (Shown(frames[4]) && !Shown(frames[3])) {
        order = NO;
      }
      for (NSUInteger i = 0; i < LineCount; i++) {
        if (items[i].givesWay == 0 && !Shown(frames[i])) {
          order = NO;
        }
      }
    }
  }
  PASS(apart, "no two widgets overlap at any width from 0 to 1400 points at 1, 1.5 and 2");
  PASS(order, "the widgets keep their order, the count gives way first, then the spinner");
  PASS(centred, "every widget is centred on the line's centre within a device pixel");
  PASS(grid, "every frame starts on a whole device pixel");
  PASS(inLine, "every widget lies inside the line");
  GWSearchBarLayOutLine(1000, 1, items, LineCount, frames);
  PASS(NSMinX(frames[0]) == GWSearchBarMargin && NSMaxX(frames[7]) == 1000 - GWSearchBarMargin,
       "a wide line runs from margin to margin");
  PASS(NSMinX(frames[1]) - NSMaxX(frames[0]) == GWSearchBarGap &&
           NSMinX(frames[5]) - NSMaxX(frames[4]) == GWSearchBarGap,
       "the widgets of a group are one gap apart");
  GWSearchBarLayOutLine(300, 1, items, LineCount, frames);
  PASS(NSMinX(frames[5]) >= NSMaxX(frames[2]) + GWSearchBarGroupGap,
       "a narrow line keeps the right group after the left one and clips it at the edge");
  NSRect withSpinner[LineCount];
  GWSearchBarLayOutLine(1000, 1, items, LineCount, withSpinner);
  items[3].width = 0;
  GWSearchBarLayOutLine(1000, 1, items, LineCount, frames);
  PASS(!Shown(frames[3]) && NSEqualRects(frames[4], withSpinner[4]),
       "a widget of no width, the spinner at rest, is not shown and the count keeps its place");
  /* The narrowest line that holds the count beside a spinning spinner. */
  CGFloat narrowest = 1000;
  items[3].width = 16;
  while (narrowest > 0) {
    GWSearchBarLayOutLine(narrowest - 1, 1, items, LineCount, frames);
    if (!Shown(frames[4])) {
      break;
    }
    narrowest--;
  }
  items[3].width = 0;
  GWSearchBarLayOutLine(narrowest - 16 - GWSearchBarGap, 1, items, LineCount, frames);
  PASS(Shown(frames[4]), "and it takes no room from the count (%g)", narrowest);
  END_SET("S-SRCH-017 the layout routine")

  if (!StartApplicationServer()) {
    printf("SKIP: no private X server\n");
    [pool release];
    return 0;
  }
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-searchlayout-%d", getpid()]]
      stringByResolvingSymlinksInPath];
  NSString *docs = [root stringByAppendingPathComponent:@"Downloads"];
  [[NSFileManager defaultManager] createDirectoryAtPath:docs
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  LayoutHost *host = [[LayoutHost alloc] init];
  host.folder = docs;
  GWSearchController *search = [[GWSearchController alloc] initWithHost:host];
  [search beginInFolder:docs];
  NSView *bar = search.bar;
  NSTextField *count = FieldOf(search, "_count");
  /* The width of a count with many results. */
  [count setStringValue:@"12345 items"];

  START_SET("S-SRCH-017 the bar at any width")
  BOOL apart = YES, inLine = YES, steady = YES, once = YES, follows = YES;
  NSView *add = FieldOf(search, "_add");
  NSView *stop = FieldOf(search, "_stop");
  NSView *match = FieldOf(search, "_match");
  NSMutableDictionary *last = [NSMutableDictionary dictionary];
  NSMutableDictionary *toggles = [NSMutableDictionary dictionary];
  /* Narrowed point by point, as a drag does, then widened again. */
  for (int pass = 0; pass < 2; pass++) {
    for (int step = 0; step <= 900; step++) {
      CGFloat width = pass == 0 ? 1200 - step : 300 + step;
      /* As the window sets it (S-VIEW-317). */
      [bar setFrame:NSMakeRect(0, 0, width, NSHeight([bar frame]))];
      /* The right group keeps to the right edge, or follows the match
       * control one group gap after it and is clipped. */
      if (NSMaxX([add frame]) != width - GWSearchBarMargin &&
          NSMinX([stop frame]) != NSMaxX([match frame]) + GWSearchBarGroupGap) {
        follows = NO;
      }
      NSArray *widgets = Widgets(bar);
      for (NSUInteger i = 0; i < [widgets count]; i++) {
        NSRect a = [[widgets objectAtIndex:i] frame];
        for (NSUInteger j = i + 1; j < [widgets count]; j++) {
          NSRect b = [[widgets objectAtIndex:j] frame];
          if (Overlap(a, b)) {
            if (apart) {
              NSLog(@"width %g: %@ %@ overlaps %@ %@", width, [widgets objectAtIndex:i],
                    NSStringFromRect(a), [widgets objectAtIndex:j], NSStringFromRect(b));
            }
            apart = NO;
          }
        }
        if (NSMinY(a) < 0 || NSMaxY(a) > GWSearchBarLineHeight) {
          inLine = NO;
        }
      }
      for (NSView *view in [bar subviews]) {
        NSValue *key = [NSValue valueWithNonretainedObject:view];
        BOOL visible = ![view isHidden] && Shown([view frame]);
        NSArray *before = [last objectForKey:key];
        if (before != nil) {
          if ([[before objectAtIndex:0] boolValue] != visible) {
            [toggles setObject:@([[toggles objectForKey:key] intValue] + 1) forKey:key];
          }
          /* Narrowing never moves a widget right, widening never left. */
          CGFloat was = [[before objectAtIndex:1] doubleValue];
          if (visible && [[before objectAtIndex:0] boolValue] &&
              (pass == 0 ? NSMinX([view frame]) > was : NSMinX([view frame]) < was)) {
            steady = NO;
          }
        }
        [last setObject:@[ @(visible), @(NSMinX([view frame])) ] forKey:key];
      }
    }
    for (NSNumber *n in [toggles allValues]) {
      if ([n intValue] > 1) {
        once = NO;
      }
    }
    [toggles removeAllObjects];
  }
  PASS(apart, "no two widgets of the bar overlap from 1200 down to 300 points and back");
  PASS(follows, "Stop, Save and add follow the right edge as the window sets the bar's frame");
  PASS(inLine, "every widget lies inside the scope line");
  PASS(steady, "resizing moves every widget one way only");
  PASS(once, "resizing one way hides or shows a widget at most once");
  [bar setFrame:NSMakeRect(0, 0, 300, NSHeight([bar frame]))];
  PASS([count isHidden] || !Shown([count frame]), "the count gives way in a narrow bar");
  [bar setFrame:NSMakeRect(0, 0, 1000, NSHeight([bar frame]))];
  PASS(![count isHidden] && Shown([count frame]), "and shows in a wide one");
  END_SET("S-SRCH-017 the bar at any width")

  START_SET("S-SRCH-017 the spinner takes room only while it spins")
  /* The narrowest bar that shows the count with the search at rest. */
  [count setStringValue:@"2 items"];
  CGFloat narrowest = 800;
  while (narrowest > 200) {
    [bar setFrame:NSMakeRect(0, 0, narrowest - 1, NSHeight([bar frame]))];
    if ([count isHidden]) {
      break;
    }
    narrowest--;
  }
  [bar setFrame:NSMakeRect(0, 0, narrowest, NSHeight([bar frame]))];
  PASS(![count isHidden], "the count shows at %g points at rest", narrowest);
  SetGathering(search.query, YES);
  [search updateState];
  PASS([count isHidden], "a spinning spinner takes the room, so the count gives way");
  SetGathering(search.query, NO);
  [search updateState];
  PASS(![count isHidden], "when the search ends the count comes back at once");
  [bar setFrame:NSMakeRect(0, 0, 1000, NSHeight([bar frame]))];
  END_SET("S-SRCH-017 the spinner takes room only while it spins")

  START_SET("S-SRCH-017 the text of every widget on one line")
  NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1000, 200)
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  [bar setFrame:NSMakeRect(0, 0, 1000, search.barHeight)];
  [[window contentView] addSubview:bar];
  [bar setFrameSize:NSMakeSize(1000, search.barHeight)];
  [window orderFront:nil];
  NSBitmapImageRep *with = Drawn(bar);
  CGFloat scale = [with pixelsWide] / NSWidth([bar bounds]);
  if (getenv("SEARCHBAR_PNG") != NULL) {
    [[with representationUsingType:NSPNGFileType
                        properties:@{}] writeToFile:@(getenv("SEARCHBAR_PNG")) atomically:NO];
  }
  NSMutableArray *measured = [NSMutableArray array];
  NSMutableArray *saved = [NSMutableArray array];
  for (NSView *view in Widgets(bar)) {
    /* The plus is a sign, not a line of text with a cap height. */
    if (![view isKindOfClass:[NSProgressIndicator class]] &&
        !([view isKindOfClass:[NSButton class]] && [[(NSButton *)view title] isEqual:@"+"])) {
      [measured addObject:view];
      [saved addObject:SwapText(view, nil)];
    }
  }
  NSBitmapImageRep *without = Drawn(bar);
  NSMutableArray *tops = [NSMutableArray array];
  NSMutableArray *names = [NSMutableArray array];
  for (NSUInteger i = 0; i < [measured count]; i++) {
    NSView *view = [measured objectAtIndex:i];
    SwapText(view, [saved objectAtIndex:i]);
    [tops addObject:@(TextTop(with, without, [view frame], scale))];
    [names addObject:[[saved objectAtIndex:i] description]];
  }
  NSLog(@"text tops %@ of %@", tops, names);
  NSInteger high = [[tops valueForKeyPath:@"@max.integerValue"] integerValue];
  NSInteger low = [[tops valueForKeyPath:@"@min.integerValue"] integerValue];
  PASS([tops count] >= 6 && low >= 0,
       "the label, both controls, the count, Stop and Save draw text");
  PASS(high - low <= 1, "their text tops agree within a pixel (%ld to %ld)", (long)low, (long)high);
  END_SET("S-SRCH-017 the text of every widget on one line")

  START_SET("S-SRCH-017 the criteria rows")
  NSUInteger guard = 0;
  while ([(NSButton *)FieldOf(search, "_add") isEnabled] && guard++ < 40) {
    [search addRow:nil];
  }
  [search addBarField];
  BOOL rowsApart = YES, rowsCentred = YES, rowsInLine = YES;
  NSUInteger lines = 0;
  for (CGFloat width = 200; width <= 1200; width += 7) {
    [bar setFrame:NSMakeRect(0, 0, width, search.barHeight)];
    for (NSView *line in [bar subviews]) {
      if ([line isKindOfClass:[NSControl class]] || [line isHidden]) {
        continue;
      }
      lines++;
      NSArray *parts = [line subviews];
      for (NSUInteger i = 0; i < [parts count]; i++) {
        NSRect a = [[parts objectAtIndex:i] frame];
        if (fabs(NSMidY(a) - GWSearchBarLineHeight / 2) > 1) {
          rowsCentred = NO;
        }
        if (NSMinY(a) < 0 || NSMaxY(a) > GWSearchBarLineHeight) {
          rowsInLine = NO;
        }
        for (NSUInteger j = i + 1; j < [parts count]; j++) {
          if (Overlap(a, [[parts objectAtIndex:j] frame])) {
            rowsApart = NO;
          }
        }
      }
    }
  }
  PASS(lines > 0, "the rows were measured");
  PASS(rowsApart, "no two controls of a criteria row overlap from 200 to 1200 points");
  PASS(rowsCentred, "every control of a row is centred on the row's centre line");
  PASS(rowsInLine, "every control lies inside its row");
  NSRect fieldFrame = [search.barField frame];
  PASS(NSMinY(fieldFrame) >= GWSearchBarLineHeight &&
           NSMaxY(fieldFrame) <= 2 * GWSearchBarLineHeight,
       "the bar's field has a line of its own under the scope line");
  END_SET("S-SRCH-017 the criteria rows")

  [search end];
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
