/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_MenuTree.m - the menu bar and the context menus carry the old
 * application's items: every title, in its order, with its key equivalent
 * and modifiers.  Recorded from the old application with no viewer open;
 * the rewrite may add items of its own between them (Item Flow, Eject, ...),
 * so the list must be a subsequence of what the application answers.
 * Separators are not part of the test protocol; the rewrite's unit test
 * Tests/Workspace/t_MainMenu.m pins them.  Key combinations are compared
 * as in t_Menus.m (an upper-case letter means Shift). */

#import "ShellHelpers.h"
#import "Testing.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>

/* "depth|title|key" lines: depth is the nesting level, key is the key
 * equivalent as the item carries it, preceded by the modifier letters c (Command), s (Shift), o
 * (Option), t (Control), or empty. */
static NSString *const BarTree =
    @"0|Workspace|\n1|About Workspace|\n1|Preferences...|c,\n1|Empty Trash...|cs\177\n"
    @"1|Services|\n1|Hide Workspace|ch\n1|Hide Others|coh\n1|Show All|\n"
    @"0|File|\n1|New Workspace Window|cn\n1|New Folder|csN\n1|Open|co\n1|Open With|\n"
    @"1|Open as Folder|cto\n1|Open in Terminal|csT\n1|Print|cp\n1|Close Window|cw\n"
    @"1|Get Info|ci\n1|Get Summary Info|cti\n1|Compress|\n1|Duplicate|cd\n"
    @"1|Make Alias|cl\n1|Show Original|cr\n1|Look Inside|cy\n1|Share|\n"
    @"1|Move to Trash|c\177\n1|Delete Immediately...|\n1|Find|cf\n1|Label|\n"
    @"2|None|\n2|Red|\n2|Orange|\n2|Yellow|\n2|Green|\n2|Blue|\n2|Purple|\n2|Gray|\n"
    @"0|Edit|\n1|Undo|cz\n1|Redo|csZ\n1|Cut|cx\n1|Copy|cc\n1|Paste|cv\n1|Select All|ca\n"
    @"0|View|\n1|as Icons|c1\n1|as List|c2\n1|as Columns|c3\n1|Show Preview|\n"
    @"1|View Behavior|\n2|Browsing|cb\n2|Spatial|cs\n2|Set Browsing as Default|\n"
    @"2|Set Spatial as Default|\n1|Show|\n2|Role|\n1|Sort By|\n2|Name|\n2|Kind|\n"
    @"2|Date Modified|\n2|Size|\n1|Clean Up|\n1|Clean Up By|\n2|Name|\n2|Kind|\n"
    @"2|Date Modified|\n2|Date Created|\n2|Size|\n2|Label|\n1|Arrange Logically|\n"
    @"1|Show Sidebar|\n1|Show Path Bar|\n1|Show Status Bar|\n1|Hide Toolbar|cot\n"
    @"1|Customize Toolbar...|\n1|Show View Options|cj\n1|Enter Full Screen|ctf\n"
    @"0|Go|\n1|Back|c[\n1|Forward|c]\n1|Enclosing Folder|\n1|Recents|csF\n"
    @"1|Documents|csO\n1|Desktop|csD\n1|Downloads|csL\n1|Music|csM\n1|Pictures|csP\n"
    @"1|Videos|csV\n1|Home|csH\n1|Computer|csC\n1|Transfer|\n1|Network|csK\n"
    @"1|Applications|csA\n1|Utilities|csU\n1|Recent Folders|\n1|Go to Folder...|csG\n"
    @"1|Connect to Server...|ck\n0|Tools|\n1|Run...|csR\n0|Window|\n1|Minimize|cm\n"
    @"1|Zoom|\n1|Cycle Through Windows|c`\n1|Bring All to Front|\n0|Help|\n"
    @"1|Workspace Help|\n1|Gershwin Help|\n1|Feedback|\n1|Legal & Regulatory|\n";

/* The same notation for one level of a context menu. */
static NSString *const DesktopBackgroundMenu =
    @"New Folder\nOpen in Terminal\nGet Info\nPaste\nClean Up\nClean Up By\n"
    @"Change Desktop Background...\nWorkspace Preferences\n";
static NSString *const DiskMenu = @"Open\nOpen in Terminal\nEject\nGet Info\nLook Inside\n";
static NSString *const ViewerBackgroundMenu =
    @"New Folder\nOpen in Terminal\nGet Info\nPaste\nClean Up\nClean Up By\nArrange Logically\n"
    @"Show View Options\n";
static NSString *const ViewerFileMenu =
    @"Open\nOpen With\nOpen in Terminal\nMove to Trash\nGet Info\nCompress \u201ca.txt\u201d\n"
    @"Duplicate\nMake Alias\nLook Inside\nCopy\nLabel\n";

static NSString *Combo(NSDictionary *item)
{
  NSString *key = [item objectForKey:WTPMenuKey];
  NSUInteger mods = [[item objectForKey:WTPMenuModifiers] unsignedIntegerValue];
  NSMutableString *s = [NSMutableString string];

  if ([key length] == 0) {
    return @"";
  }
  if (mods & (1 << 20)) {
    [s appendString:@"c"];
  }
  if ((mods & (1 << 17)) || ![key isEqualToString:[key lowercaseString]]) {
    [s appendString:@"s"];
  }
  if (mods & (1 << 19)) {
    [s appendString:@"o"];
  }
  if (mods & (1 << 18)) {
    [s appendString:@"t"];
  }
  /* The raw key: a Shift item carries the upper-case letter, which is what
   * the keyboard delivers; the lower-case one never matches a real press. */
  [s appendString:key];
  return s;
}

/* Is want (lines) a subsequence of have (lines)? Names the first miss. */
static NSString *FirstMissing(NSArray *want, NSArray *have)
{
  NSUInteger at = 0, i;

  for (i = 0; i < [want count]; i++) {
    NSString *w = [want objectAtIndex:i];

    while (at < [have count] && ![[have objectAtIndex:at] isEqual:w]) {
      at++;
    }
    if (at >= [have count]) {
      return w;
    }
    at++;
  }
  return nil;
}

static void Flatten(WTPClient *c, NSString *path, NSUInteger depth, NSMutableArray *out)
{
  NSArray *items = ShMenu(c, path);
  NSUInteger i;

  for (i = 0; i < [items count]; i++) {
    NSDictionary *it = [items objectAtIndex:i];

    NSString *title = [it objectForKey:WTPMenuTitle];
    NSString *combo = Combo(it);

    /* Titles that follow the state: Undo and Redo name the operation,
     * Compress names the selection, the toolbar and full screen items
     * name the opposite of the present state. */
    if ([title hasPrefix:@"Undo"] || [title hasPrefix:@"Redo"]) {
      title = [title substringToIndex:4];
    }
    else if ([title hasPrefix:@"Compress"]) {
      title = @"Compress";
    }
    else if ([title isEqual:@"Show Toolbar"]) {
      title = @"Hide Toolbar";
    }

    /* The rewrite keeps Command-Up and Command-Option-Delete, which its
     * specification names and the old menu does not show. */
    if ([title isEqual:@"Enclosing Folder"] || [title isEqual:@"Delete Immediately..."]) {
      combo = @"";
    }
    [out addObject:[NSString stringWithFormat:@"%lu|%@|%@", (unsigned long)depth, title, combo]];
    if (depth < 2) {
      Flatten(c, [it objectForKey:WTPMenuPath], depth + 1, out);
    }
  }
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("menu tree")
  NSMutableArray *have = [NSMutableArray array];
  NSMutableArray *want = [NSMutableArray array];
  NSString *miss;
  NSArray *desks;
  NSNumber *dn;
  NSRect r;
  NSString *where;
  NSArray *titles;

  client = [WTPClient connectWithTimeout:3.0];
  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  [client waitUntilIdle:20.0];

  Flatten(client, @"", 0, have);
  [want addObjectsFromArray:[[BarTree substringToIndex:[BarTree length] - 1]
                                componentsSeparatedByString:@"\n"]];
  miss = FirstMissing(want, have);
  PASS(miss == nil,
       "S-DESK-047 the menu bar has every item of the old menu, in order, with its key (first "
       "missing: %s)",
       [(miss ? miss : @"none") UTF8String])

  /* Context menus. */
  desks = ShWindowsOfKind(client, WTPKindDesktop);
  dn = [[desks objectAtIndex:0] objectForKey:WTPWindowNumber];
  r = NSRectFromString([ShItemNamed(client, dn, @"System Disk") objectForKey:WTPItemFrame]);
  [client.app selectItems:[NSArray arrayWithObject:@"System Disk"] inWindow:dn];
  [client waitUntilIdle:10.0];
  where = NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)));
  titles = [ShPlain([client.app contextMenuItemsAtPoint:where
                                               inWindow:dn]) valueForKey:WTPMenuTitle];
  miss = FirstMissing(
      [[DiskMenu substringToIndex:[DiskMenu length] - 1] componentsSeparatedByString:@"\n"],
      titles);
  PASS(miss == nil, "the context menu of a disk on the desktop is the old one (first missing: %s)",
       [(miss ? miss : @"none") UTF8String])
  [client.app selectItems:[NSArray array] inWindow:dn];
  where = NSStringFromPoint(NSMakePoint(NSMinX(r) - 200, NSMidY(r) - 150));
  titles = [ShPlain([client.app contextMenuItemsAtPoint:where
                                               inWindow:dn]) valueForKey:WTPMenuTitle];
  miss = FirstMissing([[DesktopBackgroundMenu substringToIndex:[DesktopBackgroundMenu length] - 1]
                          componentsSeparatedByString:@"\n"],
                      titles);
  PASS(miss == nil, "the context menu of empty desktop space is the old one (first missing: %s)",
       [(miss ? miss : @"none") UTF8String])

  {
    NSString *root = ShFixture(@"menutree");
    NSDictionary *a;
    NSNumber *vw;
    NSRect vf, ir;

    ShWrite([root stringByAppendingPathComponent:@"a.txt"], @"a");
    a = [client.app openFolder:[root stringByResolvingSymlinksInPath] newBrowser:YES];
    [client waitUntilIdle:10.0];
    vw = [a objectForKey:WTPKeyWindow];
    [client.app setViewType:WTPViewTypeIcon ofWindow:vw];
    [client waitUntilIdle:10.0];
    vf = NSRectFromString([ShPlain([client windowNumbered:vw]) objectForKey:WTPWindowFrame]);
    ir = NSRectFromString([ShItemNamed(client, vw, @"a.txt") objectForKey:WTPItemFrame]);
    titles = [ShPlain([client.app
        contextMenuItemsAtPoint:NSStringFromPoint(NSMakePoint(NSMidX(ir), NSMidY(ir)))
                       inWindow:vw]) valueForKey:WTPMenuTitle];
    miss = FirstMissing([[ViewerFileMenu substringToIndex:[ViewerFileMenu length] - 1]
                            componentsSeparatedByString:@"\n"],
                        titles);
    PASS(miss == nil,
         "the context menu of a file in a folder window is the old one (first missing: %s)",
         [(miss ? miss : @"none") UTF8String])
    titles = [ShPlain([client.app
        contextMenuItemsAtPoint:NSStringFromPoint(NSMakePoint(NSMaxX(vf) - 30, NSMinY(vf) + 50))
                       inWindow:vw]) valueForKey:WTPMenuTitle];
    miss = FirstMissing([[ViewerBackgroundMenu substringToIndex:[ViewerBackgroundMenu length] - 1]
                            componentsSeparatedByString:@"\n"],
                        titles);
    PASS(miss == nil,
         "the context menu of empty space in a folder window is the old one (first missing: %s)",
         [(miss ? miss : @"none") UTF8String])
    [client.app closeWindow:vw];
    [client waitUntilIdle:10.0];
    [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  }
  END_SET("menu tree")

  [pool release];
  return 0;
}
