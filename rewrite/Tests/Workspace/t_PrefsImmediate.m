/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Every control of the Preferences window takes effect as soon as it is
 * changed (S-PREF-004): no button has to be pressed to write a setting. */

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

/* The buttons of the pane that shows, by their titles. */
static NSArray *ButtonTitles(GWPreferencesWindow *prefs)
{
  NSMutableArray *titles = [NSMutableArray array];
  for (NSView *view in [FieldOf(prefs, "_pane") subviews]) {
    if ([view isKindOfClass:[NSButton class]]) {
      [titles addObject:[(NSButton *)view title]];
    }
  }
  return titles;
}

/* Whether the marks of slider are the same distance apart. */
static BOOL StopsEvenlySpaced(NSSlider *slider)
{
  NSInteger marks = [slider numberOfTickMarks];
  if (marks < 3) {
    return NO;
  }
  double gap = [slider tickMarkValueAtIndex:1] - [slider tickMarkValueAtIndex:0];
  for (NSInteger i = 2; i < marks; i++) {
    double next = [slider tickMarkValueAtIndex:i] - [slider tickMarkValueAtIndex:i - 1];
    if (gap <= 0 || fabs(next - gap) > 0.001) {
      return NO;
    }
  }
  return YES;
}

/* Whether moving slider to each mark in turn writes that mark's size. */
static BOOL StopsWrite(NSSlider *slider, NSArray *sizes, NSString *key)
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  if ([slider numberOfTickMarks] != (NSInteger)[sizes count]) {
    return NO;
  }
  for (NSUInteger i = 0; i < [sizes count]; i++) {
    [slider setDoubleValue:[slider tickMarkValueAtIndex:i]];
    [slider sendAction:[slider action] to:[slider target]];
    if (![[defaults objectForKey:key] isEqual:[sizes objectAtIndex:i]]) {
      NSLog(@"mark %lu wrote %@", (unsigned long)i, [defaults objectForKey:key]);
      return NO;
    }
  }
  return YES;
}

int main(void)
{
  /* Nothing the window stores may reach the real home folder. */
  NSString *home = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-prefsnow-%d-%lu", getpid(),
                                                                (unsigned long)random()]];
  [[NSFileManager defaultManager] createDirectoryAtPath:home
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  setenv("HOME", [home fileSystemRepresentation], 1);
  setenv("GNUSTEP_USER_DEFAULTS_DIR",
         [[home stringByAppendingPathComponent:@"Defaults"] fileSystemRepresentation], 1);
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  if (!StartApplicationServer()) {
    printf("SKIP: no private X server\n");
    return 0;
  }
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  GWPreferencesWindow *prefs = [GWPreferencesWindow sharedWindow];
  [[prefs window] orderFront:nil];

  START_SET("S-PREF-106 the hidden folders apply as soon as the list is edited")
  [[GWSettings sharedSettings] setHiddenPaths:@[ @"/tmp/a", @"/tmp/b" ]];
  [prefs showPane:@"Hidden Files"];
  NSArray *titles = ButtonTitles(prefs);
  PASS([titles containsObject:@"Add"] && [titles containsObject:@"Remove"],
       "the list has Add and Remove (%s)", [[titles description] UTF8String]);
  PASS(![titles containsObject:@"Activate changes"], "and no button to activate the changes");
  NSTableView *table = FieldOf(prefs, "_hiddenTable");
  [table selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
  for (NSView *view in [FieldOf(prefs, "_pane") subviews]) {
    if ([view isKindOfClass:[NSButton class]] && [[(NSButton *)view title] isEqual:@"Remove"]) {
      [(NSButton *)view performClick:nil];
    }
  }
  PASS_EQUAL([[GWSettings sharedSettings] hiddenPaths], @[ @"/tmp/b" ],
             "Remove writes the shorter list at once");
  END_SET("S-PREF-106 the hidden folders apply as soon as the list is edited")

  START_SET("S-PREF-101 a text applies once it is entered")
  [defaults removeObjectForKey:@"terminal_services"];
  [defaults setObject:@"xterm" forKey:@"defxterm"];
  [prefs showPane:@"Terminal"];
  PASS(![ButtonTitles(prefs) containsObject:@"Set"], "the pane has no Set button");
  NSTextField *program = [FieldOf(prefs, "_controlsByKey") objectForKey:@"defxterm"];
  [program setStringValue:@"uxterm"];
  [program sendAction:[program action] to:[program target]];
  PASS_EQUAL([defaults objectForKey:@"defxterm"], @"uxterm", "Return writes the program at once");
  [program setStringValue:@"st"];
  [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidEndEditingNotification
                                                      object:program];
  PASS_EQUAL([defaults objectForKey:@"defxterm"], @"st", "and so does leaving the field");
  END_SET("S-PREF-101 a text applies once it is entered")

  START_SET("S-PREF-101 the program field shows the default program when none is stored")
  [defaults removeObjectForKey:@"defxterm"];
  [prefs showPane:@"History"];
  [prefs showPane:@"Terminal"];
  NSTextField *program = [FieldOf(prefs, "_controlsByKey") objectForKey:@"defxterm"];
  PASS_EQUAL([program stringValue], @"xterm", "the field reads xterm as soon as the pane shows");
  END_SET("S-PREF-101 the program field shows the default program when none is stored")

  START_SET("S-PREF-104 thumbnails are on unless the user turned them off")
  [defaults removeObjectForKey:@"use_thumbnails"];
  [prefs showPane:@"Icons"];
  NSButton *thumbnails = [FieldOf(prefs, "_controlsByKey") objectForKey:@"use_thumbnails"];
  PASS(thumbnails != nil && [thumbnails state] == NSOnState,
       "with nothing stored, Use thumbnails is ticked");
  NSString *domain = [[NSProcessInfo processInfo] processName];
  PASS([[defaults persistentDomainForName:domain] objectForKey:@"use_thumbnails"] == nil,
       "and showing it writes nothing");
  [thumbnails performClick:nil];
  PASS([[defaults objectForKey:@"use_thumbnails"] isEqual:@NO], "unticking it writes off at once");
  [thumbnails performClick:nil];
  PASS([[defaults objectForKey:@"use_thumbnails"] isEqual:@YES], "and ticking it on again");
  END_SET("S-PREF-104 thumbnails are on unless the user turned them off")

  START_SET("S-PREF-104 the icon size is a slider of the standard sizes that applies at once")
  [defaults removeObjectForKey:@"iconsize"];
  [prefs showPane:@"Icons"];
  NSSlider *size = [FieldOf(prefs, "_controlsByKey") objectForKey:@"iconsize"];
  NSArray *standard = @[ @16, @22, @32, @48, @64, @96, @128 ];
  PASS([size isKindOfClass:[NSSlider class]], "the Icons pane has an icon size slider");
  PASS([size numberOfTickMarks] == 7 && [size allowsTickMarkValuesOnly],
       "a mark per standard size, snapping to them (%ld marks)", (long)[size numberOfTickMarks]);
  PASS(StopsEvenlySpaced(size), "the marks are evenly spaced, whatever the sizes between them");
  PASS([size isContinuous], "it applies while it is dragged");
  PASS([size doubleValue] == [size tickMarkValueAtIndex:3], "showing the default 48 (%g)",
       [size doubleValue]);
  PASS(StopsWrite(size, standard, @"iconsize"), "each mark writes its size exactly");
  [size setDoubleValue:[size tickMarkValueAtIndex:4]];
  [size sendAction:[size action] to:[size target]];
  PASS([[GWSettings sharedSettings] iconSize] == 64, "and windows read the new size at once");
  [defaults setObject:@52 forKey:@"iconsize"];
  [prefs showPane:@"Icons"];
  /* Showing a pane makes its controls anew. */
  size = [FieldOf(prefs, "_controlsByKey") objectForKey:@"iconsize"];
  PASS([size doubleValue] == [size tickMarkValueAtIndex:3] &&
           [[defaults objectForKey:@"iconsize"] isEqual:@52],
       "a size of the earlier steps of 4 shows at the nearest mark and is kept until moved");
  END_SET("S-PREF-104 the icon size is a slider of the standard sizes that applies at once")

  START_SET("S-PREF-107 the Dock magnification slider snaps to its marks")
  [defaults removeObjectForKey:@"docklargesize"];
  [prefs showPane:@"Desktop"];
  NSSlider *magnified = [FieldOf(prefs, "_controlsByKey") objectForKey:@"docklargesize"];
  NSArray *dockSizes = @[ @32, @48, @64, @96, @128 ];
  PASS([magnified isKindOfClass:[NSSlider class]] && [magnified numberOfTickMarks] == 5 &&
           [magnified allowsTickMarkValuesOnly] && StopsEvenlySpaced(magnified),
       "five evenly spaced marks, the standard sizes from 32 to 128, and only they can be chosen "
       "(%ld)",
       (long)[magnified numberOfTickMarks]);
  PASS([magnified doubleValue] == [magnified tickMarkValueAtIndex:3],
       "it shows the default 96 (%g)", [magnified doubleValue]);
  PASS(StopsWrite(magnified, dockSizes, @"docklargesize"), "each mark writes its size exactly");
  END_SET("S-PREF-107 the Dock magnification slider snaps to its marks")

  [[NSFileManager defaultManager] removeItemAtPath:home error:NULL];
  [pool release];
  return 0;
}
