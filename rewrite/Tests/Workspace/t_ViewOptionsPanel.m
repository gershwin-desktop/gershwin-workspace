/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What the View Options panel shows for an icon view (S-PREF-300, S-PREF-301, S-PREF-305): the
 * title, the icon size in its label, pop-ups for the label position and the background, the
 * colour and picture controls only for a background that is not white, and no saved state. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWViewOptionsPanel.h"
#import "Testing.h"
#import <objc/runtime.h>

/* The window and the options the panel asks its viewer for. */
@interface StubViewer : NSObject
@property (nonatomic, strong) NSWindow *window;
@property (nonatomic, strong) NSMutableDictionary *options;
@end

@implementation StubViewer
- (NSString *)viewType
{
  return @"icon";
}
- (BOOL)alwaysOpensInViewType
{
  return NO;
}
- (id)viewOption:(NSString *)key ofRecord:(NSString *)code
{
  return [_options objectForKey:key];
}
- (void)setViewOption:(id)value forKey:(NSString *)key ofRecord:(NSString *)code
{
  [_options setObject:value forKey:key];
}
- (NSString *)backgroundPicture
{
  return nil;
}
/* A folder nothing was stored for: its record does not hold what the panel shows. */
- (BOOL)viewOptionsSaved
{
  return NO;
}
@end

static void Collect(NSView *view, Class kind, NSMutableArray *found)
{
  if ([view isKindOfClass:kind]) {
    [found addObject:view];
    return;
  }
  for (NSView *sub in [view subviews]) {
    Collect(sub, kind, found);
  }
}

static NSArray *ViewsOf(NSPanel *panel, Class kind)
{
  NSMutableArray *found = [NSMutableArray array];
  Collect([panel contentView], kind, found);
  return found;
}

static NSArray *Texts(NSPanel *panel)
{
  NSMutableArray *texts = [NSMutableArray array];
  for (NSTextField *field in ViewsOf(panel, [NSTextField class])) {
    [texts addObject:[field stringValue]];
  }
  return texts;
}

static NSPopUpButton *PopUpWith(NSPanel *panel, NSString *item)
{
  for (NSPopUpButton *popUp in ViewsOf(panel, [NSPopUpButton class])) {
    if ([popUp indexOfItemWithTitle:item] >= 0) {
      return popUp;
    }
  }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-PREF-301 the icon view options")
  if (!StartApplicationServer()) {
    SKIP("no X server to draw on")
  }
  StubViewer *viewer = [[StubViewer alloc] init];
  viewer.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 200)
                                              styleMask:NSTitledWindowMask
                                                backing:NSBackingStoreBuffered
                                                  defer:YES];
  [viewer.window setTitle:@"Pictures"];
  viewer.options = [@{
    @"iconSize" : @48,
    @"gridSpacing" : @54,
    @"textSize" : @12,
    @"labelOnBottom" : @YES,
    @"backgroundType" : @0
  } mutableCopy];
  GWViewOptionsPanel *panel = [GWViewOptionsPanel sharedPanel];
  [panel followViewer:(GWViewerWindowController *)viewer];

  PASS_EQUAL([panel title], @"Pictures View Options", "the folder's name comes first");
  NSArray *texts = Texts(panel);
  PASS([texts containsObject:@"Icon size: 48 x 48"], "the icon size is in its label (%s)",
       [[texts description] UTF8String]);
  PASS(![texts containsObject:@"48 x 48"] && ![texts containsObject:@"54"],
       "no values beside the sliders");
  PASS(![texts containsObject:@"Saved"] && ![texts containsObject:@"Unsaved"],
       "no saved state is shown");
  PASS_EQUAL([[PopUpWith(panel, @"Right") itemTitles] componentsJoinedByString:@","],
             @"Bottom,Right", "the label position is a pop-up");
  PASS_EQUAL([[PopUpWith(panel, @"Picture") itemTitles] componentsJoinedByString:@","],
             @"White,Color,Picture", "the background is a pop-up");
  PASS([ViewsOf(panel, [NSColorWell class]) count] == 0,
       "a white background offers no colour or picture controls");
  CGFloat white = NSHeight([panel frame]);

  [viewer.options setObject:@1 forKey:@"backgroundType"];
  [panel followViewer:(GWViewerWindowController *)viewer];
  PASS([ViewsOf(panel, [NSColorWell class]) count] == 1 && NSHeight([panel frame]) > white,
       "a colour background offers the colour well and the panel grows");
  END_SET("S-PREF-301 the icon view options")

  [pool release];
  return 0;
}
