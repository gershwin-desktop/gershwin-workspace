/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWCommandTable.h"
#import "GWLocalization.h"
#import <GWCore/GWCore.h>
#import <GWPlatform/GWWindowServer.h>

/* The menus and submenus the paths of the table name: a path is English,
 * and each of its names is shown as the user's language has it. */
static NSString *const GWMenuNames[]
    __attribute__((unused)) = { GWLocalizedNoop(@"File", @"menu"),
                                GWLocalizedNoop(@"Edit", @"menu"),
                                GWLocalizedNoop(@"View", @"menu"),
                                GWLocalizedNoop(@"Go", @"menu"),
                                GWLocalizedNoop(@"Tools", @"menu"),
                                GWLocalizedNoop(@"Window", @"menu"),
                                GWLocalizedNoop(@"Help", @"menu"),
                                GWLocalizedNoop(@"Open With", @"submenu of File"),
                                GWLocalizedNoop(@"Label", @"submenu of File"),
                                GWLocalizedNoop(@"View Behavior", @"submenu of View"),
                                GWLocalizedNoop(@"Show", @"submenu of View"),
                                GWLocalizedNoop(@"Sort By", @"submenu of View"),
                                GWLocalizedNoop(@"Clean Up By", @"submenu of View"),
                                GWLocalizedNoop(@"Recent Folders", @"submenu of Go") };

/* The English title of a shown one: the key whose translation it is, or
 * the title itself when it has none (a folder of Recent Folders).  The
 * test protocol names menu items by English paths (WTP.h). */
static NSString *EnglishTitle(NSString *shown)
{
  static NSDictionary *keys;
  if (keys == nil) {
    NSMutableDictionary *inverse = [NSMutableDictionary dictionary];
    NSString *path = [GWLocalizationBundle() pathForResource:@"Localizable" ofType:@"strings"];
    NSString *text = path != nil ? [NSString stringWithContentsOfFile:path
                                                             encoding:NSUTF8StringEncoding
                                                                error:NULL]
                                 : nil;
    NSDictionary *table = [text propertyListFromStringsFileFormat];
    for (NSString *key in [[table allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
      NSString *value = [table objectForKey:key];
      /* Of two keys with one translation the first wins, so the answer
       * does not depend on the order of a dictionary. */
      if ([inverse objectForKey:value] == nil) {
        [inverse setObject:key forKey:value];
      }
    }
    keys = [inverse copy];
  }
  return [keys objectForKey:shown] ?: shown;
}

/* The item of menu named by an English title. */
static NSMenuItem *ItemNamed(NSMenu *menu, NSString *english)
{
  NSMenuItem *item = (NSMenuItem *)[menu itemWithTitle:GWLocalizedKey(english)];
  return item ?: (NSMenuItem *)[menu itemWithTitle:english];
}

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

/* The Go places with a counterpart in the other domain (S-VIEW-363): their
 * command reads Option itself, from the key press or from the keyboard. */
static BOOL ActionReadsOption(SEL action)
{
  return action != NULL && (sel_isEqual(action, @selector(goToHome:)) ||
                            sel_isEqual(action, @selector(goToComputer:)) ||
                            sel_isEqual(action, @selector(goToApplications:)));
}

/* The first item of menu or of its submenus that match takes, or nil. */
static NSMenuItem *FindItem(NSMenu *menu, BOOL (^match)(NSMenuItem *item))
{
  for (NSMenuItem *item in [menu itemArray]) {
    NSMenuItem *found = [item submenu] != nil ? FindItem([item submenu], match)
                        : match(item)         ? item
                                              : nil;
    if (found != nil) {
      return found;
    }
  }
  return nil;
}

/* The item whose command reads Option and whose key is pressed with Option
 * held in addition, or nil.  The toolkit's rule otherwise: Shift counts
 * only for function and control keys. */
static NSMenuItem *OptionItem(NSMenu *menu, NSString *key, NSUInteger flags)
{
  NSUInteger relevant = NSCommandKeyMask | NSAlternateKeyMask | NSControlKeyMask;
  if ((flags & NSFunctionKeyMask) != 0 ||
      [[NSCharacterSet controlCharacterSet] characterIsMember:[key characterAtIndex:0]]) {
    relevant |= NSShiftKeyMask;
  }
  return FindItem(menu, ^BOOL(NSMenuItem *item) {
    return ActionReadsOption([item action]) && [[item keyEquivalent] isEqualToString:key] &&
           (flags & relevant) ==
               (([item keyEquivalentModifierMask] | NSAlternateKeyMask) & relevant);
  });
}

/* The item with Shift among its modifiers on a printing key that is no
 * letter (Command-Shift-period) that the press is on, or nil.  It carries
 * the key's own character, which Shift turns into another one that depends
 * on the layout, so the press is matched by the key it is on as well as by
 * its character.  Control and function keys (Command-Shift-Backspace) do
 * not change with Shift and keep the toolkit's rule. */
static NSMenuItem *ShiftSymbolItem(NSMenu *menu, NSEvent *event)
{
  NSString *pressed = [event charactersIgnoringModifiers];
  NSString *unshifted = [[GWWindowServer sharedServer] unshiftedCharacterOfKeyCode:[event keyCode]];
  return FindItem(menu, ^BOOL(NSMenuItem *item) {
    NSString *key = [item keyEquivalent];
    unichar c = [key length] == 1 ? [key characterAtIndex:0] : 0;
    return ([item keyEquivalentModifierMask] & NSShiftKeyMask) != 0 && c > ' ' && c < 0x7f &&
           ![[NSCharacterSet letterCharacterSet] characterIsMember:c] &&
           ([key isEqualToString:pressed] || [key isEqualToString:unshifted]);
  });
}

/* The menu bar.  The toolkit takes a key as an item's only with exactly the
 * item's modifiers, so with Option held the key of a Go place matched
 * nothing; such a key is the item's too, and the command it sends finds
 * Option in the key press, as it finds it on the keyboard when the item is
 * chosen with the pointer (S-PLAT-403): one decision for both.  A key that
 * is an item's with Option among its own modifiers still wins. */
@interface GWMainMenu : NSMenu
@end

@implementation GWMainMenu

- (BOOL)performKeyEquivalent:(NSEvent *)event
{
  NSString *key = [event charactersIgnoringModifiers];
  if ([event type] != NSKeyDown || [key length] == 0) {
    return [super performKeyEquivalent:event];
  }
  NSUInteger relevant = NSCommandKeyMask | NSShiftKeyMask | NSAlternateKeyMask | NSControlKeyMask;
  /* A Shift symbol key is that item's with exactly its modifiers and
   * nothing else's: the toolkit, which ignores Shift on it, would take it
   * without Shift too. */
  NSMenuItem *item = ShiftSymbolItem(self, event);
  if (item != nil) {
    return ([event modifierFlags] & relevant) == ([item keyEquivalentModifierMask] & relevant) &&
           [self performItem:item];
  }
  if ([super performKeyEquivalent:event]) {
    return YES;
  }
  if (([event modifierFlags] & NSAlternateKeyMask) == 0) {
    return NO;
  }
  item = OptionItem(self, key, [event modifierFlags]);
  return item != nil && [self performItem:item];
}

- (BOOL)performItem:(NSMenuItem *)item
{
  NSMenu *menu = [item menu];
  [menu update];
  if (![item isEnabled]) {
    return NO;
  }
  [menu performActionForItemAtIndex:[menu indexOfItem:item]];
  return YES;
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
    { @"Workspace", GWLocalizedNoop(@"About Workspace", @"menu item"), @"", 0,
      "showAboutPanel:", 0 },
    { @"Workspace", @"-", @"", 0, NULL, 0 },
    { @"Workspace", GWLocalizedNoop(@"Preferences...", @"menu item"), @",", cmd,
      "showPreferences:", 0 },
    { @"Workspace", @"-", @"", 0, NULL, 0 },
    { @"Workspace", GWLocalizedNoop(@"Empty Trash...", @"menu item"), backspace, cmd | shift,
      "emptyTrash:", 0 },
    { @"Workspace", @"-", @"", 0, NULL, 0 },
    /* The toolkit fills it with the services other applications offer. */
    { @"Workspace", GWLocalizedNoop(@"Services", @"menu item"), @"", 0, NULL, 0 },
    { @"Workspace", @"-", @"", 0, NULL, 0 },
    { @"Workspace", GWLocalizedNoop(@"Hide Workspace", @"menu item"), @"h", cmd, "hide:", 0 },
    { @"Workspace", GWLocalizedNoop(@"Hide Others", @"menu item"), @"h", cmd | option,
      "hideOtherApplications:", 0 },
    { @"Workspace", GWLocalizedNoop(@"Show All", @"menu item"), @"", 0,
      "unhideAllApplications:", 0 },
    { @"File", GWLocalizedNoop(@"New Workspace Window", @"menu item"), @"n", cmd,
      "newViewerWindow:", 0 },
    { @"File", GWLocalizedNoop(@"New Folder", @"menu item"), @"N", cmd | shift, "newFolder:", 0 },
    { @"File", @"-", @"", 0, NULL, 0 },
    { @"File", GWLocalizedNoop(@"Open", @"menu item"), @"o", cmd, "openSelection:", 0 },
    /* The applications are filled in each time the submenu opens (S-PREF-401). */
    { @"File > Open With", GWLocalizedNoop(@"Other...", @"menu item"), @"", 0,
      "openWithOther:", 0 },
    { @"File", GWLocalizedNoop(@"Open as Folder", @"menu item"), @"o", cmd | NSControlKeyMask,
      "openAsFolder:", 0 },
    { @"File", GWLocalizedNoop(@"Open in Terminal", @"menu item"), @"T", cmd | shift,
      "openInTerminal:", 0 },
    { @"File", GWLocalizedNoop(@"Print", @"menu item"), @"p", cmd, "printFiles:", 0 },
    { @"File", GWLocalizedNoop(@"Close Window", @"menu item"), @"w", cmd, "closeViewerWindow:", 0 },
    { @"File", @"-", @"", 0, NULL, 0 },
    { @"File", GWLocalizedNoop(@"Get Info", @"menu item"), @"i", cmd, "getInfo:", 0 },
    { @"File", GWLocalizedNoop(@"Get Summary Info", @"menu item"), @"i", cmd | NSControlKeyMask,
      "getSummaryInfo:", 0 },
    { @"File", @"-", @"", 0, NULL, 0 },
    { @"File", GWLocalizedNoop(@"Compress", @"menu item"), @"", 0, "compress:", 0 },
    /* Enabled for archives only (S-OPS-702, S-OPS-707). */
    { @"File", GWLocalizedNoop(@"Extract", @"menu item"), @"", 0, "extract:", 0 },
    { @"File", GWLocalizedNoop(@"Mount", @"menu item"), @"", 0, "mountArchive:", 0 },
    { @"File", GWLocalizedNoop(@"Duplicate", @"menu item"), @"d", cmd, "duplicate:", 0 },
    { @"File", GWLocalizedNoop(@"Make Alias", @"menu item"), @"l", cmd, "makeAlias:", 0 },
    { @"File", GWLocalizedNoop(@"Show Original", @"menu item"), @"r", cmd, "showOriginal:", 0 },
    { @"File", GWLocalizedNoop(@"Look Inside", @"menu item"), @"y", cmd, "lookInside:", 0 },
    /* A container the extensions and the toolkit may fill. */
    { @"File", GWLocalizedNoop(@"Share", @"menu item"), @"", 0, NULL, 0 },
    { @"File", @"-", @"", 0, NULL, 0 },
    { @"File", GWLocalizedNoop(@"Move to Trash", @"menu item"), backspace, cmd, "moveToTrash:", 0 },
    /* Command-Option-Delete is not in the old menu but is the key
     * of S-OPS-405. */
    { @"File", GWLocalizedNoop(@"Delete Immediately...", @"menu item"), backspace, cmd | option,
      "deleteImmediately:", 0 },
    { @"File", @"-", @"", 0, NULL, 0 },
    { @"File", GWLocalizedNoop(@"Find", @"menu item"), @"f", cmd, "find:", 0 },
    { @"File > Label", GWLocalizedNoop(@"None", @"menu item"), @"", 0, "setLabel:", GWLabelNone },
    { @"File > Label", GWLocalizedNoop(@"Red", @"menu item"), @"", 0, "setLabel:", GWLabelRed },
    { @"File > Label", GWLocalizedNoop(@"Orange", @"menu item"), @"", 0,
      "setLabel:", GWLabelOrange },
    { @"File > Label", GWLocalizedNoop(@"Yellow", @"menu item"), @"", 0,
      "setLabel:", GWLabelYellow },
    { @"File > Label", GWLocalizedNoop(@"Green", @"menu item"), @"", 0, "setLabel:", GWLabelGreen },
    { @"File > Label", GWLocalizedNoop(@"Blue", @"menu item"), @"", 0, "setLabel:", GWLabelBlue },
    { @"File > Label", GWLocalizedNoop(@"Purple", @"menu item"), @"", 0,
      "setLabel:", GWLabelPurple },
    { @"File > Label", GWLocalizedNoop(@"Gray", @"menu item"), @"", 0, "setLabel:", GWLabelGray },
    /* The disk commands have no counterpart in the old menu. */
    { @"File", @"-", @"", 0, NULL, 0 },
    { @"File", GWLocalizedNoop(@"Eject", @"menu item"), @"e", cmd, "eject:", 0 },
    { @"File", GWLocalizedNoop(@"Write Image to Disk...", @"menu item"), @"", 0,
      "writeImageToDisk:", 0 },
    { @"Edit", GWLocalizedNoop(@"Undo", @"menu item"), @"z", cmd, "undoFileOperation:", 0 },
    { @"Edit", GWLocalizedNoop(@"Redo", @"menu item"), @"Z", cmd | shift, "redoFileOperation:", 0 },
    { @"Edit", @"-", @"", 0, NULL, 0 },
    { @"Edit", GWLocalizedNoop(@"Cut", @"menu item"), @"x", cmd, "cut:", 0 },
    { @"Edit", GWLocalizedNoop(@"Copy", @"menu item"), @"c", cmd, "copy:", 0 },
    { @"Edit", GWLocalizedNoop(@"Paste", @"menu item"), @"v", cmd, "paste:", 0 },
    { @"Edit", GWLocalizedNoop(@"Select All", @"menu item"), @"a", cmd, "selectAll:", 0 },
    { @"View", GWLocalizedNoop(@"as Icons", @"menu item"), @"1", cmd, "viewAsIcons:", 0 },
    { @"View", GWLocalizedNoop(@"as List", @"menu item"), @"2", cmd, "viewAsList:", 0 },
    { @"View", GWLocalizedNoop(@"as Columns", @"menu item"), @"3", cmd, "viewAsColumns:", 0 },
    { @"View", GWLocalizedNoop(@"as Item Flow", @"menu item"), @"4", cmd, "viewAsFlow:", 0 },
    { @"View", @"-", @"", 0, NULL, 0 },
    { @"View", GWLocalizedNoop(@"Show Preview", @"menu item"), @"", 0, "togglePreview:", 0 },
    { @"View", @"-", @"", 0, NULL, 0 },
    { @"View > View Behavior", GWLocalizedNoop(@"Browsing", @"menu item"), @"b", cmd,
      "makeBrowsing:", 0 },
    { @"View > View Behavior", GWLocalizedNoop(@"Spatial", @"menu item"), @"s", cmd,
      "makeSpatial:", 0 },
    { @"View > View Behavior", @"-", @"", 0, NULL, 0 },
    { @"View > View Behavior", GWLocalizedNoop(@"Set Browsing as Default", @"menu item"), @"", 0,
      "setBrowsingAsDefault:", 0 },
    { @"View > View Behavior", GWLocalizedNoop(@"Set Spatial as Default", @"menu item"), @"", 0,
      "setSpatialAsDefault:", 0 },
    { @"View", @"-", @"", 0, NULL, 0 },
    /* Has no effect in the old application either. */
    { @"View > Show", GWLocalizedNoop(@"Role", @"menu item"), @"", 0, "showRole:", 0 },
    { @"View", @"-", @"", 0, NULL, 0 },
    { @"View > Sort By", GWLocalizedNoop(@"None", @"menu item"), @"", 0,
      "sortBy:", GWCommandTagNone },
    { @"View > Sort By", GWLocalizedNoop(@"Name", @"menu item"), @"", 0, "sortBy:", GWSortByName },
    { @"View > Sort By", GWLocalizedNoop(@"Kind", @"menu item"), @"", 0, "sortBy:", GWSortByKind },
    { @"View > Sort By", GWLocalizedNoop(@"Date Modified", @"menu item"), @"", 0,
      "sortBy:", GWSortByDateModified },
    { @"View > Sort By", GWLocalizedNoop(@"Date Created", @"menu item"), @"", 0,
      "sortBy:", GWSortByDateCreated },
    { @"View > Sort By", GWLocalizedNoop(@"Size", @"menu item"), @"", 0, "sortBy:", GWSortBySize },
    { @"View > Sort By", GWLocalizedNoop(@"Label", @"menu item"), @"", 0,
      "sortBy:", GWSortByLabel },
    { @"View", @"-", @"", 0, NULL, 0 },
    { @"View", GWLocalizedNoop(@"Clean Up", @"menu item"), @"", 0, "cleanUp:", 0 },
    { @"View > Clean Up By", GWLocalizedNoop(@"Name", @"menu item"), @"", 0,
      "cleanUpBy:", GWSortByName },
    { @"View > Clean Up By", GWLocalizedNoop(@"Kind", @"menu item"), @"", 0,
      "cleanUpBy:", GWSortByKind },
    { @"View > Clean Up By", GWLocalizedNoop(@"Date Modified", @"menu item"), @"", 0,
      "cleanUpBy:", GWSortByDateModified },
    { @"View > Clean Up By", GWLocalizedNoop(@"Date Created", @"menu item"), @"", 0,
      "cleanUpBy:", GWSortByDateCreated },
    { @"View > Clean Up By", GWLocalizedNoop(@"Size", @"menu item"), @"", 0,
      "cleanUpBy:", GWSortBySize },
    { @"View > Clean Up By", GWLocalizedNoop(@"Label", @"menu item"), @"", 0,
      "cleanUpBy:", GWSortByLabel },
    /* Folder windows only; the desktop never answers it (S-VIEW-050). */
    { @"View", GWLocalizedNoop(@"Arrange Logically", @"menu item"), @"", 0,
      "arrangeLogically:", 0 },
    { @"View", @"-", @"", 0, NULL, 0 },
    { @"View", GWLocalizedNoop(@"Show Sidebar", @"menu item"), @"", 0, "toggleSidebar:", 0 },
    { @"View", GWLocalizedNoop(@"Show Path Bar", @"menu item"), @"", 0, "togglePathBar:", 0 },
    { @"View", GWLocalizedNoop(@"Show Status Bar", @"menu item"), @"", 0, "toggleStatusBar:", 0 },
    /* Not in the old menu, whose key only said "not implemented"; the title
     * names what a choice does (S-CORE-011). */
    { @"View", GWLocalizedNoop(@"Show Hidden Files", @"menu item"), @".", cmd | shift,
      "toggleHiddenFiles:", 0 },
    { @"View", @"-", @"", 0, NULL, 0 },
    { @"View", GWLocalizedNoop(@"Hide Toolbar", @"menu item"), @"t", cmd | option,
      "toggleToolbar:", 0 },
    /* Dimmed while the front window has no toolbar to customize. */
    { @"View", GWLocalizedNoop(@"Customize Toolbar...", @"menu item"), @"", 0,
      "customizeToolbar:", 0 },
    { @"View", @"-", @"", 0, NULL, 0 },
    { @"View", GWLocalizedNoop(@"Show View Options", @"menu item"), @"j", cmd,
      "showViewOptions:", 0 },
    { @"View", @"-", @"", 0, NULL, 0 },
    { @"View", GWLocalizedNoop(@"Enter Full Screen", @"menu item"), @"f", cmd | NSControlKeyMask,
      "toggleViewerFullScreen:", 0 },
    { @"Go", GWLocalizedNoop(@"Back", @"menu item"), @"[", cmd, "goBack:", 0 },
    { @"Go", GWLocalizedNoop(@"Forward", @"menu item"), @"]", cmd, "goForward:", 0 },
    { @"Go", @"-", @"", 0, NULL, 0 },
    /* Command-Up is not in the old menu but is the usual key for it. */
    { @"Go", GWLocalizedNoop(@"Enclosing Folder", @"menu item"), up, cmd,
      "goToEnclosingFolder:", 0 },
    { @"Go", @"-", @"", 0, NULL, 0 },
    { @"Go", GWLocalizedNoop(@"Recents", @"menu item"), @"F", cmd | shift, "goToRecents:", 0 },
    { @"Go", GWLocalizedNoop(@"Documents", @"menu item"), @"O", cmd | shift, "goToDocuments:", 0 },
    { @"Go", GWLocalizedNoop(@"Desktop", @"menu item"), @"D", cmd | shift, "goToDesktop:", 0 },
    { @"Go", GWLocalizedNoop(@"Downloads", @"menu item"), @"L", cmd | shift, "goToDownloads:", 0 },
    { @"Go", GWLocalizedNoop(@"Music", @"menu item"), @"M", cmd | shift, "goToMusic:", 0 },
    { @"Go", GWLocalizedNoop(@"Pictures", @"menu item"), @"P", cmd | shift, "goToPictures:", 0 },
    { @"Go", GWLocalizedNoop(@"Videos", @"menu item"), @"V", cmd | shift, "goToVideos:", 0 },
    { @"Go", GWLocalizedNoop(@"Home", @"menu item"), @"H", cmd | shift, "goToHome:", 0 },
    { @"Go", GWLocalizedNoop(@"Computer", @"menu item"), @"C", cmd | shift, "goToComputer:", 0 },
    /* Dimmed in the old application too: nothing answers it. */
    { @"Go", GWLocalizedNoop(@"Transfer", @"menu item"), @"", 0, "transfer:", 0 },
    { @"Go", GWLocalizedNoop(@"Network", @"menu item"), @"K", cmd | shift, "goToNetwork:", 0 },
    { @"Go", GWLocalizedNoop(@"Applications", @"menu item"), @"A", cmd | shift,
      "goToApplications:", 0 },
    { @"Go", GWLocalizedNoop(@"Utilities", @"menu item"), @"U", cmd | shift, "goToUtilities:", 0 },
    { @"Go", @"-", @"", 0, NULL, 0 },
    /* The folders themselves are filled in each time the submenu opens. */
    { @"Go > Recent Folders", GWLocalizedNoop(@"Clear Menu", @"menu item"), @"", 0,
      "clearRecentFolders:", 0 },
    { @"Go", GWLocalizedNoop(@"Go to Folder...", @"menu item"), @"G", cmd | shift,
      "goToFolder:", 0 },
    { @"Go", GWLocalizedNoop(@"Connect to Server...", @"menu item"), @"k", cmd,
      "connectToServer:", 0 },
    /* (T-039) Tools and Help, in the order of the menu bar (S-DESK-047). */
    { @"Tools", GWLocalizedNoop(@"Run...", @"menu item"), @"R", cmd | shift, "runCommand:", 0 },
    { @"Window", GWLocalizedNoop(@"Minimize", @"menu item"), @"m", cmd, "performMiniaturize:", 0 },
    { @"Window", GWLocalizedNoop(@"Zoom", @"menu item"), @"", 0, "performZoom:", 0 },
    { @"Window", @"-", @"", 0, NULL, 0 },
    { @"Window", GWLocalizedNoop(@"Cycle Through Windows", @"menu item"), @"`", cmd,
      "cycleWindows:", 0 },
    { @"Window", @"-", @"", 0, NULL, 0 },
    { @"Window", GWLocalizedNoop(@"Bring All to Front", @"menu item"), @"", 0,
      "arrangeInFront:", 0 },
    { @"Help", GWLocalizedNoop(@"Workspace Help", @"menu item"), @"", 0, "showWorkspaceHelp:", 0 },
    { @"Help", GWLocalizedNoop(@"Gershwin Help", @"menu item"), @"", 0,
      "openHelpLink:", GWHelpLinkGershwin },
    { @"Help", @"-", @"", 0, NULL, 0 },
    { @"Help", GWLocalizedNoop(@"Feedback", @"menu item"), @"", 0,
      "openHelpLink:", GWHelpLinkFeedback },
    { @"Help", GWLocalizedNoop(@"Legal & Regulatory", @"menu item"), @"", 0,
      "openHelpLink:", GWHelpLinkLegal },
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
  NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title ?: GWLocalizedKey(command.title)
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
  for (NSString *english in [path componentsSeparatedByString:@" > "]) {
    NSString *title = GWLocalizedKey(english);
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
  NSMenu *main = [[GWMainMenu alloc] initWithTitle:@"Main Menu"];
  for (GWCommand *command in [self commands]) {
    NSMenuItem *item = [self makeItem:command title:nil];
    [[self menuAtPath:command.menuPath in:main] addItem:item];
    /* An item with no action and no children of its own is a container
     * the toolkit or an extension fills (Services, Share); without a
     * submenu it would show no arrow and stay dimmed. */
    if (command.action == NULL && ![command.title isEqualToString:@"-"]) {
      [item setSubmenu:[[NSMenu alloc] initWithTitle:[item title]]];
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
    found = ItemNamed(menu, title);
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
    NSString *english = EnglishTitle([item title]);
    NSString *path =
        [menuPath length] > 0 ? [NSString stringWithFormat:@"%@ > %@", menuPath, english] : english;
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
    return GWLocalized(@"Compress", @"menu item");
  }
  if (count == 1) {
    return [NSString stringWithFormat:GWLocalized(@"Compress %C%@%C", @"menu item for one item"),
                                      (unichar)0x201C, name, (unichar)0x201D];
  }
  return [NSString stringWithFormat:GWLocalized(@"Compress %lu Items", @"menu item for items"),
                                    (unsigned long)count];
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
    item = [[NSMenuItem alloc] initWithTitle:title ?: GWLocalizedKey(name)
                                      action:NULL
                               keyEquivalent:@""];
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
