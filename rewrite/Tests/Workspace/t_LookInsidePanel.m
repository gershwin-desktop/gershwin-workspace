/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Look Inside panel as a window on a private display: its shape of a
 * shared panel with a data source and reloadData (S-LOOK-300), its keys
 * (S-LOOK-008) and that full screen leaves the window level alone
 * (S-LOOK-003). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWLookInsidePanel.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* Answers a list of items, as a folder window's selection does. */
@interface ListSource : NSObject <GWLookInsideDataSource>
@property (nonatomic, copy) NSArray *items;
@end

@implementation ListSource
- (NSInteger)numberOfPreviewItemsInPreviewPanel:(GWLookInsidePanel *)panel
{
  return (NSInteger)[_items count];
}
- (id)previewPanel:(GWLookInsidePanel *)panel previewItemAtIndex:(NSInteger)index
{
  return [_items objectAtIndex:(NSUInteger)index];
}
@end

@interface GWLookInsidePanel (TestAccess)
- (void)open;
- (BOOL)handleKey:(NSEvent *)event;
- (void)toggleFullScreen:(id)sender;
@end

static NSEvent *Key(NSWindow *window, NSString *characters, NSUInteger flags)
{
  return [NSEvent keyEventWithType:NSKeyDown
                          location:NSZeroPoint
                     modifierFlags:flags
                         timestamp:0
                      windowNumber:[window windowNumber]
                           context:nil
                        characters:characters
       charactersIgnoringModifiers:characters
                         isARepeat:NO
                           keyCode:0];
}

static NSString *Chr(unichar c)
{
  return [NSString stringWithCharacters:&c length:1];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwlookpanel-%@",
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:root
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  NSString *one = [root stringByAppendingPathComponent:@"alpha.txt"];
  NSString *two = [root stringByAppendingPathComponent:@"beta.txt"];
  [@"one" writeToFile:one atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  [@"two" writeToFile:two atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  ListSource *source = [[[ListSource alloc] init] autorelease];

  START_SET(
      "S-LOOK-008 Q-C-0204 Escape closes the panel, Command-O and Command-Down open and close")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  GWLookInsidePanel *panel = [GWLookInsidePanel sharedPreviewPanel];
  NSWindow *window = [panel window];
  /* No item, so that opening with the application has nothing to start. */
  source.items = @[];
  panel.dataSource = source;
  [panel open];
  PASS([panel isOpen], "the panel is open");
  PASS([panel handleKey:Key(window, Chr(0x1b), 0)], "Escape is the panel's key");
  PASS(![panel isOpen], "Escape closes the panel");

  [panel open];
  PASS([panel handleKey:Key(window, @"\r", NSCommandKeyMask)], "Command-Return shows the overview");
  PASS([panel isOpen] && [panel handleKey:Key(window, Chr(0x1b), 0)] && ![panel isOpen],
       "Escape closes the panel also from the overview");

  [panel open];
  PASS([panel handleKey:Key(window, @"o", NSCommandKeyMask)] && ![panel isOpen],
       "Command-O is the panel's chord and closes the panel");
  [panel open];
  PASS([panel handleKey:Key(window, Chr(NSDownArrowFunctionKey), NSCommandKeyMask)] &&
           ![panel isOpen],
       "Command-Down is the panel's chord, not left to the window, and closes the panel");
  END_SET("S-LOOK-008 Q-C-0204 Escape closes the panel, Command-O and Command-Down open and close")

  START_SET("S-LOOK-300 the shape of a shared panel with a data source and reloadData")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  GWLookInsidePanel *panel = [GWLookInsidePanel sharedPreviewPanel];
  PASS(panel == [GWLookInsidePanel sharedPreviewPanel] &&
           [GWLookInsidePanel sharedPreviewPanelExists],
       "there is one shared panel");
  source.items = @[ one, [NSURL fileURLWithPath:two] ];
  panel.dataSource = source;
  panel.currentPreviewItemIndex = 0;
  [panel open];
  PASS_EQUAL([[panel window] title], @"alpha.txt",
             "the title is the name of the item at the index");
  panel.currentPreviewItemIndex = 1;
  [panel reloadData];
  PASS_EQUAL([[panel window] title], @"beta.txt",
             "reloadData asks the data source again; an item may be a URL");
  source.items = @[ one ];
  [panel reloadData];
  PASS(panel.currentPreviewItemIndex == 0 && [[[panel window] title] isEqual:@"alpha.txt"],
       "when the items shrink below the index, the panel starts again at the first");
  [[panel window] close];
  END_SET("S-LOOK-300 the shape of a shared panel with a data source and reloadData")

  START_SET("S-LOOK-003 Q-C-0206 full screen leaves the window level alone")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  GWLookInsidePanel *panel = [GWLookInsidePanel sharedPreviewPanel];
  source.items = @[ one ];
  panel.dataSource = source;
  [panel open];
  NSWindow *window = [panel window];
  NSInteger level = [window level];
  [panel toggleFullScreen:nil];
  PASS([window level] == level && [window level] == NSNormalWindowLevel,
       "full screen does not raise the window above the bars by its level");
  NSRect screen = [([window screen] ?: [NSScreen mainScreen]) frame];
  /* The toolkit may trim a few points of height for its own bars. */
  PASS(NSWidth([window frame]) == NSWidth(screen) &&
           NSHeight([window frame]) > NSHeight(screen) * 0.9,
       "the frame set is the screen's, as a manager without the full screen state needs");
  [panel toggleFullScreen:nil];
  PASS([window level] == NSNormalWindowLevel && NSWidth([window frame]) < NSWidth(screen),
       "leaving full screen gives the frame back, level still normal");
  [window close];
  END_SET("S-LOOK-003 Q-C-0206 full screen leaves the window level alone")

  START_SET("S-LOOK-004 the panel shows its items on a light background")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  GWLookInsidePanel *panel = [GWLookInsidePanel sharedPreviewPanel];
  source.items = @[];
  panel.dataSource = source;
  [panel open];
  NSView *content = [[panel window] contentView];
  [content lockFocus];
  [content drawRect:[content bounds]];
  NSBitmapImageRep *rep =
      [[[NSBitmapImageRep alloc] initWithFocusedViewRect:[content bounds]] autorelease];
  [content unlockFocus];
  NSColor *corner = [[rep colorAtX:4 y:4] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  /* A dark picture, or one with transparent parts, must not vanish into
   * the backdrop, as it would on a dark one. */
  PASS(corner != nil && [corner redComponent] > 0.7 && [corner greenComponent] > 0.7 &&
           [corner blueComponent] > 0.7,
       "the backdrop is light, as the old application's (%g)",
       corner != nil ? [corner redComponent] : -1.0);
  [[panel window] close];
  END_SET("S-LOOK-004 the panel shows its items on a light background")

  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
