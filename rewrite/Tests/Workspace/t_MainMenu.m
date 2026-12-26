/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The menu bar reads as the old application's does: titles, order,
 * separators and key equivalents (Shell.md section on the menu bar,
 * S-DESK-047).  The tree is rendered one line per item, "-" for a
 * separator, two spaces of indent per level, "[mods+key]" for a key (hex
 * mask: 100000 Command, 20000 Shift, 40000 Control, 80000 Option), with
 * the key as the item carries it: a Shift item needs the upper-case letter,
 * which is what a real press delivers.  Items
 * of the rewrite with no counterpart in the old application: as Item Flow,
 * Sort By None, Date Created and Label, Eject, Write Image to Disk, Clear
 * Menu, Show Hidden Files, and the keys of Delete Immediately and Enclosing
 * Folder.  The same
 * tree without those is checked against the running old application by
 * Tests/Contract/Shell/t_MenuTree.m. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWCommandTable.h"
#import "Testing.h"

static void Render(NSMenu *menu, NSUInteger depth, NSMutableString *out)
{
  for (NSMenuItem *item in [menu itemArray]) {
    NSString *pad = [@"" stringByPaddingToLength:depth * 2 withString:@" " startingAtIndex:0];
    if ([item isSeparatorItem]) {
      [out appendFormat:@"%@-\n", pad];
      continue;
    }
    NSString *key = [item keyEquivalent];
    NSUInteger mods = [item keyEquivalentModifierMask] &
                      (NSCommandKeyMask | NSShiftKeyMask | NSAlternateKeyMask | NSControlKeyMask);
    if ([key length] > 0 && ![key isEqualToString:[key lowercaseString]]) {
      mods |= NSShiftKeyMask;
    }
    [out appendFormat:@"%@%@", pad, [item title]];
    if ([key length] > 0) {
      [out appendFormat:@" [%lx+%@]", (unsigned long)mods,
                        [[key stringByReplacingOccurrencesOfString:@"\x7f" withString:@"DEL"]
                            stringByReplacingOccurrencesOfString:
                                [NSString stringWithFormat:@"%C", (unichar)NSUpArrowFunctionKey]
                                                      withString:@"UP"]];
    }
    [out appendString:@"\n"];
    if ([item submenu] != nil) {
      Render([item submenu], depth + 1, out);
    }
  }
}

static BOOL OffersQuit(NSMenu *menu)
{
  for (NSMenuItem *item in [menu itemArray]) {
    if (sel_isEqual([item action], @selector(terminate:)) || [[item title] hasPrefix:@"Quit"]) {
      return YES;
    }
    if ([item submenu] != nil && OffersQuit([item submenu])) {
      return YES;
    }
  }
  return NO;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("the menu bar tree")
  PASS(StartApplicationServer(), "an application can be created");
  NSMenu *main = [GWCommandTable buildMainMenu];
  NSMutableString *tree = [NSMutableString string];
  Render(main, 0, tree);
  NSString *expected = @"Workspace\n"
                       @"  About Workspace\n"
                       @"  -\n"
                       @"  Preferences... [100000+,]\n"
                       @"  -\n"
                       @"  Empty Trash... [120000+DEL]\n"
                       @"  -\n"
                       @"  Services\n"
                       @"  -\n"
                       @"  Hide Workspace [100000+h]\n"
                       @"  Hide Others [180000+h]\n"
                       @"  Show All\n"
                       @"File\n"
                       @"  New Workspace Window [100000+n]\n"
                       @"  New Folder [120000+N]\n"
                       @"  -\n"
                       @"  Open [100000+o]\n"
                       @"  Open With\n"
                       @"    Other...\n"
                       @"  Open as Folder [140000+o]\n"
                       @"  Open in Terminal [120000+T]\n"
                       @"  Print [100000+p]\n"
                       @"  Close Window [100000+w]\n"
                       @"  -\n"
                       @"  Get Info [100000+i]\n"
                       @"  Get Summary Info [140000+i]\n"
                       @"  -\n"
                       @"  Compress\n"
                       @"  Extract\n"
                       @"  Mount\n"
                       @"  Duplicate [100000+d]\n"
                       @"  Make Alias [100000+l]\n"
                       @"  Show Original [100000+r]\n"
                       @"  Look Inside [100000+y]\n"
                       @"  Share\n"
                       @"  -\n"
                       @"  Move to Trash [100000+DEL]\n"
                       @"  Delete Immediately... [180000+DEL]\n"
                       @"  -\n"
                       @"  Find [100000+f]\n"
                       @"  Label\n"
                       @"    None\n"
                       @"    Red\n"
                       @"    Orange\n"
                       @"    Yellow\n"
                       @"    Green\n"
                       @"    Blue\n"
                       @"    Purple\n"
                       @"    Gray\n"
                       @"  -\n"
                       @"  Eject [100000+e]\n"
                       @"  Write Image to Disk...\n"
                       @"Edit\n"
                       @"  Undo [100000+z]\n"
                       @"  Redo [120000+Z]\n"
                       @"  -\n"
                       @"  Cut [100000+x]\n"
                       @"  Copy [100000+c]\n"
                       @"  Paste [100000+v]\n"
                       @"  Select All [100000+a]\n"
                       @"View\n"
                       @"  as Icons [100000+1]\n"
                       @"  as List [100000+2]\n"
                       @"  as Columns [100000+3]\n"
                       @"  as Item Flow [100000+4]\n"
                       @"  -\n"
                       @"  Show Preview\n"
                       @"  -\n"
                       @"  View Behavior\n"
                       @"    Browsing [100000+b]\n"
                       @"    Spatial [100000+s]\n"
                       @"    -\n"
                       @"    Set Browsing as Default\n"
                       @"    Set Spatial as Default\n"
                       @"  -\n"
                       @"  Show\n"
                       @"    Role\n"
                       @"  -\n"
                       @"  Sort By\n"
                       @"    None\n"
                       @"    Name\n"
                       @"    Kind\n"
                       @"    Date Modified\n"
                       @"    Date Created\n"
                       @"    Size\n"
                       @"    Label\n"
                       @"  -\n"
                       @"  Clean Up\n"
                       @"  Clean Up By\n"
                       @"    Name\n"
                       @"    Kind\n"
                       @"    Date Modified\n"
                       @"    Date Created\n"
                       @"    Size\n"
                       @"    Label\n"
                       @"  Arrange Logically\n"
                       @"  -\n"
                       @"  Show Sidebar\n"
                       @"  Show Path Bar\n"
                       @"  Show Status Bar\n"
                       @"  Show Hidden Files [120000+.]\n"
                       @"  -\n"
                       @"  Hide Toolbar [180000+t]\n"
                       @"  Customize Toolbar...\n"
                       @"  -\n"
                       @"  Show View Options [100000+j]\n"
                       @"  -\n"
                       @"  Enter Full Screen [140000+f]\n"
                       @"Go\n"
                       @"  Back [100000+[]\n"
                       @"  Forward [100000+]]\n"
                       @"  -\n"
                       @"  Enclosing Folder [100000+UP]\n"
                       @"  -\n"
                       @"  Recents [120000+F]\n"
                       @"  Documents [120000+O]\n"
                       @"  Desktop [120000+D]\n"
                       @"  Downloads [120000+L]\n"
                       @"  Music [120000+M]\n"
                       @"  Pictures [120000+P]\n"
                       @"  Videos [120000+V]\n"
                       @"  Home [120000+H]\n"
                       @"  Computer [120000+C]\n"
                       @"  Transfer\n"
                       @"  Network [120000+K]\n"
                       @"  Applications [120000+A]\n"
                       @"  Utilities [120000+U]\n"
                       @"  -\n"
                       @"  Recent Folders\n"
                       @"    Clear Menu\n"
                       @"  Go to Folder... [120000+G]\n"
                       @"  Connect to Server... [100000+k]\n"
                       @"Tools\n"
                       @"  Run... [120000+R]\n"
                       @"Window\n"
                       @"  Minimize [100000+m]\n"
                       @"  Zoom\n"
                       @"  -\n"
                       @"  Cycle Through Windows [100000+`]\n"
                       @"  -\n"
                       @"  Bring All to Front\n"
                       @"Help\n"
                       @"  Workspace Help\n"
                       @"  Gershwin Help\n"
                       @"  -\n"
                       @"  Feedback\n"
                       @"  Legal & Regulatory\n";
  PASS([tree isEqualToString:expected], "the tree is the pinned one\n%s", [tree UTF8String]);
  END_SET("the menu bar tree")

  /* Workspace runs for the whole session, as the old application does, so
   * no menu offers to quit it (S-DESK-047). */
  START_SET("no Quit")
  PASS(!OffersQuit([GWCommandTable buildMainMenu]), "no menu item quits Workspace");
  END_SET("no Quit")
  [pool release];
  return 0;
}
