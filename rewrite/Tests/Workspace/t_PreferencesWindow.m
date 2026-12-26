/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Preferences window (Search.md section 3): one window with a place of
 * its own, and controls found by the setting they stand for. */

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

int main(void)
{
  /* Nothing the window stores may reach the real home folder. */
  NSString *home = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-prefs-%d-%lu", getpid(),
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
  GWPreferencesWindow *prefs = [GWPreferencesWindow sharedWindow];
  NSWindow *window = [prefs window];

  CGFloat baseWidth = 0;
  START_SET("S-PREF-001 one window with its own place")
  PASS([GWPreferencesWindow sharedWindow] == prefs, "a second request finds the same window");
  PASS_EQUAL([window title], @"Workspace Preferences", "the title");
  baseWidth = NSWidth([[window contentView] frame]);
  /* Each pane makes the window as tall as its rows and the margin under
   * the lowest; only the height changes between panes, and the top edge
   * stays where it is. */
  [window setFrameTopLeftPoint:NSMakePoint(100, NSMaxY([[NSScreen mainScreen] visibleFrame]) - 10)];
  CGFloat top = NSMaxY([window frame]);
  BOOL fitted = YES, sameWidth = YES, sameTop = YES;
  NSMutableSet *heights = [NSMutableSet set];
  for (NSString *pane in [GWPreferencesDescriptions paneNames]) {
    [prefs showPane:pane];
    NSView *shown = FieldOf(prefs, "_pane");
    CGFloat lowest = 0;
    for (NSView *view in [shown subviews]) {
      lowest = MAX(lowest, NSMaxY([view frame]));
    }
    NSSize content = [[window contentView] frame].size;
    if (fabs(content.height - (lowest + 20)) > 0.5 || NSHeight([shown frame]) != content.height) {
      fitted = NO;
      printf("pane %s: rows end at %g, content %g tall\n", [pane UTF8String], lowest,
             content.height);
    }
    sameWidth = sameWidth && content.width == baseWidth;
    sameTop = sameTop && fabs(NSMaxY([window frame]) - top) < 0.5;
    [heights addObject:@(content.height)];
  }
  PASS(fitted, "every pane is as tall as its rows and the bottom margin of 20");
  PASS([heights count] > 1, "so the window takes each pane's height");
  PASS(sameWidth, "every pane is as wide");
  PASS(sameTop, "and the window keeps its top edge from pane to pane");
  NSRect usable = [[NSScreen mainScreen] visibleFrame];
  PASS(NSMinY([window frame]) >= NSMinY(usable) || NSMaxY([window frame]) >= NSMaxY(usable) - 1,
       "and stays clear of the bottom of the screen's usable area");
  END_SET("S-PREF-001 one window with its own place")

  START_SET("S-PREF-002 a toolbar of panes picks the pane")
  NSToolbar *toolbar = [window toolbar];
  NSArray *names = [GWPreferencesDescriptions paneNames];
  NSMutableArray *identifiers = [NSMutableArray array];
  BOOL pictured = YES;
  for (NSToolbarItem *item in [toolbar items]) {
    [identifiers addObject:[item itemIdentifier]];
    pictured = pictured && [[item label] isEqual:[item itemIdentifier]];
  }
  PASS_EQUAL(identifiers, names, "one item per pane, in the panes' order");
  PASS(pictured, "each item is labelled with its pane");
  PASS([toolbar displayMode] == NSToolbarDisplayModeIconAndLabel &&
           ![toolbar allowsUserCustomization],
       "the items show a picture and a label, and the toolbar is fixed");
  PASS([toolbar isVisible], "the toolbar shows");
  PASS([[toolbar visibleItems] count] == [names count],
       "the window is as wide as every item needs, so none is in the overflow menu (%lu shown)",
       (unsigned long)[[toolbar visibleItems] count]);
  [prefs showPane:@"History"];
  PASS_EQUAL([toolbar selectedItemIdentifier], @"History", "the pane shown is the item selected");
  NSToolbarItem *icons = nil;
  for (NSToolbarItem *item in [toolbar items]) {
    if ([[item itemIdentifier] isEqual:@"Icons"]) {
      icons = item;
    }
  }
  [NSApp sendAction:[icons action] to:[icons target] from:icons];
  PASS_EQUAL([prefs shownPane], @"Icons", "a click on an item shows its pane");
  PASS_EQUAL([toolbar selectedItemIdentifier], @"Icons", "and selects it");
  PASS_EQUAL([window title], @"Workspace Preferences",
             "the title stays the window's own, as a folder window may be named like a pane");
  END_SET("S-PREF-002 a toolbar of panes picks the pane")

  START_SET("S-PREF-003 controls are found by the setting they stand for")
  BOOL allKeyed = YES;
  BOOL allMapBack = YES;
  for (NSString *pane in [GWPreferencesDescriptions paneNames]) {
    [prefs showPane:pane];
    NSMutableSet *expected = [NSMutableSet set];
    for (GWSettingDescription *setting in [GWPreferencesDescriptions descriptionsForPane:pane]) {
      if (setting.type != GWSettingPathList) {
        [expected addObject:setting.key];
      }
    }
    NSDictionary *byKey = FieldOf(prefs, "_controlsByKey");
    if (![[NSSet setWithArray:[byKey allKeys]] isEqual:expected]) {
      allKeyed = NO;
      printf("pane %s: controls %s\n", [pane UTF8String], [[byKey description] UTF8String]);
    }
    NSMapTable *settings = FieldOf(prefs, "_settingsByControl");
    for (NSString *key in byKey) {
      GWSettingDescription *setting = [settings objectForKey:[byKey objectForKey:key]];
      if (![setting.key isEqual:key]) {
        allMapBack = NO;
      }
    }
  }
  PASS(allKeyed, "every pane holds one control per setting, filed under the setting's key");
  PASS(allMapBack, "and each control maps back to the setting it was made for");
  END_SET("S-PREF-003 controls are found by the setting they stand for")

  START_SET("S-PREF-100 the Editor pane shows the icon and name, with Choose below")
  [prefs showPane:@"Editor"];
  NSView *pane = FieldOf(prefs, "_pane");
  NSImageView *icon = FieldOf(prefs, "_editorIcon");
  NSTextField *editorLabel = nil;
  NSButton *choose = nil;
  for (NSView *view in [pane subviews]) {
    if ([view isKindOfClass:[NSTextField class]] &&
        [[(NSTextField *)view stringValue] isEqual:@"Default Editor:"]) {
      editorLabel = (NSTextField *)view;
    }
    if ([view isKindOfClass:[NSButton class]] && [[(NSButton *)view title] isEqual:@"Choose..."]) {
      choose = (NSButton *)view;
    }
  }
  PASS(editorLabel != nil && icon != nil && [icon superview] == pane &&
           NSMaxX([editorLabel frame]) <= NSMinX([icon frame]),
       "the label Default Editor: stands left of the editor's icon");
  PASS(choose != nil && NSMinY([choose frame]) >= NSMaxY([icon frame]) &&
           NSMinX([choose frame]) == NSMinX([icon frame]),
       "Choose... sits below the icon, in the same column");
  END_SET("S-PREF-100 the Editor pane shows the icon and name, with Choose below")

  START_SET("S-PREF-201 every pane is a form of labels and controls, as in Mail")
  /* The labels end at one edge, right-aligned, and the controls start a
   * gap later in one column, in every pane; a pane starts 15 under the
   * toolbar and its rows keep 24 from the sides. */
  BOOL aligned = YES, column = YES, margins = YES;
  for (NSString *name in [GWPreferencesDescriptions paneNames]) {
    [prefs showPane:name];
    NSView *shown = FieldOf(prefs, "_pane");
    CGFloat labelsEnd = -1, controlsStart = -1, top = 1000;
    for (NSView *view in [shown subviews]) {
      top = MIN(top, NSMinY([view frame]));
      margins = margins && NSMinX([view frame]) >= 24 &&
                NSMaxX([view frame]) <= NSWidth([shown frame]) - 24 + 0.5;
      BOOL label = [view isKindOfClass:[NSTextField class]] && ![(NSTextField *)view isEditable] &&
                   [(NSTextField *)view alignment] == NSRightTextAlignment;
      if (label) {
        if (labelsEnd >= 0 && fabs(NSMaxX([view frame]) - labelsEnd) > 0.5) {
          aligned = NO;
          printf("pane %s: a label ends at %g, another at %g\n", [name UTF8String],
                 NSMaxX([view frame]), labelsEnd);
        }
        labelsEnd = NSMaxX([view frame]);
      }
    }
    for (NSView *view in [shown subviews]) {
      BOOL control = [view isKindOfClass:[NSPopUpButton class]] ||
                     [view isKindOfClass:[NSSlider class]] ||
                     ([view isKindOfClass:[NSTextField class]] && [(NSTextField *)view isEditable]);
      if (control) {
        if (controlsStart >= 0 && fabs(NSMinX([view frame]) - controlsStart) > 0.5) {
          column = NO;
          printf("pane %s: a control starts at %g, another at %g\n", [name UTF8String],
                 NSMinX([view frame]), controlsStart);
        }
        controlsStart = NSMinX([view frame]);
      }
    }
    if (labelsEnd >= 0 && controlsStart >= 0 && fabs(controlsStart - labelsEnd - 8) > 0.5) {
      column = NO;
      printf("pane %s: labels end at %g, controls start at %g\n", [name UTF8String], labelsEnd,
             controlsStart);
    }
    margins = margins && fabs(top - 15) < 0.5;
  }
  PASS(aligned, "the labels of a pane are right-aligned and end at one edge");
  PASS(column, "its controls start 8 after them, in one column");
  PASS(margins, "rows start 15 under the toolbar and keep 24 from the sides");
  [prefs showPane:@"Sorting Order"];
  NSPopUpButton *order = [FieldOf(prefs, "_controlsByKey") objectForKey:@"default_sortorder"];
  BOOL noted = NO;
  for (NSView *view in [FieldOf(prefs, "_pane") subviews]) {
    noted = noted || ([view isKindOfClass:[NSTextField class]] &&
                      [[(NSTextField *)view stringValue] hasPrefix:@"The method will apply"] &&
                      NSMinY([view frame]) >= NSMaxY([order frame]) &&
                      NSMinX([view frame]) == NSMinX([order frame]));
  }
  PASS(noted, "what a setting does stands in small text under its control");
  [prefs showPane:@"File Operations"];
  NSView *operations = FieldOf(prefs, "_pane");
  NSTextField *groupLabel = nil;
  for (NSView *view in [operations subviews]) {
    if ([view isKindOfClass:[NSTextField class]] &&
        [[(NSTextField *)view stringValue] isEqual:@"Confirmation:"]) {
      groupLabel = (NSTextField *)view;
    }
  }
  NSButton *move = [FieldOf(prefs, "_controlsByKey") objectForKey:@"moveConfirm"];
  NSButton *copy = [FieldOf(prefs, "_controlsByKey") objectForKey:@"copyConfirm"];
  PASS(groupLabel != nil && fabs(NSMidY([groupLabel frame]) - NSMidY([move frame])) <= 1,
       "a group's name labels its first switch");
  PASS(NSMinY([copy frame]) - NSMaxY([move frame]) == 8 &&
           NSMinX([copy frame]) == NSMinX([move frame]),
       "and its switches follow 8 apart in the control column");
  END_SET("S-PREF-201 every pane is a form of labels and controls, as in Mail")

  START_SET("S-PREF-003 dependent controls sit indented and disabled with their switch")
  [[NSUserDefaults standardUserDefaults] registerDefaults:@{@"SpringLoadedFolders" : @NO}];
  [prefs showPane:@"Spring-loading"];
  NSDictionary *byKey = FieldOf(prefs, "_controlsByKey");
  GWSettingDescription *dependent = nil;
  for (GWSettingDescription *setting in
       [GWPreferencesDescriptions descriptionsForPane:@"Spring-loading"]) {
    if ([setting.dependsOn isEqual:@"SpringLoadedFolders"] && [byKey objectForKey:setting.key]) {
      dependent = setting;
    }
  }
  NSControl *control = dependent != nil ? [byKey objectForKey:dependent.key] : nil;
  PASS(control != nil, "a setting depends on the spring-loading switch");
  PASS(![control isEnabled], "it is disabled while the switch is off");
  PASS(NSMinX([control frame]) >= 16 + 20, "it sits indented under the switch");
  [[NSUserDefaults standardUserDefaults] registerDefaults:@{@"SpringLoadedFolders" : @YES}];
  [prefs showPane:@"Spring-loading"];
  byKey = FieldOf(prefs, "_controlsByKey");
  PASS([(NSControl *)[byKey objectForKey:dependent.key] isEnabled], "and enabled when it is on");
  END_SET("S-PREF-003 dependent controls sit indented and disabled with their switch")

  START_SET("S-PREF-201 labels come from the strings of the pane and a long one widens it")
  GWSettingDescription *wording = nil;
  for (GWSettingDescription *setting in [GWPreferencesDescriptions descriptionsForPane:@"Icons"]) {
    if (wording == nil && setting.type == GWSettingBool && setting.group == nil &&
        setting.dependsOn == nil) {
      wording = setting;
    }
  }
  PASS(wording != nil, "the Icons pane has a plain switch");
  NSString *longLabel = [@"" stringByPaddingToLength:160
                                          withString:@"Wortlaenge "
                                     startingAtIndex:0];
  NSString *bundlePath = [home stringByAppendingPathComponent:@"Strings.bundle"];
  [[NSFileManager defaultManager]
            createDirectoryAtPath:[bundlePath stringByAppendingPathComponent:@"Resources"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  /* A pop-up entry of a choice and the pane chooser's entries are looked up too. */
  GWSettingDescription *choice = [GWPreferencesDescriptions descriptionForKey:@"dockstyle"];
  NSString *firstPane = [[GWPreferencesDescriptions paneNames] firstObject];
  NSString *strings = [NSString
      stringWithFormat:@"\"%@\" = \"%@\";\n\"%@\" = \"Kuvakkeet\";\n\"%@\" = \"Paneeli\";\n",
                       wording.label, longLabel, [choice.choiceTitles objectAtIndex:1], firstPane];
  [strings writeToFile:[bundlePath stringByAppendingPathComponent:@"Resources/Preferences.strings"]
            atomically:NO
              encoding:NSUTF8StringEncoding
                 error:NULL];
  prefs.stringsBundle = [NSBundle bundleWithPath:bundlePath];
  [prefs showPane:@"Icons"];
  NSButton *switchControl = [FieldOf(prefs, "_controlsByKey") objectForKey:wording.key];
  PASS_EQUAL([switchControl title], longLabel, "the label is looked up by its key in the strings");
  CGFloat contentWidth = NSWidth([[window contentView] frame]);
  PASS(contentWidth > baseWidth && NSMaxX([switchControl frame]) <= contentWidth,
       "a long label widens the pane and the window follows");
  PASS_EQUAL([[[[window toolbar] items] firstObject] label], @"Paneeli",
             "the labels of the pane chooser's items are looked up");
  [prefs showPane:@"Desktop"];
  NSPopUpButton *styles = [FieldOf(prefs, "_controlsByKey") objectForKey:@"dockstyle"];
  PASS_EQUAL([[styles itemAtIndex:1] title], @"Kuvakkeet", "so are the entries of a pop-up");
  PASS_EQUAL([[styles itemAtIndex:0] title], [choice.choiceTitles objectAtIndex:0],
             "and an entry without a translation keeps its English text");
  [prefs showPane:@"Icons"];
  prefs.stringsBundle = [NSBundle mainBundle];
  [prefs showPane:@"Icons"];
  PASS(NSWidth([[window contentView] frame]) == baseWidth,
       "and a short one leaves it at its usual width");
  END_SET("S-PREF-201 labels come from the strings of the pane and a long one widens it")

  START_SET("S-PREF-002 the window opens on the pane shown last")
  [prefs showPane:@"History"];
  PASS_EQUAL([[NSUserDefaults standardUserDefaults] stringForKey:@"WorkspacePreferencesPane"],
             @"History", "the pane shown is kept in the defaults");
  GWPreferencesWindow *next = [[GWPreferencesWindow alloc] init];
  PASS_EQUAL([next shownPane], @"History", "the next launch's window opens on it");
  PASS_EQUAL([[[next window] toolbar] selectedItemIdentifier], @"History", "selected");
  /* A pane that is gone, as Sharing is, opens the first. */
  [[NSUserDefaults standardUserDefaults] setObject:@"Sharing" forKey:@"WorkspacePreferencesPane"];
  next = [[GWPreferencesWindow alloc] init];
  PASS_EQUAL([next shownPane], [[GWPreferencesDescriptions paneNames] firstObject],
             "a kept pane that no longer exists opens the first pane");
  END_SET("S-PREF-002 the window opens on the pane shown last")

  START_SET("S-PREF-006 Tab walks a pane's controls from the top down")
  /* Every pane, so a pane shown after another never keeps the key view
   * loop of controls that are gone. */
  BOOL walks = YES;
  for (NSString *name in [GWPreferencesDescriptions paneNames]) {
    [prefs showPane:name];
    NSView *shown = FieldOf(prefs, "_pane");
    NSWindow *window = [prefs window];
    NSMutableArray *focusable = [NSMutableArray array];
    /* The table of Hidden Files is inside its scroll view. */
    NSMutableArray *pending = [NSMutableArray arrayWithArray:[shown subviews]];
    while ([pending count] > 0) {
      NSView *next = [pending lastObject];
      [pending removeLastObject];
      [pending addObjectsFromArray:[next subviews]];
      if ([next canBecomeKeyView]) {
        [focusable addObject:next];
      }
    }
    NSView *view = [window initialFirstResponder];
    NSMutableArray *walked = [NSMutableArray array];
    while (view != nil && [view isDescendantOf:shown] && ![walked containsObject:view] &&
           [walked count] <= [focusable count]) {
      /* Compared in the window, as a page of tabs nests its controls; a
       * control further up is only allowed right of the one before, the
       * next column of a row (the Hidden Files lists and their buttons). */
      NSRect here = [view convertRect:[view bounds] toView:nil];
      NSRect before = [[walked lastObject] convertRect:[[walked lastObject] bounds] toView:nil];
      if ([walked count] > 0 && NSMaxY(here) > NSMaxY(before) + 6 &&
          NSMinX(here) < NSMaxX(before)) {
        break;
      }
      [walked addObject:view];
      view = [view nextValidKeyView];
    }
    if ([walked count] != [focusable count] ||
        ([focusable count] > 0 && view != [walked firstObject] && [view isDescendantOf:shown])) {
      walks = NO;
      printf("pane %s: Tab reaches %lu of %lu controls\n", [name UTF8String],
             (unsigned long)[walked count], (unsigned long)[focusable count]);
    }
  }
  PASS(walks, "from the first control Tab reaches every control of the pane, top down");
  END_SET("S-PREF-006 Tab walks a pane's controls from the top down")

  START_SET("S-PREF-001 the window is placed when it is shown")
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSRect screen = [[NSScreen mainScreen] frame];
  NSRect usable = [[NSScreen mainScreen] visibleFrame];
  /* A place kept from the old application's window, at the bottom of the
   * screen and shorter than any pane with the toolbar. */
  [defaults setObject:[NSString stringWithFormat:@"131 0 396 310 0 0 %d %d", (int)NSWidth(screen),
                                                 (int)NSHeight(screen)]
               forKey:@"NSWindow Frame preferencesWin"];
  GWPreferencesWindow *placed = [[GWPreferencesWindow alloc] init];
  NSWindow *placedWindow = [placed window];
  [placedWindow orderFront:nil];
  NSView *placedPane = FieldOf(placed, "_pane");
  PASS(fabs(NSMinX([placedWindow frame]) - 131) < 1,
       "it opens at the place kept under its frame name (%s)",
       [NSStringFromRect([placedWindow frame]) UTF8String]);
  PASS(NSEqualSizes([[placedWindow contentView] frame].size, [placedPane frame].size),
       "with the size of its pane, not the size kept");
  PASS(NSMinY([placedWindow frame]) >= NSMinY(usable),
       "and moved up clear of the bottom of the usable area");
  PASS_EQUAL([placedWindow frameAutosaveName], @"preferencesWin",
             "its place is kept under the window system's frame name from then on");
  [placedWindow orderOut:nil];
  [placedWindow setFrameAutosaveName:@""];
  /* With no place kept anywhere it opens centered on the screen. */
  [defaults removeObjectForKey:@"NSWindow Frame preferencesWin"];
  [defaults removeVolatileDomainForName:@"GSConfigDomain"];
  GWPreferencesWindow *centered = [[GWPreferencesWindow alloc] init];
  [[centered window] orderFront:nil];
  PASS(fabs(NSMidX([[centered window] frame]) - NSMidX(usable)) <= 1,
       "the first time it opens centered (%s)",
       [NSStringFromRect([[centered window] frame]) UTF8String]);
  [[centered window] orderOut:nil];
  END_SET("S-PREF-001 the window is placed when it is shown")

  [[NSFileManager defaultManager] removeItemAtPath:home error:NULL];
  [pool release];
  return 0;
}
