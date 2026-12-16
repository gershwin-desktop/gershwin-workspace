/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* WorkspaceMenus.m - the main menu as Workspace builds it, and the
 * submenus built on demand. */

#import <AppKit/AppKit.h>
#import "Workspace.h"
#import "FSNodeRep.h"
#import "FSNFunctions.h"
#import "GWViewerChrome.h"
#import "GWViewersManager.h"
#import "GWViewerBase.h"
#import "GWMenuCommands.h"

/* GNUstep validates and lays out a whole menu again on every change to one
 * of its items unless the menu's change messages are off, so the menus are
 * built with them off and validated once when they are complete. */
static NSMenu *GWNewMenuBeingBuilt(void)
{
  NSMenu *menu = AUTORELEASE ([NSMenu new]);

  [menu setMenuChangedMessagesEnabled: NO];
  return menu;
}

/* Turns the change messages of menu and its submenus back on. */
static void GWEndMenuBuilding(NSMenu *menu)
{
  NSEnumerator *e = [[menu itemArray] objectEnumerator];
  NSMenuItem *item;

  while ((item = [e nextObject]) != nil)
    {
      if ([item hasSubmenu])
        {
          GWEndMenuBuilding ([item submenu]);
        }
    }
  [menu setMenuChangedMessagesEnabled: YES];
}

@implementation Workspace (Menus)

- (void)createMenu
{
  NSMenu *mainMenu = RETAIN (GWNewMenuBeingBuilt ());
  NSMenu *menu;
  NSMenu *subMenu;
  NSMenu *windows, *services;  
  id<NSMenuItem> menuItem;
  
  // Workspace menu (main application menu)
  menuItem = [mainMenu addItemWithTitle:_(@"About Workspace") action:@selector(showInfo:) keyEquivalent:@""];
  [menuItem setTarget:self];
  
  [mainMenu addItem:[NSMenuItem separatorItem]];
  
  menuItem = [mainMenu addItemWithTitle:_(@"Preferences...") action:@selector(showPreferences:) keyEquivalent:@","];
  [menuItem setTarget:self];
  
  [mainMenu addItem:[NSMenuItem separatorItem]];
  
  menuItem = [mainMenu addItemWithTitle:_(@"Empty Trash...") action:@selector(emptyTrash:) keyEquivalent:@"\x7f"];
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
  [menuItem setTarget:self];
  
  [mainMenu addItem:[NSMenuItem separatorItem]];
  
  // Services submenu
  menuItem = [mainMenu addItemWithTitle:_(@"Services") action:NULL keyEquivalent:@""];
  services = GWNewMenuBeingBuilt ();
  [mainMenu setSubmenu: services forItem: menuItem];
  
  [mainMenu addItem:[NSMenuItem separatorItem]];
  
  [mainMenu addItemWithTitle:_(@"Hide Workspace") action:@selector(hide:) keyEquivalent:@"h"];
  [mainMenu addItemWithTitle:_(@"Hide Others") action:@selector(hideOtherApplications:) keyEquivalent:@"h"];
  [[mainMenu itemWithTitle:_(@"Hide Others")] setKeyEquivalentModifierMask:NSCommandKeyMask | NSAlternateKeyMask];
  [mainMenu addItemWithTitle:_(@"Show All") action:@selector(unhideAllApplications:) keyEquivalent:@""];
  
  [mainMenu addItem:[NSMenuItem separatorItem]];
  
  // File menu
  menuItem = [mainMenu addItemWithTitle:_(@"File") action:NULL keyEquivalent:@""];
  menu = GWNewMenuBeingBuilt ();
  [mainMenu setSubmenu: menu forItem: menuItem];
  
  menuItem = [menu addItemWithTitle:_(@"New Workspace Window") action:@selector(showViewer:) keyEquivalent:@"n"];
  [menuItem setTarget:self];
  
  [menu addItemWithTitle:_(@"New Folder") action:@selector(newFolder:) keyEquivalent:@"N"];
  [[menu itemWithTitle:_(@"New Folder")] setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
  [[menu itemWithTitle:_(@"New Folder")] setTarget:self];
  
  // menuItem = [menu addItemWithTitle:_(@"New File") action:@selector(newFile:) keyEquivalent:@""];
  // [menuItem setTarget:self];
  
  [menu addItem:[NSMenuItem separatorItem]];
  
  menuItem = [menu addItemWithTitle:_(@"Open") action:@selector(openSelection:) keyEquivalent:@"o"];
  [menuItem setTarget:self];
  
  // Open With submenu
  menuItem = [menu addItemWithTitle:_(@"Open With") action:NULL keyEquivalent:@""];
  subMenu = GWNewMenuBeingBuilt ();
  [menu setSubmenu: subMenu forItem: menuItem];
  ASSIGN (openWithMenu, subMenu);
  /* Cmd-Shift-O belongs to Go > Documents, as in Finder. Open as Folder has
   * no Finder counterpart, so it takes Cmd-Ctrl-O, which nothing else in
   * the menu bar uses. */
  [[menu addItemWithTitle:_(@"Open as Folder") action:@selector(openSelectionAsFolder:) keyEquivalent:@"o"]
      setKeyEquivalentModifierMask:NSCommandKeyMask | NSControlKeyMask];

  /* Shift-Cmd-T is unused: Cmd-T is Hide Toolbar and the Go menu has no T. */
  menuItem = [menu addItemWithTitle:_(@"Open in Terminal") action:@selector(openInTerminal:) keyEquivalent:@"T"];
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
  [menuItem setTarget:self];


  menuItem = [menu addItemWithTitle:_(@"Print") action:@selector(print:) keyEquivalent:@"p"];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Close Window") action:@selector(performClose:) keyEquivalent:@"w"];
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask];
  [menuItem setTarget:self];
  
  [menu addItem:[NSMenuItem separatorItem]];
  
  menuItem = [menu addItemWithTitle:_(@"Get Info") action:@selector(showAttributesInspector:) keyEquivalent:@"i"];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Get Summary Info") action:@selector(showSummaryInfo:) keyEquivalent:@"i"];
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask | NSControlKeyMask];
  [menuItem setTarget:self];
  
  [menu addItem:[NSMenuItem separatorItem]];
  
  menuItem = [menu addItemWithTitle:_(@"Compress") action:@selector(compressFiles:) keyEquivalent:@""];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Duplicate") action:@selector(duplicateFiles:) keyEquivalent:@"d"];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Make Alias") action:@selector(makeAliasFiles:) keyEquivalent:@"l"];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Show Original") action:@selector(showOriginal:) keyEquivalent:@"r"];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Look Inside") action:@selector(lookInside:) keyEquivalent:@"y"];
  [menuItem setTarget:self];
  
  // Share submenu
  menuItem = [menu addItemWithTitle:_(@"Share") action:NULL keyEquivalent:@""];
  subMenu = GWNewMenuBeingBuilt ();
  [menu setSubmenu: subMenu forItem: menuItem];
  
  [menu addItem:[NSMenuItem separatorItem]];
  
  menuItem = [menu addItemWithTitle:_(@"Move to Trash") action:@selector(recycleFiles:) keyEquivalent:@""];
  trashMenuItem = menuItem;
  [menuItem setKeyEquivalent:@"\x7f"]; // Backspace
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Delete Immediately...") action:@selector(deleteFiles:) keyEquivalent:@""];
  [menuItem setTarget:self];
  
  [menu addItem:[NSMenuItem separatorItem]];
  
  menuItem = [menu addItemWithTitle:_(@"Find") action:@selector(find:) keyEquivalent:@"f"];
  [menuItem setTarget:self];
  // Label submenu
  menuItem = [menu addItemWithTitle:_(@"Label") action:NULL keyEquivalent:@""];
  subMenu = [self labelColorSubmenuForWindow: nil];
  [menu setSubmenu: subMenu forItem: menuItem];

  // Edit menu
  menuItem = [mainMenu addItemWithTitle:_(@"Edit") action:NULL keyEquivalent:@""];
  menu = GWNewMenuBeingBuilt ();
  [mainMenu setSubmenu: menu forItem: menuItem];
  
  [menu addItemWithTitle:_(@"Undo") action:@selector(undo:) keyEquivalent:@"z"];
  [[menu itemWithTitle:_(@"Undo")] setTarget:self];
  [menu addItemWithTitle:_(@"Redo") action:@selector(redo:) keyEquivalent:@"Z"];
  [[menu itemWithTitle:_(@"Redo")] setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
  [[menu itemWithTitle:_(@"Redo")] setTarget:self];
  
  [menu addItem:[NSMenuItem separatorItem]];
  
  menuItem = [menu addItemWithTitle:_(@"Cut") action:@selector(cut:) keyEquivalent:@"x"];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Copy") action:@selector(copy:) keyEquivalent:@"c"];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Paste") action:@selector(paste:) keyEquivalent:@"v"];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Select All") action:@selector(selectAllInViewer:) keyEquivalent:@"a"];
  [menuItem setTarget:self];
  
  // View menu
  menuItem = [mainMenu addItemWithTitle:_(@"View") action:NULL keyEquivalent:@""];
  menu = GWNewMenuBeingBuilt ();
  [mainMenu setSubmenu: menu forItem: menuItem];
  
  menuItem = [[NSMenuItem alloc] initWithTitle:_(@"as Icons") action:@selector(setViewerType:) keyEquivalent:@"1"];
  [menuItem setTarget:self];
  [menuItem setTag:GWViewTypeIcon];
  [menuItem autorelease];
  [menu addItem:menuItem];
  
  menuItem = [[NSMenuItem alloc] initWithTitle:_(@"as List") action:@selector(setViewerType:) keyEquivalent:@"2"];
  [menuItem setTarget:self];
  [menuItem setTag:GWViewTypeList];
  [menuItem autorelease];
  [menu addItem:menuItem];

  menuItem = [[NSMenuItem alloc] initWithTitle:_(@"as Columns") action:@selector(setViewerType:) keyEquivalent:@"3"];
  [menuItem setTarget:self];
  [menuItem setTag:GWViewTypeBrowser];
  [menuItem autorelease];
  [menu addItem:menuItem];

#if HAVE_ITEMFLOW
  menuItem = [[NSMenuItem alloc] initWithTitle:_(@"as Item Flow") action:@selector(setViewerType:) keyEquivalent:@"4"];
  [menuItem setTarget:self];
  [menuItem setTag:GWViewTypeItemFlow];
  [menuItem autorelease];
  [menu addItem:menuItem];
#endif
  
  
  [menu addItem:[NSMenuItem separatorItem]];

  /* Toggle the rightmost pane that previews the selection in every view
   * type.  Ctrl-Cmd-I belongs to Get Summary Info. */
  menuItem = [menu addItemWithTitle:_(@"Show Preview") action:@selector(toggleInspector:) keyEquivalent:@""];
  [menuItem setTarget:self];
  
  [menu addItem:[NSMenuItem separatorItem]];
  
  menuItem = [menu addItemWithTitle:_(@"View Behavior") action:NULL keyEquivalent:@""];
  subMenu = GWNewMenuBeingBuilt ();
  [menu setSubmenu: subMenu forItem: menuItem];
  
  menuItem = [[NSMenuItem alloc] initWithTitle:_(@"Browsing") action:@selector(setViewerBehaviour:) keyEquivalent:@"b"];
  [menuItem setTarget:self];
  [menuItem setTag:BROWSING];   /* read by -setViewerBehaviour: (locale-safe) */
  [subMenu addItem:menuItem];
  [menuItem release];

  menuItem = [[NSMenuItem alloc] initWithTitle:_(@"Spatial") action:@selector(setViewerBehaviour:) keyEquivalent:@"s"];
  [menuItem setTarget:self];
  [menuItem setTag:SPATIAL];
  [subMenu addItem:menuItem];
  [menuItem release];
  
  [subMenu addItem:[NSMenuItem separatorItem]];
  
  menuItem = [[NSMenuItem alloc] initWithTitle:_(@"Set Browsing as Default") action:@selector(setDefaultBrowsingBehaviour:) keyEquivalent:@""];
  [menuItem setTarget:self];
  [subMenu addItem:menuItem];
  [menuItem release];
  
  menuItem = [[NSMenuItem alloc] initWithTitle:_(@"Set Spatial as Default") action:@selector(setDefaultSpatialBehaviour:) keyEquivalent:@""];
  [menuItem setTarget:self];
  [subMenu addItem:menuItem];
  [menuItem release];
  
  [menu addItem:[NSMenuItem separatorItem]];
  
  // Sort By submenu
  menuItem = [menu addItemWithTitle:_(@"Sort By") action:NULL keyEquivalent:@""];
  subMenu = GWNewMenuBeingBuilt ();
  [menu setSubmenu: subMenu forItem: menuItem];
  menuItem = [subMenu addItemWithTitle:_(@"Name") action:@selector(sortBy:) keyEquivalent:@""];
  [menuItem setTarget:self];
  [menuItem setTag:FSNInfoNameType];
  menuItem = [subMenu addItemWithTitle:_(@"Kind") action:@selector(sortBy:) keyEquivalent:@""];
  [menuItem setTarget:self];
  [menuItem setTag:FSNInfoKindType];
  menuItem = [subMenu addItemWithTitle:_(@"Date Modified")
                                action:@selector(sortBy:)
                         keyEquivalent:@""];
  [menuItem setTarget:self];
  [menuItem setTag:FSNInfoDateType];
  menuItem = [subMenu addItemWithTitle:_(@"Size") action:@selector(sortBy:) keyEquivalent:@""];
  [menuItem setTarget:self];
  [menuItem setTag:FSNInfoSizeType];

  [menu addItem:[NSMenuItem separatorItem]];
  
  menuItem = [menu addItemWithTitle:_(@"Clean Up") action:@selector(cleanUp:) keyEquivalent:@""];
  [menuItem setTarget:self];

  menuItem = [menu addItemWithTitle:_(@"Clean Up By") action:NULL keyEquivalent:@""];
  [menu setSubmenu: [self cleanUpBySubmenuForWindow: nil] forItem: menuItem];

  menuItem = [menu addItemWithTitle:_(@"Arrange Logically") action:@selector(alignLogically:) keyEquivalent:@""];
  [menuItem setTarget:self];
  
  [menu addItem:[NSMenuItem separatorItem]];
  
  menuItem = [menu addItemWithTitle:_(@"Show Sidebar") action:@selector(toggleSidebar:) keyEquivalent:@""];
  [menuItem setTarget:self];
  [menuItem setState: NSOnState];
  menuItem = [menu addItemWithTitle:_(@"Show Path Bar") action:@selector(togglePathBar:) keyEquivalent:@""];
  [menuItem setTarget:self];
  [menuItem setState: [GWViewerChrome showsPathBar] ? NSOnState : NSOffState];
  menuItem = [menu addItemWithTitle:_(@"Show Status Bar") action:@selector(toggleStatusBar:) keyEquivalent:@""];
  [menuItem setTarget:self];
  [menuItem setState: [GWViewerChrome showsStatusBar] ? NSOnState : NSOffState];
  
  [menu addItem:[NSMenuItem separatorItem]];
  
  menuItem = [menu addItemWithTitle:_(@"Hide Toolbar") action:@selector(toggleToolbarShown:) keyEquivalent:@"t"];
  [menuItem setKeyEquivalentModifierMask: NSCommandKeyMask | NSAlternateKeyMask];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Customize Toolbar...") action:@selector(runToolbarCustomizationPalette:) keyEquivalent:@""];
  [menuItem setTarget:self];
  
  [menu addItem:[NSMenuItem separatorItem]];
  
  menuItem = [menu addItemWithTitle:_(@"Show View Options") action:@selector(showViewOptions:) keyEquivalent:@"j"];
  [menuItem setTarget:self];
  
  [menu addItem:[NSMenuItem separatorItem]];
  
  menuItem = [menu addItemWithTitle:_(@"Enter Full Screen") action:@selector(toggleFullScreen:) keyEquivalent:@"f"];
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask | NSControlKeyMask];
  [menuItem setTarget:self];

  // Go menu
  menuItem = [mainMenu addItemWithTitle:_(@"Go") action:NULL keyEquivalent:@""];
  menu = GWNewMenuBeingBuilt ();
  /* Rewind is added while the menu opens, for folders that have snapshots. */
  goMenu = menu;
  [goMenu setDelegate: self];
  [mainMenu setSubmenu: menu forItem: menuItem];
  
  menuItem = [menu addItemWithTitle:_(@"Back") action:@selector(goBackwardInHistory:) keyEquivalent:@"["];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Forward") action:@selector(goForwardInHistory:) keyEquivalent:@"]"];
  [menuItem setTarget:self];
  
  [menu addItem:[NSMenuItem separatorItem]];
  
  menuItem = [menu addItemWithTitle:_(@"Enclosing Folder") action:@selector(openParentFolder:) keyEquivalent:@""];
  [menuItem setTarget:self];
  [menuItem setKeyEquivalent:@""];
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask];
  
  [menu addItem:[NSMenuItem separatorItem]];
  
  menuItem = [menu addItemWithTitle:_(@"Recents") action:@selector(showHistory:) keyEquivalent:@"F"];
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Documents") action:@selector(goToDocuments:) keyEquivalent:@"O"];
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Desktop") action:@selector(goToDesktop:) keyEquivalent:@"D"];
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Downloads") action:@selector(goToDownloads:) keyEquivalent:@"L"];
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Music") action:@selector(goToMusic:) keyEquivalent:@"M"];
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Pictures") action:@selector(goToPictures:) keyEquivalent:@"P"];
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Videos") action:@selector(goToVideos:) keyEquivalent:@"V"];
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Home") action:@selector(goToHome:) keyEquivalent:@"H"];
  [menuItem setTarget:self];
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
  menuItem = [menu addItemWithTitle:_(@"Computer") action:@selector(goToComputer:) keyEquivalent:@"C"];
  [menuItem setTarget:self];
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
  menuItem = [menu addItemWithTitle:_(@"Transfer") action:NULL keyEquivalent:@""];
  [menuItem setEnabled:NO];
  menuItem = [menu addItemWithTitle:_(@"Network") action:@selector(goToNetwork:) keyEquivalent:@"K"];
  [menuItem setTarget:self];
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
  // menuItem = [menu addItemWithTitle:_(@"Cloud Drive") action:NULL keyEquivalent:@""];
  // [menuItem setEnabled:NO];
  menuItem = [menu addItemWithTitle:_(@"Applications") action:@selector(goToApplications:) keyEquivalent:@"A"];
  [menuItem setTarget:self];
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
  menuItem = [menu addItemWithTitle:_(@"Utilities") action:@selector(goToUtilities:) keyEquivalent:@"U"];
  [menuItem setTarget:self];
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
  
  [menu addItem:[NSMenuItem separatorItem]];
  
  menuItem = [menu addItemWithTitle:_(@"Recent Folders") action:NULL keyEquivalent:@""];
  recentFoldersMenu = GWNewMenuBeingBuilt ();
  [recentFoldersMenu setDelegate: self];
  [menu setSubmenu: recentFoldersMenu forItem: menuItem];

  menuItem = [menu addItemWithTitle:_(@"Go to Folder...") action:@selector(goToFolder:) keyEquivalent:@"G"];
  [menuItem setTarget:self];
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask | NSShiftKeyMask];
  /* Command-K: an uppercase "K" would imply Shift and take Go > Network's
   * Shift-Command-K. */
  menuItem = [menu addItemWithTitle:_(@"Connect to Server...") action:@selector(connectToServer:) keyEquivalent:@"k"];
  [menuItem setTarget:self];
  [menuItem setKeyEquivalentModifierMask:NSCommandKeyMask];

  // Tools menu
  menuItem = [mainMenu addItemWithTitle:_(@"Tools") action:NULL keyEquivalent:@""];
  menu = GWNewMenuBeingBuilt ();
  [mainMenu setSubmenu: menu forItem: menuItem];

  menuItem = [menu addItemWithTitle:_(@"Run...") action:@selector(runCommand:) keyEquivalent:@"R"];
  [menuItem setTarget:self];
  [menuItem setKeyEquivalentModifierMask: NSCommandKeyMask | NSShiftKeyMask];

  // Window menu
  menuItem = [mainMenu addItemWithTitle:_(@"Window") action:NULL keyEquivalent:@""];
  windows = GWNewMenuBeingBuilt ();
  [mainMenu setSubmenu: windows forItem: menuItem];
  
  [windows addItemWithTitle:_(@"Minimize") action:@selector(performMiniaturize:) keyEquivalent:@"m"];
  [windows addItemWithTitle:_(@"Zoom") action:@selector(performZoom:) keyEquivalent:@""];
  
  [windows addItem:[NSMenuItem separatorItem]];
  
  menuItem = [windows addItemWithTitle:_(@"Cycle Through Windows") action:@selector(cycleWindows:) keyEquivalent:@"`"];
  [menuItem setTarget:self];
  
  [windows addItem:[NSMenuItem separatorItem]];
  
  [windows addItemWithTitle:_(@"Bring All to Front") action:@selector(arrangeInFront:) keyEquivalent:@""];
  
  [windows addItem:[NSMenuItem separatorItem]];
  // Window list will be added here dynamically
  
  // Help menu
  menuItem = [mainMenu addItemWithTitle:_(@"Help") action:NULL keyEquivalent:@""];
  menu = GWNewMenuBeingBuilt ();
  [mainMenu setSubmenu: menu forItem: menuItem];
  
  menuItem = [menu addItemWithTitle:_(@"Workspace Help") action:@selector(workspaceHelp:) keyEquivalent:@""];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Gershwin Help") action:@selector(openGershwinHelp:) keyEquivalent:@""];
  [menuItem setTarget:self];
  
  [menu addItem:[NSMenuItem separatorItem]];
  
  menuItem = [menu addItemWithTitle:_(@"Feedback") action:@selector(openFeedback:) keyEquivalent:@""];
  [menuItem setTarget:self];
  menuItem = [menu addItemWithTitle:_(@"Legal & Regulatory") action:@selector(openLegal:) keyEquivalent:@""];
  [menuItem setTarget:self];
  

  [self fixSubmenuContainerItems: mainMenu];
  GWEndMenuBuilding (mainMenu);
  [mainMenu update];
  [mainMenu setDelegate: self];

  [NSApp setServicesMenu: services];
  [NSApp setWindowsMenu: windows];
  [NSApp setMainMenu: mainMenu];    
  
  RELEASE (mainMenu);
}

/* GNUstep's menu auto-enabling disables items whose action resolves to no
 * target.  Submenu container items ("Tools", "View", ...) have no action, so
 * the whole menu title gets greyed out.  Give every container a real no-op
 * action handled by Workspace so the title itself is never disabled; the
 * individual items inside are still validated as usual. */
- (void)fixSubmenuContainerItems:(NSMenu *)menu
{
  NSArray *items = [menu itemArray];
  NSUInteger i;

  for (i = 0; i < [items count]; i++) {
    NSMenuItem *item = [items objectAtIndex: i];
    NSMenu *submenu = [item submenu];

    if (submenu) {
      [item setAction: @selector(submenuAction:)];
      [item setTarget: self];
      [item setEnabled: YES];
      [self fixSubmenuContainerItems: submenu];
    }
  }
}

/* No-op action for submenu container items (see fixSubmenuContainerItems:). */
- (void)submenuAction:(id)sender
{
}

/* The orders icons can be cleaned up by, for the View menu and the menu
 * of a window's empty space alike. The tags are -cleanUpBy:'s.  The items
 * of a context menu name its window; the View menu's pass nil. */
- (NSMenu *)cleanUpBySubmenuForWindow:(NSWindow *)window
{
  NSArray *titles = [NSArray arrayWithObjects: @"Name", @"Kind", @"Date Modified",
                             @"Date Created", @"Size", @"Label", nil];
  static const NSInteger tags[] = {0, 1, 2, 5, 3, 6};
  NSMenu *submenu = GWNewMenuBeingBuilt ();
  NSUInteger i;

  for (i = 0; i < [titles count]; i++)
    {
      id<NSMenuItem> item = [submenu addItemWithTitle: NSLocalizedString([titles objectAtIndex: i], @"")
                                            action: @selector(cleanUpBy:)
                                     keyEquivalent: @""];

      [item setTarget: self];
      [item setTag: tags[i]];
      [item setRepresentedObject: window];
    }
  GWEndMenuBuilding (submenu);
  return submenu;
}

/**
 * Build and return a "Label" submenu with items for each Finder label
 * colour (None + 7 colours). Each item's tag is set to the GSFileLabel
 * value (0-7), target is [Workspace gworkspace], and action is
 * setLabelForNodes:.  The items of a context menu name its window, those
 * of the menu bar pass nil.
 */
- (NSMenu *)labelColorSubmenuForWindow:(NSWindow *)window
{
  NSMenu *labelMenu = [[NSMenu alloc] initWithTitle: @""];

  for (NSMenuItem *item in FSNLabelMenuItems (@selector(setLabelForNodes:), self))
    {
      [item setRepresentedObject: window];
      [labelMenu addItem: item];
    }
  return AUTORELEASE(labelMenu);
}

- (BOOL)performOptionCounterpartKeyEquivalent:(NSEvent *)event
{
  NSUInteger flags = [event modifierFlags];
  NSString *key = [event charactersIgnoringModifiers];
  NSMenuItem *item;

  if ([event type] != NSKeyDown || [key length] == 0
      || (flags & NSAlternateKeyMask) == 0 || (flags & NSCommandKeyMask) == 0)
    {
      return NO;
    }
  item = GWOptionCounterpartItem([NSApp mainMenu], key,
                                 flags & (NSCommandKeyMask | NSControlKeyMask));
  if (item == nil || [item isEnabled] == NO)
    {
      return NO;
    }
  return [NSApp sendAction: [item action] to: [item target] from: item];
}

@end
