/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Desktop pane's Background tab (S-PREF-107): a color well, "Use
 * image" with a Choose button, and the placement; each control writes the
 * `desktopinfo` default the desktop follows (S-DESK-029) as it changes. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWPreferencesWindow.h"
#import "Testing.h"
#import <GWCore/GWCore.h>
#import <objc/runtime.h>

static id FieldOf(id object, const char *name)
{
  Ivar ivar = class_getInstanceVariable([object class], name);
  return ivar != NULL ? object_getIvar(object, ivar) : nil;
}

/* A picture file of one color, w by h pixels. */
static void WritePicture(NSString *path, NSInteger w, NSInteger h, NSColor *color)
{
  NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                  pixelsWide:w
                                                                  pixelsHigh:h
                                                               bitsPerSample:8
                                                             samplesPerPixel:4
                                                                    hasAlpha:YES
                                                                    isPlanar:NO
                                                              colorSpaceName:NSDeviceRGBColorSpace
                                                                 bytesPerRow:0
                                                                bitsPerPixel:0];
  for (NSInteger y = 0; y < h; y++) {
    for (NSInteger x = 0; x < w; x++) {
      [rep setColor:color atX:x y:y];
    }
  }
  [[rep representationUsingType:NSPNGFileType properties:@{}] writeToFile:path atomically:NO];
  [rep release];
}

/* The color the preview shows at a point from its top left: the rendering
 * it draws, read as the desktop's own tests read theirs. */
static NSColor *ColorIn(NSView *view, CGFloat fx, CGFloat fy)
{
  NSImage *rendering = [view valueForKey:@"preview"];
  NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:[rendering TIFFRepresentation]];
  if (rep == nil) {
    return nil;
  }
  return [[rep colorAtX:(NSInteger)(fx * [rep pixelsWide]) y:(NSInteger)(fy * [rep pixelsHigh])]
      colorUsingColorSpaceName:NSDeviceRGBColorSpace];
}

static BOOL IsRed(NSColor *c)
{
  return [c redComponent] > 0.8 && [c greenComponent] < 0.2 && [c blueComponent] < 0.2;
}

static BOOL IsGreen(NSColor *c)
{
  return [c greenComponent] > 0.8 && [c redComponent] < 0.2 && [c blueComponent] < 0.2;
}

/* Runs the loop until the view shows red in its middle, as a picture is
 * read off the main thread. */
static BOOL ShowsRedMiddle(NSView *view)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5.0];
  while (view != nil && !IsRed(ColorIn(view, 0.5, 0.5)) && [deadline timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  return view != nil && IsRed(ColorIn(view, 0.5, 0.5));
}

int main(void)
{
  NSString *home = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-prefsbg-%d-%lu", getpid(),
                                                                (unsigned long)random()]];
  [[NSFileManager defaultManager] createDirectoryAtPath:home
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  setenv("HOME", [home fileSystemRepresentation], 1);
  setenv("GNUSTEP_USER_DEFAULTS_DIR",
         [[home stringByAppendingPathComponent:@"Defaults"] fileSystemRepresentation], 1);
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-PREF-107 the Desktop pane's Background tab")
  if (!StartApplicationServer()) {
    SKIP("no private X server")
  }
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults setObject:@{@"iconsize" : @64, @"imagestyle" : @1} forKey:@"desktopinfo"];
  GWPreferencesWindow *prefs = [GWPreferencesWindow sharedWindow];
  [prefs showPane:@"Desktop"];
  NSColorWell *well = FieldOf(prefs, "_colorWell");
  NSButton *use = FieldOf(prefs, "_useImage");
  NSPopUpButton *style = FieldOf(prefs, "_imageStyle");
  PASS(well != nil && use != nil && style != nil, "the tab has the well, Use image and placement");
  PASS_EQUAL([style itemTitles], (@[ @"Center", @"Fit", @"Tile", @"Scale" ]),
             "the placements are center, fit, tile, scale");
  PASS([style indexOfSelectedItem] == 1, "the stored placement shows");
  PASS([use state] == NSOffState, "no picture is in use");
  [style selectItemAtIndex:3];
  [style performClick:nil];
  PASS([[[defaults dictionaryForKey:@"desktopinfo"] objectForKey:@"imagestyle"] isEqual:@3],
       "choosing a placement stores it at once");
  [well setColor:[NSColor colorWithCalibratedRed:0.5 green:0.25 blue:0 alpha:1]];
  [well sendAction:[well action] to:[well target]];
  NSDictionary *colour = [[defaults dictionaryForKey:@"desktopinfo"] objectForKey:@"backcolor"];
  PASS(fabs([[colour objectForKey:@"red"] doubleValue] - 0.5) < 0.01 &&
           fabs([[colour objectForKey:@"green"] doubleValue] - 0.25) < 0.01,
       "choosing a color stores it at once");
  [use performClick:nil];
  PASS([[[defaults dictionaryForKey:@"desktopinfo"] objectForKey:@"usebackimage"] isEqual:@YES],
       "Use image stores the switch");
  PASS([[[defaults dictionaryForKey:@"desktopinfo"] objectForKey:@"iconsize"] isEqual:@64],
       "keys written elsewhere stay");
  [defaults setObject:@{@"imagestyle" : @0} forKey:@"desktopinfo"];
  [[NSNotificationCenter defaultCenter] postNotificationName:NSUserDefaultsDidChangeNotification
                                                      object:defaults];
  [[prefs window] orderFront:nil];
  [[NSNotificationCenter defaultCenter] postNotificationName:NSUserDefaultsDidChangeNotification
                                                      object:defaults];
  PASS([style indexOfSelectedItem] == 0 && [use state] == NSOffState,
       "a change made elsewhere shows while the pane is open");
  NSString *picture = [home stringByAppendingPathComponent:@"back.png"];
  NSString *document = [home stringByAppendingPathComponent:@"notes.txt"];
  [[NSData dataWithBytes:"x" length:1] writeToFile:picture atomically:NO];
  [[NSData dataWithBytes:"x" length:1] writeToFile:document atomically:NO];
  [defaults setObject:@{@"iconsize" : @64} forKey:@"desktopinfo"];
  PASS(![prefs useBackgroundPicture:document], "a file that is no picture is not taken");
  PASS([[defaults dictionaryForKey:@"desktopinfo"] objectForKey:@"imagepath"] == nil,
       "and nothing is stored for it");
  PASS([prefs useBackgroundPicture:picture], "a picture file dropped on the target is taken");
  NSDictionary *stored = [defaults dictionaryForKey:@"desktopinfo"];
  PASS_EQUAL([stored objectForKey:@"imagepath"], picture, "its path is stored");
  PASS([[stored objectForKey:@"usebackimage"] isEqual:@YES] && [use state] == NSOnState,
       "and the picture is switched on");
  PASS([[stored objectForKey:@"iconsize"] isEqual:@64], "keys written elsewhere stay");
  END_SET("S-PREF-107 the Desktop pane's Background tab")

  START_SET("S-PREF-107 the pane shows the background as the desktop will")
  if (!StartApplicationServer()) {
    SKIP("no private X server")
  }
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSSize screen = [[NSScreen mainScreen] frame].size;
  NSString *picture = [home stringByAppendingPathComponent:@"red.png"];
  WritePicture(picture, (NSInteger)(screen.width / 2), (NSInteger)(screen.height / 2),
               [NSColor colorWithDeviceRed:1 green:0 blue:0 alpha:1]);
  [defaults setObject:@{
    @"backcolor" : @{ @"red" : @0, @"green" : @1, @"blue" : @0, @"alpha" : @1 },
    @"imagestyle" : @0
  }
               forKey:@"desktopinfo"];
  GWPreferencesWindow *prefs = [GWPreferencesWindow sharedWindow];
  [prefs showPane:@"History"];
  [prefs showPane:@"Desktop"];
  NSView *preview = FieldOf(prefs, "_picturePreview");
  PASS(preview != nil && fabs(NSWidth([preview frame]) / NSHeight([preview frame]) -
                              screen.width / screen.height) < 0.05,
       "a small desktop is shaped as the screen");
  BOOL colorOnly = preview != nil && IsGreen(ColorIn(preview, 0.5, 0.5));
  PASS(colorOnly, "with no picture it shows the color");
  [prefs useBackgroundPicture:picture];
  PASS(ShowsRedMiddle(preview), "a picture chosen shows");
  BOOL centered = preview != nil && IsGreen(ColorIn(preview, 0.1, 0.1));
  PASS(centered, "centered at its size relative to the screen, the color around it");
  NSPopUpButton *style = FieldOf(prefs, "_imageStyle");
  [style selectItemAtIndex:3];
  [style performClick:nil];
  BOOL scaled = preview != nil && IsRed(ColorIn(preview, 0.1, 0.1));
  PASS(scaled, "a placement chosen shows at once");
  END_SET("S-PREF-107 the pane shows the background as the desktop will")

  [[NSFileManager defaultManager] removeItemAtPath:home error:NULL];
  [pool drain];
  return 0;
}
