/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWCommandTable.h"
#import <GWCore/GWCore.h>

@implementation GWCommand

- (instancetype)initWithPath:(NSString *)path
                       title:(NSString *)title
                         key:(NSString *)key
                   modifiers:(NSUInteger)modifiers
                      action:(SEL)action
                         tag:(NSInteger)tag
{
  self = [super init];
  if (self != nil) {
    _menuPath = [path copy];
    _title = [title copy];
    _keyEquivalent = [key copy];
    _modifiers = modifiers;
    _action = action;
    _tag = tag;
  }
  return self;
}

@end

@implementation GWCommandTable

+ (NSArray *)commands
{
  static NSArray *table;
  if (table != nil) {
    return table;
  }
  const NSUInteger cmd = NSCommandKeyMask;
  const NSUInteger shift = NSShiftKeyMask;
  const NSUInteger option = NSAlternateKeyMask;
  NSString *up = [NSString stringWithFormat:@"%C", (unichar)NSUpArrowFunctionKey];
  /* The Backspace key arrives as the delete character. */
  NSString *backspace = [NSString stringWithFormat:@"%C", (unichar)NSDeleteCharacter];
  struct {
    __unsafe_unretained NSString *path;
    __unsafe_unretained NSString *title;
    __unsafe_unretained NSString *key;
    NSUInteger modifiers;
    const char *action;
    NSInteger tag;
  } spec[] = {
    /* The menus read as the old application's do: same titles, order,
     * separators and keys (checked by Tests/Contract/Shell/t_MenuTree.m).
     * Items of the rewrite that have no counterpart there sit after the
     * old items of their group or at the end of the menu.
     * The application menu goes by the product's name, which the English
     * menu paths use, whatever the executable is called during A/B.
     * A Shift item carries the upper-case letter: the keyboard delivers
     * that one, so a lower-case key never matches a real press. */
    { @"Workspace", @"About Workspace", @"", 0, "showAboutPanel:", 0 },
    { @"Workspace", @"-", @"", 0, NULL, 0 },
    { @"Workspace", @"Preferences...", @",", cmd, "showPreferences:", 0 },
    { @"Workspace", @"-", @"", 0, NULL, 0 },
    { @"Workspace", @"Empty Trash...", backspace, cmd | shift, "emptyTrash:", 0 },
    { @"Workspace", @"-", @"", 0, NULL, 0 },
    /* The toolkit fills it with the services other applications offer. */
    { @"Workspace", @"Services", @"", 0, NULL, 0 },
    { @"Workspace", @"-", @"", 0, NULL, 0 },
    { @"Workspace", @"Hide Workspace", @"h", cmd, "hide:", 0 },
    { @"Workspace", @"Hide Others", @"h", cmd | option, "hideOtherApplications:", 0 },
    { @"Workspace", @"Show All", @"", 0, "unhideAllApplications:", 0 },
    { @"File", @"New Workspace Window", @"n", cmd, "newViewerWindow:", 0 },
    { @"File", @"New Folder", @"N", cmd | shift, "newFolder:", 0 },
    { @"File", @"-", @"", 0, NULL, 0 },
    { @"File", @"Open", @"o", cmd, "openSelection:", 0 },
    /* The applications are filled in each time the submenu opens (S-PREF-401). */
    { @"File > Open With", @"Other...", @"", 0, "openWithOther:", 0 },
    { @"File", @"Open as Folder", @"o", cmd | NSControlKeyMask, "openAsFolder:", 0 },
    { @"File", @"Open in Terminal", @"T", cmd | shift, "openInTerminal:", 0 },
    { @"File", @"Print", @"p", cmd, "printFiles:", 0 },
    { @"File", @"Close Window", @"w", cmd, "closeViewerWindow:", 0 },
    { @"File", @"-", @"", 0, NULL, 0 },
    { @"File", @"Get Info", @"i", cmd, "getInfo:", 0 },
    { @"File", @"Get Summary Info", @"i", cmd | NSControlKeyMask, "getSummaryInfo:", 0 },
    { @"File", @"-", @"", 0, NULL, 0 },
    { @"File", @"Compress", @"", 0, "compress:", 0 },
    /* Enabled for archives only (S-OPS-702, S-OPS-707). */
    { @"File", @"Extract", @"", 0, "extract:", 0 },
    { @"File", @"Mount", @"", 0, "mountArchive:", 0 },
    { @"File", @"Duplicate", @"d", cmd, "duplicate:", 0 },
    { @"File", @"Make Alias", @"l", cmd, "makeAlias:", 0 },
    { @"File", @"Show Original", @"r", cmd, "showOriginal:", 0 },
    { @"File", @"Look Inside", @"y", cmd, "lookInside:", 0 },
    /* A container the extensions and the toolkit may fill. */
    { @"File", @"Share", @"", 0, NULL, 0 },
    { @"File", @"-", @"", 0, NULL, 0 },
    { @"File", @"Move to Trash", backspace, cmd, "moveToTrash:", 0 },
    /* Command-Option-Delete is not in the old menu but is the key
     * of S-OPS-405. */
    { @"File", @"Delete Immediately...", backspace, cmd | option, "deleteImmediately:", 0 },
    { @"File", @"-", @"", 0, NULL, 0 },
    { @"File", @"Find", @"f", cmd, "find:", 0 },
    { @"File > Label", @"None", @"", 0, "setLabel:", GWLabelNone },
    { @"File > Label", @"Red", @"", 0, "setLabel:", GWLabelRed },
    { @"File > Label", @"Orange", @"", 0, "setLabel:", GWLabelOrange },
    { @"File > Label", @"Yellow", @"", 0, "setLabel:", GWLabelYellow },
    { @"File > Label", @"Green", @"", 0, "setLabel:", GWLabelGreen },
    { @"File > Label", @"Blue", @"", 0, "setLabel:", GWLabelBlue },
    { @"File > Label", @"Purple", @"", 0, "setLabel:", GWLabelPurple },
    { @"File > Label", @"Gray", @"", 0, "setLabel:", GWLabelGray },
    /* The disk commands have no counterpart in the old menu. */
    { @"File", @"-", @"", 0, NULL, 0 },
    { @"File", @"Eject", @"e", cmd, "eject:", 0 },
    { @"File", @"Write Image to Disk...", @"", 0, "writeImageToDisk:", 0 },
    { @"Edit", @"Undo", @"z", cmd, "undoFileOperation:", 0 },
    { @"Edit", @"Redo", @"Z", cmd | shift, "redoFileOperation:", 0 },
    { @"Edit", @"-", @"", 0, NULL, 0 },
    { @"Edit", @"Cut", @"x", cmd, "cut:", 0 },
    { @"Edit", @"Copy", @"c", cmd, "copy:", 0 },
    { @"Edit", @"Paste", @"v", cmd, "paste:", 0 },
    { @"Edit", @"Select All", @"a", cmd, "selectAll:", 0 },
    { @"View", @"as Icons", @"1", cmd, "viewAsIcons:", 0 },
    { @"View", @"as List", @"2", cmd, "viewAsList:", 0 },
    { @"View", @"as Columns", @"3", cmd, "viewAsColumns:", 0 },
    { @"View", @"as Item Flow", @"4", cmd, "viewAsFlow:", 0 },
    { @"View", @"-", @"", 0, NULL, 0 },
    { @"View", @"Show Preview", @"", 0, "togglePreview:", 0 },
    { @"View", @"-", @"", 0, NULL, 0 },
    { @"View > View Behavior", @"Browsing", @"b", cmd, "makeBrowsing:", 0 },
    { @"View > View Behavior", @"Spatial", @"s", cmd, "makeSpatial:", 0 },
    { @"View > View Behavior", @"-", @"", 0, NULL, 0 },
    { @"View > View Behavior", @"Set Browsing as Default", @"", 0, "setBrowsingAsDefault:", 0 },
    { @"View > View Behavior", @"Set Spatial as Default", @"", 0, "setSpatialAsDefault:", 0 },
    { @"View", @"-", @"", 0, NULL, 0 },
    /* Has no effect in the old application either. */
    { @"View > Show", @"Role", @"", 0, "showRole:", 0 },
    { @"View", @"-", @"", 0, NULL, 0 },
    { @"View > Sort By", @"None", @"", 0, "sortBy:", GWCommandTagNone },
    { @"View > Sort By", @"Name", @"", 0, "sortBy:", GWSortByName },
    { @"View > Sort By", @"Kind", @"", 0, "sortBy:", GWSortByKind },
    { @"View > Sort By", @"Date Modified", @"", 0, "sortBy:", GWSortByDateModified },
    { @"View > Sort By", @"Date Created", @"", 0, "sortBy:", GWSortByDateCreated },
    { @"View > Sort By", @"Size", @"", 0, "sortBy:", GWSortBySize },
    { @"View > Sort By", @"Label", @"", 0, "sortBy:", GWSortByLabel },
    { @"View", @"-", @"", 0, NULL, 0 },
    { @"View", @"Clean Up", @"", 0, "cleanUp:", 0 },
    { @"View > Clean Up By", @"Name", @"", 0, "cleanUpBy:", GWSortByName },
    { @"View > Clean Up By", @"Kind", @"", 0, "cleanUpBy:", GWSortByKind },
    { @"View > Clean Up By", @"Date Modified", @"", 0, "cleanUpBy:", GWSortByDateModified },
    { @"View > Clean Up By", @"Date Created", @"", 0, "cleanUpBy:", GWSortByDateCreated },
    { @"View > Clean Up By", @"Size", @"", 0, "cleanUpBy:", GWSortBySize },
    { @"View > Clean Up By", @"Label", @"", 0, "cleanUpBy:", GWSortByLabel },
    /* Folder windows only; the desktop never answers it (S-VIEW-050). */
    { @"View", @"Arrange Logically", @"", 0, "arrangeLogically:", 0 },
    { @"View", @"-", @"", 0, NULL, 0 },
    { @"View", @"Show Sidebar", @"", 0, "toggleSidebar:", 0 },
    { @"View", @"Show Path Bar", @"", 0, "togglePathBar:", 0 },
    { @"View", @"Show Status Bar", @"", 0, "toggleStatusBar:", 0 },
    { @"View", @"-", @"", 0, NULL, 0 },
    { @"View", @"Hide Toolbar", @"t", cmd | option, "toggleToolbar:", 0 },
    /* Dimmed while the front window has no toolbar to customize. */
    { @"View", @"Customize Toolbar...", @"", 0, "customizeToolbar:", 0 },
    { @"View", @"-", @"", 0, NULL, 0 },
    { @"View", @"Show View Options", @"j", cmd, "showViewOptions:", 0 },
    { @"View", @"-", @"", 0, NULL, 0 },
    { @"View", @"Enter Full Screen", @"f", cmd | NSControlKeyMask, "toggleViewerFullScreen:", 0 },
    { @"Go", @"Back", @"[", cmd, "goBack:", 0 },
    { @"Go", @"Forward", @"]", cmd, "goForward:", 0 },
    { @"Go", @"-", @"", 0, NULL, 0 },
    /* Command-Up is not in the old menu but is the usual key for it. */
    { @"Go", @"Enclosing Folder", up, cmd, "goToEnclosingFolder:", 0 },
    { @"Go", @"-", @"", 0, NULL, 0 },
    { @"Go", @"Recents", @"F", cmd | shift, "goToRecents:", 0 },
    { @"Go", @"Documents", @"O", cmd | shift, "goToDocuments:", 0 },
    { @"Go", @"Desktop", @"D", cmd | shift, "goToDesktop:", 0 },
    { @"Go", @"Downloads", @"L", cmd | shift, "goToDownloads:", 0 },
    { @"Go", @"Music", @"M", cmd | shift, "goToMusic:", 0 },
    { @"Go", @"Pictures", @"P", cmd | shift, "goToPictures:", 0 },
    { @"Go", @"Videos", @"V", cmd | shift, "goToVideos:", 0 },
    { @"Go", @"Home", @"H", cmd | shift, "goToHome:", 0 },
    { @"Go", @"Computer", @"C", cmd | shift, "goToComputer:", 0 },
    /* Dimmed in the old application too: nothing answers it. */
    { @"Go", @"Transfer", @"", 0, "transfer:", 0 },
    { @"Go", @"Network", @"K", cmd | shift, "goToNetwork:", 0 },
    { @"Go", @"Applications", @"A", cmd | shift, "goToApplications:", 0 },
    { @"Go", @"Utilities", @"U", cmd | shift, "goToUtilities:", 0 },
    { @"Go", @"-", @"", 0, NULL, 0 },
    /* The folders themselves are filled in each time the submenu opens. */
    { @"Go > Recent Folders", @"Clear Menu", @"", 0, "clearRecentFolders:", 0 },
    { @"Go", @"Go to Folder...", @"G", cmd | shift, "goToFolder:", 0 },
    { @"Go", @"Connect to Server...", @"k", cmd, "connectToServer:", 0 },
    /* (T-039) Tools and Help, in the order of the menu bar (S-DESK-047). */
    { @"Tools", @"Run...", @"R", cmd | shift, "runCommand:", 0 },
    { @"Window", @"Minimize", @"m", cmd, "performMiniaturize:", 0 },
    { @"Window", @"Zoom", @"", 0, "performZoom:", 0 },
    { @"Window", @"-", @"", 0, NULL, 0 },
    { @"Window", @"Cycle Through Windows", @"`", cmd, "cycleWindows:", 0 },
    { @"Window", @"-", @"", 0, NULL, 0 },
    { @"Window", @"Bring All to Front", @"", 0, "arrangeInFront:", 0 },
    { @"Help", @"Workspace Help", @"", 0, "showWorkspaceHelp:", 0 },
    { @"Help", @"Gershwin Help", @"", 0, "openHelpLink:", GWHelpLinkGershwin },
    { @"Help", @"-", @"", 0, NULL, 0 },
    { @"Help", @"Feedback", @"", 0, "openHelpLink:", GWHelpLinkFeedback },
    { @"Help", @"Legal & Regulatory", @"", 0, "openHelpLink:", GWHelpLinkLegal },
  };
  NSMutableArray *rows = [NSMutableArray array];
  for (size_t i = 0; i < sizeof(spec) / sizeof(spec[0]); i++) {
    [rows addObject:[[GWCommand alloc]
                        initWithPath:spec[i].path
                               title:spec[i].title
                                 key:spec[i].key
                           modifiers:spec[i].modifiers
                              action:spec[i].action ? sel_registerName(spec[i].action) : NULL
                                 tag:spec[i].tag]];
  }
  table = [rows copy];
  return table;
}

+ (NSMenuItem *)makeItem:(GWCommand *)command title:(NSString *)title
{
  if ([command.title isEqualToString:@"-"]) {
    return (NSMenuItem *)[NSMenuItem separatorItem];
  }
  NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title ?: command.title
                                                action:command.action
                                         keyEquivalent:command.keyEquivalent];
  [item setKeyEquivalentModifierMask:command.modifiers];
  [item setTag:command.tag];
  return item;
}

/* The submenu at path, created on the way when missing. */
+ (NSMenu *)menuAtPath:(NSString *)path in:(NSMenu *)main
{
  NSMenu *menu = main;
  for (NSString *title in [path componentsSeparatedByString:@" > "]) {
    NSMenuItem *item = (NSMenuItem *)[menu itemWithTitle:title];
    if (item == nil) {
      item = (NSMenuItem *)[menu addItemWithTitle:title action:NULL keyEquivalent:@""];
    }
    if ([item submenu] == nil) {
      [menu setSubmenu:[[NSMenu alloc] initWithTitle:title] forItem:item];
    }
    menu = [item submenu];
  }
  return menu;
}

+ (NSMenu *)buildMainMenu
{
  NSMenu *main = [[NSMenu alloc] initWithTitle:@"Main Menu"];
  for (GWCommand *command in [self commands]) {
    NSMenuItem *item = [self makeItem:command title:nil];
    [[self menuAtPath:command.menuPath in:main] addItem:item];
    /* An item with no action and no children of its own is a container
     * the toolkit or an extension fills (Services, Share); without a
     * submenu it would show no arrow and stay dimmed. */
    if (command.action == NULL && ![command.title isEqualToString:@"-"]) {
      [item setSubmenu:[[NSMenu alloc] initWithTitle:command.title]];
    }
  }
  return main;
}

/* The menu brings itself up to date first, as a submenu filled on demand
 * does (T-034); then validate, when given, sees each item, as it can
 * retitle one. */
static void UpdateMenu(NSMenu *menu, BOOL (^validate)(NSMenuItem *item))
{
  if ([[menu delegate] respondsToSelector:@selector(menuNeedsUpdate:)]) {
    [[menu delegate] menuNeedsUpdate:menu];
  }
  if (validate == nil) {
    return;
  }
  for (NSMenuItem *item in [menu itemArray]) {
    if (![item isSeparatorItem]) {
      validate(item);
    }
  }
}

+ (NSMenuItem *)menuItemAtPath:(NSString *)path
{
  return [self menuItemAtPath:path validating:nil];
}

+ (NSMenuItem *)menuItemAtPath:(NSString *)path validating:(BOOL (^)(NSMenuItem *item))validate
{
  NSMenu *menu = [NSApp mainMenu];
  NSMenuItem *found = nil;
  for (NSString *title in [path componentsSeparatedByString:@" > "]) {
    UpdateMenu(menu, validate);
    found = (NSMenuItem *)[menu itemWithTitle:title];
    if (found == nil) {
      return nil;
    }
    menu = [found submenu];
  }
  return found;
}

+ (BOOL)enumerateItemsUnder:(NSString *)menuPath
                 validating:(BOOL (^)(NSMenuItem *item))validate
                 usingBlock:(void (^)(NSMenuItem *item, NSString *path, BOOL enabled))block
{
  NSMenu *menu = [NSApp mainMenu];
  if ([menuPath length] > 0) {
    menu = [[self menuItemAtPath:menuPath validating:validate] submenu];
  }
  if (menu == nil) {
    return NO;
  }
  UpdateMenu(menu, nil);
  for (NSMenuItem *item in [menu itemArray]) {
    if ([item isSeparatorItem]) {
      continue;
    }
    /* Validated before its title is read for the path. */
    BOOL enabled = validate(item);
    NSString *path = [menuPath length] > 0
                         ? [NSString stringWithFormat:@"%@ > %@", menuPath, [item title]]
                         : [item title];
    block(item, path, enabled);
  }
  return YES;
}

+ (NSMenu *)actionMenuForSelectionCount:(NSUInteger)count firstName:(NSString *)name
{
  NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
  NSArray *paths = @[
    @"File > New Folder", @"File > Open", @"-", @"File > Move to Trash", @"-", @"File > Get Info",
    @"File > Compress", @"File > Duplicate", @"File > Make Alias", @"File > Look Inside", @"-",
    @"Edit > Copy", @"-", @"View > Clean Up", @"View > Show View Options"
  ];
  for (NSString *path in paths) {
    if ([path isEqualToString:@"-"]) {
      [menu addItem:(NSMenuItem *)[NSMenuItem separatorItem]];
      continue;
    }
    NSString *title = [path isEqualToString:@"File > Compress"]
                          ? [self compressTitleForCount:count firstName:name]
                          : nil;
    NSMenuItem *item = [self itemForPath:path title:title];
    [item setKeyEquivalent:@""];
    [menu addItem:item];
  }
  return menu;
}

+ (NSString *)compressTitleForCount:(NSUInteger)count firstName:(NSString *)name
{
  if (count == 0) {
    return @"Compress";
  }
  if (count == 1) {
    return [NSString stringWithFormat:@"Compress %C%@%C", (unichar)0x201C, name, (unichar)0x201D];
  }
  return [NSString stringWithFormat:@"Compress %lu Items", (unsigned long)count];
}

+ (NSMenuItem *)itemForPath:(NSString *)path title:(NSString *)title
{
  NSString *parent =
      [[path componentsSeparatedByString:@" > "] count] > 1
          ? [path substringToIndex:[path rangeOfString:@" > " options:NSBackwardsSearch].location]
          : @"";
  NSString *name = [[path componentsSeparatedByString:@" > "] lastObject];
  NSMenuItem *item = nil;
  /* A whole submenu, as the context menu offers Clean Up By and Sort By. */
  NSMenu *submenu = [[NSMenu alloc] initWithTitle:name];
  for (GWCommand *command in [self commands]) {
    if ([command.menuPath isEqualToString:path]) {
      [submenu addItem:[self makeItem:command title:nil]];
    }
  }
  if ([submenu numberOfItems] > 0) {
    item = [[NSMenuItem alloc] initWithTitle:title ?: name action:NULL keyEquivalent:@""];
    [item setSubmenu:submenu];
  }
  else {
    for (GWCommand *command in [self commands]) {
      if ([command.menuPath isEqualToString:parent] && [command.title isEqualToString:name]) {
        item = [self makeItem:command title:title];
        break;
      }
    }
  }
  /* A pop-up menu shows no keys: the old application's did not, and the
   * keys belong to the menu bar. */
  [item setKeyEquivalent:@""];
  return item;
}

@end
