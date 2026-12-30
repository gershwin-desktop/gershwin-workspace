/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWTestProtocolServer.h"
#import "GWAppDelegate.h"
#import "GWCommandTable.h"
#import "GWDesktopWindowController.h"
#import "GWDockWindowController.h"
#import "GWNetworkCommands.h"
#import "GWNetworkPictures.h"
#import "GWOpenWith.h"
#import <GWCore/GWStallGuard.h>
#import <GWPlatform/GWPlatform.h>

static NSDictionary *WTPOK(void)
{
  return @{WTPKeyOK : @YES};
}

static NSDictionary *WTPFail(NSString *reason)
{
  return @{WTPKeyOK : @NO, WTPKeyError : reason};
}

/* Arguments arrive as proxies of the caller's objects, and fast
 * enumeration over a proxy cannot cross the connection.  Take a local copy
 * of every argument before using it. */
static id Plain(id value)
{
  if ([value isKindOfClass:[NSArray class]]) {
    NSMutableArray *copy = [NSMutableArray array];
    NSUInteger count = [value count];
    for (NSUInteger i = 0; i < count; i++) {
      [copy addObject:Plain([value objectAtIndex:i])];
    }
    return copy;
  }
  if ([value isKindOfClass:[NSDictionary class]]) {
    NSMutableDictionary *copy = [NSMutableDictionary dictionary];
    NSArray *keys = Plain([value allKeys]);
    for (id key in keys) {
      [copy setObject:Plain([value objectForKey:key]) forKey:key];
    }
    return copy;
  }
  if ([value isKindOfClass:[NSString class]]) {
    return [NSString stringWithString:value];
  }
  if ([value isKindOfClass:[NSNumber class]]) {
    return [NSNumber numberWithDouble:[value doubleValue]];
  }
  return value;
}

@implementation GWTestProtocolServer {
  __weak GWAppDelegate *_delegate;
  NSConnection *_connection;
}

- (instancetype)initWithDelegate:(GWAppDelegate *)delegate
{
  self = [super init];
  if (self != nil) {
    _delegate = delegate;
  }
  return self;
}

- (BOOL)start
{
  _connection = [NSConnection defaultConnection];
  [_connection setRootObject:self];
  /* A modal panel runs the loop in its own mode; requests must still be
   * answered then, or a test could not press the panel's button. */
  [_connection addRequestMode:NSModalPanelRunLoopMode];
  [_connection addRequestMode:NSEventTrackingRunLoopMode];
  if (![_connection registerName:WTPConnectionName]) {
    _connection = nil;
    return NO;
  }
  return YES;
}

#pragma mark - Lookup

- (GWViewerWindowController *)viewerNumbered:(NSNumber *)number
{
  for (GWViewerWindowController *viewer in [_delegate viewers]) {
    if ([[NSNumber numberWithInteger:[[viewer window] windowNumber]] isEqual:number]) {
      return viewer;
    }
  }
  return nil;
}

static NSNumber *NumberOf(NSWindow *window)
{
  return [NSNumber numberWithInteger:[window windowNumber]];
}

/* A window with items: a viewer, or the desktop, which answers the same
 * questions (S-DESK-033). */
- (id)itemHostNumbered:(NSNumber *)number
{
  GWViewerWindowController *viewer = [self viewerNumbered:number];
  if (viewer != nil) {
    return viewer;
  }
  GWDesktopWindowController *desktop = [_delegate desktop];
  if (desktop != nil && [NumberOf([desktop window]) isEqual:number]) {
    return desktop;
  }
  return nil;
}

- (NSWindow *)windowNumbered:(NSNumber *)number
{
  for (NSWindow *window in [NSApp windows]) {
    if ([NumberOf(window) isEqual:number]) {
      return window;
    }
  }
  return nil;
}

#pragma mark - Queries

- (NSUInteger)wtpVersion
{
  return WTPProtocolVersion;
}

- (BOOL)needsDisplay
{
  for (NSWindow *window in [NSApp windows]) {
    if ([window isVisible]) {
      /* Display happens at the end of a run loop pass; do it here so a
       * test is not kept waiting for one. */
      [window displayIfNeeded];
      if ([window viewsNeedDisplay]) {
        return YES;
      }
    }
  }
  return NO;
}

- (NSDictionary *)waitForIdle:(NSTimeInterval)timeout
{
  /* Served inside the application's own wait for the answer to a call it
   * made (a distributed notification an operation posts as it starts):
   * what this would wait for goes on only after it returns, so the caller
   * is told to ask again (WTP). */
  if ([[[NSRunLoop currentRunLoop] currentMode] isEqual:NSConnectionReplyMode]) {
    return WTPFail(WTPErrorNested);
  }
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];
  /* Changes reach the views through timers of the folder model (0.05 s)
   * and the event stream; a quiet spell longer than both means settled. */
  const NSTimeInterval quiet = 0.2;
  /* Looked again after every event and timer, and at the latest when the
   * youngest activity has rested: waking more often only to look costs
   * the application the time the caller wants to measure. */
  const NSTimeInterval shortest = 0.03;
  NSTimeInterval step = shortest;
  while ([deadline timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:step]];
    /* A file operation still running is no idle application. */
    BOOL settled = ![self needsDisplay] && [[GWOperations sharedOperations] isIdle] &&
                   ![GWFolderModel isLoading] /* (T-036) a listing off the main thread */ &&
                   ![[GWOpenWith sharedOpenWith] refreshPending] /* (S-VIEW-436) */ &&
                   ![_delegate warmPending] /* (S-VIEW-437) */;
    /* Nothing else is awaited, which no timer would announce. */
    BOOL clear = settled;
    step = shortest;
    NSMutableArray *active = [NSMutableArray array];
    for (GWViewerWindowController *viewer in [_delegate viewers]) {
      [active addObject:viewer.lastActivity ?: [NSDate distantPast]];
    }
    [active addObject:[_delegate desktop].lastActivity ?: [NSDate distantPast]];
    [active addObject:[_delegate dock].lastActivity ?: [NSDate distantPast]];
    for (NSDate *last in active) {
      NSTimeInterval age = -[last timeIntervalSinceNow];
      if (age < quiet) {
        step = clear ? MAX(step, quiet - age) : shortest;
        settled = NO;
      }
    }
    if (settled) {
      /* A settings change not yet on disk is work still to come: the
       * library writes it only at its next housekeeping, at any moment. */
      [[NSUserDefaults standardUserDefaults] synchronize];
      return WTPOK();
    }
  }
  return WTPFail(@"timed out waiting for idle");
}

- (NSString *)kindOfWindow:(NSWindow *)window viewer:(GWViewerWindowController *)viewer
{
  if (viewer != nil) {
    return WTPKindViewer;
  }
  if (window == [[_delegate desktop] window]) {
    return WTPKindDesktop;
  }
  if (window == [[_delegate dock] window]) {
    return WTPKindDock;
  }
  return [window isKindOfClass:[NSPanel class]] ? WTPKindPanel : WTPKindOther;
}

- (NSDictionary *)describeWindow:(NSWindow *)window viewer:(GWViewerWindowController *)viewer
{
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  NSScrollView *scroll = [viewer itemScrollView];
  [d setObject:NumberOf(window) forKey:WTPWindowNumber];
  [d setObject:[self kindOfWindow:window viewer:viewer] forKey:WTPWindowKind];
  [d setObject:[window title] ?: @"" forKey:WTPWindowTitle];
  [d setObject:NSStringFromRect([window frame]) forKey:WTPWindowFrame];
  [d setObject:NSStringFromRect([NSWindow contentRectForFrameRect:[window frame]
                                                        styleMask:[window styleMask]])
        forKey:WTPWindowContentRect];
  [d setObject:@(viewer.spatial) forKey:WTPWindowSpatial];
  [d setObject:@([window isKeyWindow]) forKey:WTPWindowKey];
  [d setObject:@([window isMainWindow]) forKey:WTPWindowMain];
  [d setObject:@([NSApp modalWindow] == window) forKey:WTPWindowModal];
  [d setObject:@([window isVisible]) forKey:WTPWindowVisible];
  [d setObject:@(viewer.fullScreen) forKey:WTPWindowFullScreen];
  [d setObject:@(viewer.toolbarShown) forKey:WTPWindowToolbar];
  [d setObject:@(viewer.sidebarShown) forKey:WTPWindowSidebar];
  [d setObject:@(viewer.pathBarShown) forKey:WTPWindowPathBar];
  [d setObject:@(viewer.statusBarShown) forKey:WTPWindowStatusBar];
  [d setObject:@(scroll != nil && [[scroll verticalScroller] superview] != nil &&
                 ![[scroll verticalScroller] isHidden] && [scroll hasVerticalScroller])
        forKey:WTPWindowHasVScroller];
  [d setObject:@(scroll != nil && [[scroll horizontalScroller] superview] != nil &&
                 ![[scroll horizontalScroller] isHidden] && [scroll hasHorizontalScroller])
        forKey:WTPWindowHasHScroller];
  [d setObject:[viewer selectedPaths]
                    ?: (window == [[_delegate desktop] window] ? [[_delegate desktop] selectedPaths]
                                                                : nil)
                    ?: @[]
        forKey:WTPWindowSelectedPaths];
  if (viewer != nil) {
    [d setObject:viewer.path forKey:WTPWindowPath];
    [d setObject:viewer.viewType forKey:WTPWindowViewType];
    [d setObject:NSStringFromPoint([viewer scrollOffset]) forKey:WTPWindowScrollOffset];
    GWFlowPane *flow = [viewer flowPane];
    if (flow != nil) {
      [d setObject:NSStringFromRect([window convertRectToScreen:[flow convertRect:[flow bounds]
                                                                           toView:nil]])
            forKey:WTPWindowFlowFrame];
      if (flow.frontItem != nil) {
        [d setObject:flow.frontItem.path forKey:WTPWindowFlowFront];
      }
    }
  }
  return d;
}

- (NSArray *)windows
{
  NSMutableArray *all = [NSMutableArray array];
  NSArray *viewers = [_delegate viewers];
  for (NSWindow *window in [NSApp windows]) {
    GWViewerWindowController *viewer = nil;
    for (GWViewerWindowController *each in viewers) {
      if ([each window] == window) {
        viewer = each;
      }
    }
    /* Closed panels and menus are no windows a user sees. */
    if (viewer == nil && window != [[_delegate desktop] window] &&
        (![window isVisible] ||
         [NSStringFromClass([window class]) rangeOfString:@"Menu"].location != NSNotFound)) {
      continue;
    }
    [all addObject:[self describeWindow:window viewer:viewer]];
  }
  return all;
}

- (NSArray *)itemsInWindow:(NSNumber *)window
{
  window = Plain(window);
  id viewer = [self itemHostNumbered:window];
  NSMutableArray *result = [NSMutableArray array];
  GWItemCollectionController *collection = [viewer collection];
  BOOL list =
      [viewer isKindOfClass:[GWViewerWindowController class]] &&
      ([[viewer viewType] isEqualToString:@"list"] || [[viewer viewType] isEqualToString:@"flow"]);
  for (GWItem *item in [viewer protocolItems]) {
    NSMutableDictionary *description = [NSMutableDictionary dictionaryWithDictionary:@{
      WTPItemName : item.name,
      WTPItemPath : item.path,
      WTPItemFrame : NSStringFromRect([viewer screenRectOfPart:GWItemPartWhole forItem:item]),
      WTPItemIconFrame : NSStringFromRect([viewer screenRectOfPart:GWItemPartIcon forItem:item]),
      WTPItemLabelFrame : NSStringFromRect([viewer screenRectOfPart:GWItemPartLabel forItem:item]),
      WTPItemSelected : @([collection isSelected:item]),
      WTPItemDimmed : @(item.dimmed),
      WTPItemLabel : @((int)item.label),
      WTPItemEditing : @([collection isRenaming] && [collection isSelected:item]),
      WTPItemVisible : @([viewer itemIsVisible:item])
    }];
    GWNetworkEntryKind entry = [[GWNetworkFolder sharedFolder] kindOfEntry:item.path];
    if (entry != GWNetworkEntryNone) {
      /* Servers, workgroups and shares wear device pictures (S-NET-111). */
      [description setObject:GWNetworkPictureKind(entry, [[GWNetworkFolder sharedFolder]
                                                             deviceKindOfEntry:item.path])
                      forKey:WTPItemIconKind];
    }
    if (list) {
      /* The rows of expanded folders and the text of the cells (T-033). */
      [description setObject:@([viewer listLevelOfItem:item]) forKey:WTPItemLevel];
      [description setObject:[viewer listCellsOfItem:item] forKey:WTPItemCells];
    }
    [result addObject:description];
  }
  return result;
}

- (NSArray *)dockTiles
{
  return [[_delegate dock] protocolTiles] ?: @[];
}

- (NSArray *)operations
{
  return [[GWOperations sharedOperations] protocolDescriptions];
}

/* Rects as strings, every other value as it is. */
static NSArray *PlainDescriptions(NSArray *descriptions)
{
  NSMutableArray *result = [NSMutableArray array];
  for (NSDictionary *description in descriptions) {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *key in description) {
      id value = [description objectForKey:key];
      if ([value isKindOfClass:[NSValue class]] && ![value isKindOfClass:[NSNumber class]]) {
        value = NSStringFromRect([value rectValue]);
      }
      [d setObject:value forKey:key];
    }
    [result addObject:d];
  }
  return result;
}

- (NSArray *)columnsInWindow:(NSNumber *)window
{
  GWViewerWindowController *viewer = [self viewerNumbered:Plain(window)];
  NSMutableArray *columns = [NSMutableArray array];
  for (NSDictionary *column in PlainDescriptions([viewer columnDescriptions])) {
    NSMutableDictionary *d = [column mutableCopy];
    /* Each column scrolls on its own and says how far (S-VIEW-202). */
    if ([d objectForKey:WTPColumnScrollOffset] == nil) {
      [d setObject:@"{0, 0}" forKey:WTPColumnScrollOffset];
    }
    [columns addObject:d];
  }
  return columns;
}

- (NSArray *)toolbarItemsInWindow:(NSNumber *)window
{
  GWViewerWindowController *viewer = [self viewerNumbered:Plain(window)];
  if (viewer != nil) {
    return PlainDescriptions([viewer toolbarItemDescriptions]);
  }
  /* Another window's own toolbar, as the Preferences window's panes
   * (S-PREF-002).  An item moved to the overflow menu has no frame. */
  NSWindow *target = [self windowNumbered:Plain(window)];
  NSToolbar *toolbar = [target toolbar];
  [toolbar validateVisibleItems];
  NSArray *visible = [toolbar visibleItems];
  NSMutableArray *items = [NSMutableArray array];
  for (NSToolbarItem *item in [toolbar items]) {
    NSView *back = [visible containsObject:item] ? [item valueForKey:@"backView"] : nil;
    NSRect frame = back != nil
                       ? [target convertRectToScreen:[back convertRect:[back bounds] toView:nil]]
                       : NSZeroRect;
    [items addObject:@{
      WTPToolbarLabel : [item label] ?: @"",
      WTPToolbarEnabled : @([item isEnabled]),
      WTPToolbarFrame : [NSValue valueWithRect:frame],
      WTPToolbarSelected : @([[item itemIdentifier] isEqual:[toolbar selectedItemIdentifier]])
    }];
  }
  return PlainDescriptions(items);
}

/* What a control is, as -controlsInWindow: names it; nil for a view that
 * only holds others. */
static NSString *ControlKind(NSView *view)
{
  if ([view isKindOfClass:[NSPopUpButton class]]) {
    return @"popUpButton";
  }
  if ([view isKindOfClass:[NSButton class]]) {
    NSButtonCell *cell = [(NSButton *)view cell];
    NSImage *image = [cell image];
    /* A radio button and a checkbox are told apart by the picture they
     * wear, the toolkit keeps no type. */
    if ([[image name] hasPrefix:@"common_Radio"] || [[image name] hasPrefix:@"NSRadio"]) {
      return @"radioButton";
    }
    if ([[image name] hasPrefix:@"common_Switch"] || [[image name] hasPrefix:@"NSSwitch"]) {
      return @"checkbox";
    }
    return @"button";
  }
  if ([view isKindOfClass:[NSTextField class]]) {
    return [(NSTextField *)view isEditable] ? @"textField" : @"label";
  }
  if ([view isKindOfClass:[NSTableView class]]) {
    return @"table";
  }
  if ([view isKindOfClass:[NSSegmentedControl class]]) {
    return @"segmentedControl";
  }
  if ([view isKindOfClass:[NSImageView class]]) {
    return @"image";
  }
  return nil;
}

/* What a control says: a button's title, a field's text, the labels of a
 * segmented control joined by "|". */
static NSString *ControlTitle(NSControl *control)
{
  if ([control isKindOfClass:[NSButton class]]) {
    return [(NSButton *)control title] ?: @"";
  }
  if ([control isKindOfClass:[NSSegmentedControl class]]) {
    NSSegmentedControl *segments = (NSSegmentedControl *)control;
    NSMutableArray *labels = [NSMutableArray array];
    for (NSInteger i = 0; i < [segments segmentCount]; i++) {
      [labels addObject:[segments labelForSegment:i] ?: @""];
    }
    return [labels componentsJoinedByString:@"|"];
  }
  return [control stringValue] ?: @"";
}

static void CollectControls(NSView *view, NSView *content, NSMutableArray *found)
{
  for (NSView *sub in [view subviews]) {
    NSString *kind = ControlKind(sub);
    if ([sub isHidden]) {
      continue;
    }
    if (kind != nil) {
      /* A table is where its scroll view is, border included. */
      NSView *placed = [kind isEqual:@"table"] && [sub enclosingScrollView] != nil
                           ? [sub enclosingScrollView]
                           : sub;
      NSRect frame = [placed convertRect:[placed bounds] toView:content];
      if (![content isFlipped]) {
        frame.origin.y = NSHeight([content bounds]) - NSMaxY(frame);
      }
      NSMutableDictionary *d = [NSMutableDictionary dictionary];
      [d setObject:kind forKey:WTPControlKind];
      [d setObject:NSStringFromRect(frame) forKey:WTPControlFrame];
      if ([sub isKindOfClass:[NSControl class]]) {
        NSControl *control = (NSControl *)sub;
        BOOL button = [control isKindOfClass:[NSButton class]];
        [d setObject:@([control isEnabled]) forKey:WTPControlEnabled];
        [d setObject:ControlTitle(control) forKey:WTPControlTitle];
        [d setObject:@(button && [[(NSButton *)control keyEquivalent] isEqual:@"\r"])
              forKey:WTPControlDefault];
      }
      [found addObject:d];
    }
    if (![kind isEqual:@"table"]) {
      CollectControls(sub, content, found);
    }
  }
}

- (NSArray *)controlsInWindow:(NSNumber *)window
{
  NSWindow *shown = [self windowNumbered:Plain(window)];
  NSView *content = [shown contentView];
  NSMutableArray *controls = [NSMutableArray array];
  if (content == nil) {
    return controls;
  }
  [controls addObject:@{
    WTPControlKind : @"content",
    WTPControlFrame :
        NSStringFromRect(NSMakeRect(0, 0, NSWidth([content bounds]), NSHeight([content bounds])))
  }];
  CollectControls(content, content, controls);
  return controls;
}

- (NSArray *)sidebarRowsInWindow:(NSNumber *)window
{
  return [[self viewerNumbered:Plain(window)] sidebarRowDescriptions] ?: @[];
}

- (NSDictionary *)addNetworkHosts:(bycopy NSArray *)hosts
{
  [GWNetworkCommands addTestHosts:Plain(hosts)];
  return WTPOK();
}

#pragma mark - Menus

/* Who performs a menu command: the active viewer, else the application's
 * delegate, else the application. */
- (id)targetForAction:(SEL)action
{
  id viewer = [_delegate commandTarget];
  if (viewer != nil && [viewer respondsToSelector:action]) {
    return viewer;
  }
  /* The key window answers Minimize and Zoom (the responder chain). */
  if ([[NSApp keyWindow] respondsToSelector:action]) {
    return [NSApp keyWindow];
  }
  if ([_delegate respondsToSelector:action]) {
    return _delegate;
  }
  if ([NSApp respondsToSelector:action]) {
    return NSApp;
  }
  return nil;
}

- (BOOL)validateItem:(NSMenuItem *)item
{
  if ([item hasSubmenu]) {
    /* Services is dimmed while it lists no service. */
    return [item submenu] != [NSApp servicesMenu] || [[item submenu] numberOfItems] > 0;
  }
  /* An item with a target of its own, as a window's entry in the Window
   * menu, asks that target. */
  id target = [item target] ?: [self targetForAction:[item action]];
  if (target == nil) {
    return NO;
  }
  if (target == NSApp) {
    return [_delegate validateMenuItem:item];
  }
  if ([target respondsToSelector:@selector(validateMenuItem:)]) {
    return [target validateMenuItem:item];
  }
  return YES;
}

static NSDictionary *MenuItemDescription(NSMenuItem *item, NSString *path, BOOL enabled)
{
  return @{
    WTPMenuPath : path,
    WTPMenuTitle : [item title],
    WTPMenuEnabled : @(enabled),
    WTPMenuState : @((int)[item state]),
    WTPMenuKey : [item keyEquivalent] ?: @"",
    WTPMenuModifiers : @((unsigned long)[item keyEquivalentModifierMask])
  };
}

/* Items are validated before a path names them: validation retitles an
 * item that follows the selection (File > Compress names it, Move to Trash
 * reads Put Back in the Trash).  Nothing else need have validated the menu
 * since the selection changed, as the session's menu client does so only
 * once the pass of the run loop has ended; without this a listing named
 * Compress by the selection before, and a path found no item by its
 * current title. */
- (BOOL (^)(NSMenuItem *))validator
{
  __weak GWTestProtocolServer *weakSelf = self;
  return ^BOOL(NSMenuItem *item) {
    return [weakSelf validateItem:item];
  };
}

- (NSArray *)menuItemsUnder:(NSString *)menuPath
{
  /* Listing a menu stands for opening it: a menu filled on demand (Recent
   * Folders) brings itself up to date, and every item is validated. */
  NSMutableArray *result = [NSMutableArray array];
  [GWCommandTable enumerateItemsUnder:Plain(menuPath)
                           validating:[self validator]
                           usingBlock:^(NSMenuItem *item, NSString *path, BOOL enabled) {
                             [result addObject:MenuItemDescription(item, path, enabled)];
                           }];
  return result;
}

- (NSDictionary *)performMenuItem:(NSString *)menuPath
{
  menuPath = Plain(menuPath);
  NSMenuItem *item = [GWCommandTable menuItemAtPath:menuPath validating:[self validator]];
  if (item == nil || [item hasSubmenu]) {
    return WTPFail([NSString stringWithFormat:@"no menu item %@", menuPath]);
  }
  BOOL enabled = [self validateItem:item];
  if (enabled) {
    /* As a click does: an item with a target of its own sends to it. */
    id target = [item target] ?: [self targetForAction:[item action]];
    [NSApp sendAction:[item action] to:target from:item];
  }
  return @{ WTPKeyOK : @YES, WTPKeyEnabled : @(enabled) };
}

#pragma mark - Commands

- (NSDictionary *)openFolder:(NSString *)path newBrowser:(BOOL)newBrowser
{
  path = Plain(path);
  BOOL isFolder = NO;
  BOOL known = YES;
  /* A folder on a share that does not answer opens as a double click
   * would open it; its window waits for the share, the server does not. */
  if (!GWGuardedFileExists(path, &isFolder, &known) && known) {
    return WTPFail(@"no such folder");
  }
  if (known && !isFolder) {
    return WTPFail(@"not a folder");
  }
  GWViewerWindowController *viewer = [_delegate openFolderAtPath:path newBrowser:newBrowser];
  return @{ WTPKeyOK : @YES, WTPKeyWindow : NumberOf([viewer window]) };
}

- (NSDictionary *)selectItems:(NSArray *)names inWindow:(NSNumber *)window
{
  names = Plain(names);
  window = Plain(window);
  GWDesktopWindowController *desktop = [_delegate desktop];
  if (desktop != nil && [NumberOf([desktop window]) isEqual:window]) {
    [[desktop window] makeKeyWindow];
    NSString *missing = [desktop selectItemsNamed:names];
    return missing != nil ? WTPFail([NSString stringWithFormat:@"no item named %@", missing])
                          : WTPOK();
  }
  GWViewerWindowController *viewer = [self viewerNumbered:window];
  if (viewer == nil) {
    return WTPFail(@"no such viewer window");
  }
  [[viewer window] makeKeyAndOrderFront:nil];
  [_delegate viewerDidBecomeActive:viewer];
  NSString *missing = [viewer selectItemsNamed:names];
  if (missing != nil) {
    return WTPFail([NSString stringWithFormat:@"no item named %@", missing]);
  }
  return WTPOK();
}

/* The key a name in braces stands for. */
static NSString *KeyCharacters(NSString *name)
{
  static NSDictionary *named;
  if (named == nil) {
    named = @{
      @"return" : @"\r",
      @"enter" : @"\r",
      @"escape" : @"\033",
      @"tab" : @"\t",
      @"space" : @" ",
      @"delete" : [NSString stringWithFormat:@"%C", (unichar)NSDeleteFunctionKey],
      @"backspace" : @"\x7f",
      @"up" : [NSString stringWithFormat:@"%C", (unichar)NSUpArrowFunctionKey],
      @"down" : [NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey],
      @"left" : [NSString stringWithFormat:@"%C", (unichar)NSLeftArrowFunctionKey],
      @"right" : [NSString stringWithFormat:@"%C", (unichar)NSRightArrowFunctionKey],
      @"pageup" : [NSString stringWithFormat:@"%C", (unichar)NSPageUpFunctionKey],
      @"pagedown" : [NSString stringWithFormat:@"%C", (unichar)NSPageDownFunctionKey],
      @"home" : [NSString stringWithFormat:@"%C", (unichar)NSHomeFunctionKey],
      @"end" : [NSString stringWithFormat:@"%C", (unichar)NSEndFunctionKey]
    };
  }
  return [named objectForKey:[name lowercaseString]] ?: name;
}

static NSUInteger ModifierMask(NSString *list)
{
  NSUInteger mask = 0;
  for (NSString *part in [[list lowercaseString] componentsSeparatedByString:@","]) {
    NSString *name = [part stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([name isEqualToString:@"cmd"]) {
      mask |= NSCommandKeyMask;
    }
    else if ([name isEqualToString:@"alt"]) {
      mask |= NSAlternateKeyMask;
    }
    else if ([name isEqualToString:@"ctrl"]) {
      mask |= NSControlKeyMask;
    }
    else if ([name isEqualToString:@"shift"]) {
      mask |= NSShiftKeyMask;
    }
  }
  return mask;
}

- (void)deliverKey:(NSString *)characters modifiers:(NSUInteger)flags toWindow:(NSWindow *)window
{
  /* A real Shift press reports the upper-case letter. */
  NSString *bare =
      (flags & NSShiftKeyMask) != 0 ? [characters uppercaseString] : [characters lowercaseString];
  NSEvent *event = [NSEvent keyEventWithType:NSKeyDown
                                    location:NSZeroPoint
                               modifierFlags:flags
                                   timestamp:[[NSProcessInfo processInfo] systemUptime]
                                windowNumber:[window windowNumber]
                                     context:[NSGraphicsContext currentContext]
                                  characters:characters
                 charactersIgnoringModifiers:bare
                                   isARepeat:NO
                                     keyCode:0];
  /* A command key goes through the menu as the window would send it; the
   * window may not be key yet under a window manager that is still
   * moving focus, so do not rely on NSApp's key window. */
  if ((flags & NSCommandKeyMask) != 0) {
    if (![window performKeyEquivalent:event] && ![[NSApp mainMenu] performKeyEquivalent:event]) {
      /* What no menu item takes goes to the key view, as the toolkit does
       * (Command-Down opens the selection). */
      [[window firstResponder] keyDown:event];
    }
    return;
  }
  [window sendEvent:event];
}

- (NSDictionary *)typeKeys:(NSString *)keys inWindow:(NSNumber *)window
{
  keys = Plain(keys);
  window = Plain(window);
  GWViewerWindowController *viewer = [self viewerNumbered:window];
  NSWindow *target = [self windowNumbered:window];
  if (target == nil) {
    return WTPFail(@"no such window");
  }
  /* A window that has the keys already is not ordered again: that asks
   * the window server and draws the window's edge for every key. */
  if (viewer != nil && ![target isKeyWindow]) {
    [target makeKeyAndOrderFront:nil];
  }
  NSUInteger i = 0;
  while (i < [keys length]) {
    unichar c = [keys characterAtIndex:i];
    if (c == '{') {
      NSRange close = [keys rangeOfString:@"}" options:0 range:NSMakeRange(i, [keys length] - i)];
      if (close.location == NSNotFound) {
        return WTPFail(@"unterminated { in keys");
      }
      NSString *spec = [keys substringWithRange:NSMakeRange(i + 1, close.location - i - 1)];
      NSArray *parts = [spec componentsSeparatedByString:@"+"];
      NSString *name = [parts lastObject];
      NSMutableArray *mods = [NSMutableArray arrayWithArray:parts];
      [mods removeLastObject];
      [self deliverKey:KeyCharacters(name)
             modifiers:ModifierMask([mods componentsJoinedByString:@","])
              toWindow:target];
      i = close.location + 1;
    }
    else {
      [self deliverKey:[keys substringWithRange:NSMakeRange(i, 1)] modifiers:0 toWindow:target];
      i++;
    }
  }
  return WTPOK();
}

- (NSDictionary *)dragItems:(NSArray *)names
                   inWindow:(NSNumber *)window
                     toPath:(NSString *)destination
                  modifiers:(NSString *)modifiers
{
  names = Plain(names);
  window = Plain(window);
  destination = Plain(destination);
  modifiers = Plain(modifiers);
  GWViewerWindowController *viewer = [self viewerNumbered:window];
  if (viewer == nil) {
    return WTPFail(@"no such viewer window");
  }
  NSMutableArray *paths = [NSMutableArray array];
  for (NSString *name in names) {
    GWItem *item = [viewer.collection itemNamed:name];
    if (item == nil) {
      return WTPFail([NSString stringWithFormat:@"no item named %@", name]);
    }
    [paths addObject:item.path];
  }
  /* A drag starts from an item whether or not it was selected (S-VIEW-117);
   * the target judges it as a drop would. */
  GWItemCollectionController *collection = viewer.collection;
  NSDragOperation operation = [collection operationForPaths:paths
                                            ontoDestination:[destination stringByStandardizingPath]
                                                  modifiers:ModifierMask(modifiers)
                                                     mounts:[GWMountEntry currentEntries]];
  if (operation == NSDragOperationNone) {
    return WTPFail(@"the destination refuses the drop");
  }
  /* After the answer, as the drop may ask a modal question. */
  NSDictionary *drop = @{
    @"paths" : paths,
    @"destination" : [destination stringByStandardizingPath],
    @"operation" : @(operation),
    @"viewer" : viewer
  };
  [self performSelector:@selector(runDrop:) withObject:drop afterDelay:0];
  return WTPOK();
}

- (void)runDrop:(NSDictionary *)drop
{
  GWViewerWindowController *viewer = [drop objectForKey:@"viewer"];
  [viewer.collection dropPaths:[drop objectForKey:@"paths"]
               ontoDestination:[drop objectForKey:@"destination"]
                     operation:[[drop objectForKey:@"operation"] unsignedIntegerValue]
                       atPoint:[drop objectForKey:@"point"]
                         error:NULL];
}

- (NSDictionary *)setFrame:(NSString *)frame ofWindow:(NSNumber *)window
{
  frame = Plain(frame);
  window = Plain(window);
  NSWindow *target = [self windowNumbered:window];
  if (target == nil) {
    return WTPFail(@"no such window");
  }
  /* As a user's resize would: within the window's own limits. */
  NSRect rect = NSRectFromString(frame);
  NSSize min = [target minSize], max = [target maxSize];
  rect.size.width = MAX(rect.size.width, min.width);
  rect.size.height = MAX(rect.size.height, min.height);
  if (max.width > 0) {
    rect.size.width = MIN(rect.size.width, max.width);
  }
  if (max.height > 0) {
    rect.size.height = MIN(rect.size.height, max.height);
  }
  [target setFrame:rect display:YES];
  [[self viewerNumbered:window] noteUserFrameChange];
  return WTPOK();
}

- (NSDictionary *)setViewType:(NSString *)viewType ofWindow:(NSNumber *)window
{
  viewType = Plain(viewType);
  window = Plain(window);
  GWViewerWindowController *viewer = [self viewerNumbered:window];
  if (viewer == nil) {
    return WTPFail(@"no such viewer window");
  }
  if (![viewer setViewTypeNamed:viewType]) {
    return WTPFail(@"no such view type");
  }
  return WTPOK();
}

- (NSDictionary *)closeWindow:(NSNumber *)window
{
  NSWindow *target = [self windowNumbered:Plain(window)];
  if (target == nil || target == [[_delegate desktop] window]) {
    return WTPFail(@"no such window");
  }
  [target close];
  return WTPOK();
}

- (NSButton *)buttonTitled:(NSString *)title inView:(NSView *)view
{
  if ([view isKindOfClass:[NSButton class]] && [[(NSButton *)view title] isEqualToString:title]) {
    return (NSButton *)view;
  }
  for (NSView *sub in [view subviews]) {
    NSButton *found = [self buttonTitled:title inView:sub];
    if (found != nil) {
      return found;
    }
  }
  return nil;
}

/* The pop-up button that offers an item titled title; pressing the title chooses it. */
- (NSPopUpButton *)popUpOffering:(NSString *)title inView:(NSView *)view
{
  if ([view isKindOfClass:[NSPopUpButton class]] &&
      [(NSPopUpButton *)view indexOfItemWithTitle:title] >= 0) {
    return (NSPopUpButton *)view;
  }
  for (NSView *sub in [view subviews]) {
    NSPopUpButton *found = [self popUpOffering:title inView:sub];
    if (found != nil) {
      return found;
    }
  }
  return nil;
}

- (NSDictionary *)pressButton:(NSString *)title inWindow:(NSNumber *)window
{
  title = Plain(title);
  window = Plain(window);
  NSWindow *target = [self windowNumbered:window];
  NSButton *button = [self buttonTitled:title inView:[target contentView]];
  if (button == nil) {
    NSPopUpButton *popUp = [self popUpOffering:title inView:[target contentView]];
    [popUp selectItemWithTitle:title];
    button = popUp;
  }
  if (button == nil) {
    return WTPFail([NSString stringWithFormat:@"no button titled %@", title]);
  }
  /* After the answer, as the window may be a modal question whose session
   * would otherwise keep this request from returning. */
  [self performSelector:@selector(clickButton:)
             withObject:button
             afterDelay:0
                inModes:@[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
  return WTPOK();
}

/* A modal session notices that it was stopped only when an event arrives;
 * a click made here brings none, so an empty one follows it. */
- (void)clickButton:(NSButton *)button
{
  if ([button isKindOfClass:[NSPopUpButton class]]) {
    /* The item was chosen when the press was answered; performing a click would open the menu. */
    [button sendAction:[button action] to:[button target]];
  }
  else {
    [button performClick:nil];
  }
  NSEvent *wake = [NSEvent otherEventWithType:NSApplicationDefined
                                     location:NSZeroPoint
                                modifierFlags:0
                                    timestamp:0
                                 windowNumber:0
                                      context:nil
                                      subtype:0
                                        data1:0
                                        data2:0];
  [NSApp postEvent:wake atStart:NO];
}

- (NSDictionary *)typeIntoSearchField:(NSString *)text inWindow:(NSNumber *)window
{
  GWViewerWindowController *viewer = [self viewerNumbered:Plain(window)];
  if (viewer == nil || !viewer.toolbarShown) {
    return WTPFail(@"no search field in that window");
  }
  [viewer typeIntoSearchField:Plain(text)];
  return WTPOK();
}

#pragma mark - Mouse

- (void)sendMouse:(NSEventType)type
               at:(NSPoint)base
           clicks:(NSInteger)clicks
        modifiers:(NSUInteger)modifiers
               to:(NSView *)view
           window:(NSWindow *)window
{
  NSEvent *event = [NSEvent mouseEventWithType:type
                                      location:base
                                 modifierFlags:modifiers
                                     timestamp:[[NSProcessInfo processInfo] systemUptime]
                                  windowNumber:[window windowNumber]
                                       context:nil
                                   eventNumber:0
                                    clickCount:clicks
                                      pressure:type == NSLeftMouseUp ? 0.0 : 1.0];
  /* Straight to the view the press hits, as the window would send it,
   * without the window manager's focus in the way. */
  if (type == NSLeftMouseDown) {
    [view mouseDown:event];
  }
  else if (type == NSLeftMouseDragged) {
    [view mouseDragged:event];
  }
  else {
    [view mouseUp:event];
  }
}

- (NSView *)viewAt:(NSPoint)base inWindow:(NSWindow *)window
{
  NSView *frameView = [[window contentView] superview] ?: [window contentView];
  return [frameView hitTest:base];
}

- (NSDictionary *)mouse:(bycopy NSDictionary *)action inWindow:(NSNumber *)window
{
  action = Plain(action);
  window = Plain(window);
  NSWindow *target = [self windowNumbered:window];
  GWViewerWindowController *viewer = [self viewerNumbered:window];
  if (target == nil) {
    return WTPFail(@"no such window");
  }
  NSString *kind = [action objectForKey:WTPMouseKind];
  NSPoint point = NSPointFromString([action objectForKey:WTPMousePoint]);
  NSInteger clicks = MAX(1, [[action objectForKey:WTPMouseClicks] integerValue]);
  NSUInteger modifiers = ModifierMask([action objectForKey:WTPMouseModifiers] ?: @"");
  NSPoint base = [target convertScreenToBase:point];
  NSView *view = [self viewAt:base inWindow:target];
  if (view == nil) {
    return WTPFail(@"the point is outside the window");
  }
  [target makeKeyAndOrderFront:nil];
  if ([kind isEqualToString:@"click"]) {
    for (NSInteger i = 1; i <= clicks; i++) {
      [self sendMouse:NSLeftMouseDown at:base clicks:i modifiers:modifiers to:view window:target];
      [self sendMouse:NSLeftMouseUp at:base clicks:i modifiers:modifiers to:view window:target];
    }
    return WTPOK();
  }
  if ([kind isEqualToString:@"drag"]) {
    if (viewer != nil &&
        [[viewer layout] itemAtPoint:[viewer documentPointForScreenPoint:point]] != nil) {
      return WTPFail(
          @"a drag from an item is a drag-and-drop session; use dragItems or dropPayload");
    }
    NSPoint to =
        [target convertScreenToBase:NSPointFromString([action objectForKey:WTPMouseToPoint])];
    [self sendMouse:NSLeftMouseDown
                 at:base
             clicks:clicks
          modifiers:modifiers
                 to:view
             window:target];
    for (NSInteger step = 1; step <= 8; step++) {
      NSPoint p =
          NSMakePoint(base.x + (to.x - base.x) * step / 8, base.y + (to.y - base.y) * step / 8);
      [self sendMouse:NSLeftMouseDragged
                   at:p
               clicks:clicks
            modifiers:modifiers
                   to:view
               window:target];
    }
    [self sendMouse:NSLeftMouseUp at:to clicks:clicks modifiers:modifiers to:view window:target];
    return WTPOK();
  }
  return WTPFail(@"unknown mouse action");
}

#pragma mark - Context menus

/* An item validates with its own target, as the menu would: an
 * extension's items have the extension as theirs (S-EXT-020). */
static BOOL ContextItemEnabled(NSMenuItem *item, id viewer)
{
  id target = [item target] ?: viewer;
  if (target != viewer) {
    return [target respondsToSelector:@selector(validateMenuItem:)]
               ? [target validateMenuItem:item]
               : [item isEnabled];
  }
  return [viewer validateMenuItem:item];
}

- (NSMenu *)contextMenuAt:(NSString *)point inViewer:(id)viewer
{
  NSPoint local = [viewer documentPointForScreenPoint:NSPointFromString(point)];
  /* -layout is also an NSView method, so the receiver needs its class. */
  id<GWLayoutView> layout = [viewer isKindOfClass:[GWDesktopWindowController class]]
                                ? [(GWDesktopWindowController *)viewer layout]
                                : [(GWViewerWindowController *)viewer layout];
  NSView *document = [layout documentView];
  if (!NSPointInRect(local, [document visibleRect])) {
    return nil;
  }
  if ([viewer isKindOfClass:[GWDesktopWindowController class]]) {
    [[viewer window] makeKeyWindow];
  }
  else {
    [[viewer window] makeKeyAndOrderFront:nil];
  }
  return [[viewer collection] contextMenuAt:local];
}

/* The window of the Dock has its menu from the Dock, not from a viewer. */
- (NSMenu *)contextMenuAt:(NSString *)point ofWindow:(NSNumber *)window viewer:(id)viewer
{
  if ([NumberOf([[_delegate dock] window]) isEqual:window]) {
    return [[_delegate dock] protocolMenuAtScreenPoint:NSPointFromString(point)];
  }
  return [self contextMenuAt:point inViewer:viewer];
}

- (NSArray *)contextMenuItemsAtPoint:(NSString *)point inWindow:(NSNumber *)window
{
  id viewer = [self itemHostNumbered:Plain(window)];
  NSMenu *menu = [self contextMenuAt:Plain(point) ofWindow:Plain(window) viewer:viewer];
  NSMutableArray *result = [NSMutableArray array];
  for (NSMenuItem *item in [menu itemArray]) {
    if (![item isSeparatorItem]) {
      BOOL enabled = [item hasSubmenu] || ContextItemEnabled(item, viewer);
      [result addObject:MenuItemDescription(item, [item title], enabled)];
    }
  }
  return result;
}

- (NSDictionary *)performContextMenuItem:(NSString *)title
                                 atPoint:(NSString *)point
                                inWindow:(NSNumber *)window
{
  title = Plain(title);
  id viewer = [self itemHostNumbered:Plain(window)];
  NSMenu *menu = [self contextMenuAt:Plain(point) ofWindow:Plain(window) viewer:viewer];
  NSMutableArray *candidates = [NSMutableArray arrayWithArray:[menu itemArray]];
  for (NSMenuItem *item in [menu itemArray]) {
    [candidates addObjectsFromArray:[[item submenu] itemArray]];
  }
  for (NSMenuItem *item in candidates) {
    if ([[item title] isEqualToString:title] && ![item hasSubmenu]) {
      if (!ContextItemEnabled(item, viewer)) {
        return WTPFail(@"the item is disabled");
      }
      /* After the answer, as the command may ask a modal question. */
      [self performSelector:@selector(runMenuItem:) withObject:item afterDelay:0];
      return WTPOK();
    }
  }
  return WTPFail([NSString stringWithFormat:@"no context menu item %@", title]);
}

- (void)runMenuItem:(NSMenuItem *)item
{
  [NSApp sendAction:[item action] to:[item target] from:item];
}

#pragma mark - Scrolling, drops, view options

- (NSDictionary *)scrollWindow:(NSNumber *)window toOffset:(NSString *)offset
{
  GWViewerWindowController *viewer = [self viewerNumbered:Plain(window)];
  if (viewer == nil) {
    return WTPFail(@"no such viewer window");
  }
  [viewer scrollToOffset:NSPointFromString(Plain(offset))];
  return WTPOK();
}

- (NSDictionary *)dropPayload:(bycopy NSDictionary *)payload
                     inWindow:(NSNumber *)window
                      atPoint:(NSString *)point
{
  payload = Plain(payload);
  point = Plain(point);
  GWViewerWindowController *viewer = [self viewerNumbered:Plain(window)];
  if (viewer == nil) {
    return WTPFail(@"no such viewer window");
  }
  NSArray *paths = [payload objectForKey:WTPDropPaths];
  NSString *link = [payload objectForKey:WTPDropURL] ?: [payload objectForKey:WTPDropText];
  if ([paths count] == 0 && [link length] == 0) {
    return WTPFail(@"the payload carries nothing to drop");
  }
  NSView *document = [[viewer layout] documentView];
  NSPoint local;
  if ([point length] == 0) {
    NSRect visible = [document visibleRect];
    local = NSMakePoint(NSMidX(visible), NSMidY(visible));
  }
  else {
    local = [viewer documentPointForScreenPoint:NSPointFromString(point)];
  }
  GWItemCollectionController *collection = viewer.collection;
  NSString *destination = [collection destinationAtPoint:local];
  if ([paths count] == 0) {
    NSString *error = nil;
    BOOL onBackground = [destination isEqualToString:viewer.path];
    if (![collection dropLink:link
              ontoDestination:destination
                      atPoint:onBackground ? [NSValue valueWithPoint:local] : nil
                        error:&error]) {
      return WTPFail(error ?: @"the drop failed");
    }
    return WTPOK();
  }
  NSDragOperation operation = [collection operationForPaths:paths
                                            ontoDestination:destination
                                                  modifiers:0
                                                     mounts:[GWMountEntry currentEntries]];
  if (operation != NSDragOperationNone && [collection writeImagePaths:paths
                                                      ontoDestination:destination
                                                            modifiers:0]) {
    return WTPOK();
  }
  NSString *wanted = [payload objectForKey:WTPDropOperation];
  if (operation != NSDragOperationNone && wanted != nil) {
    NSDictionary *operations = @{
      @"move" : @(NSDragOperationMove),
      @"copy" : @(NSDragOperationCopy),
      @"link" : @(NSDragOperationLink)
    };
    operation = [[operations objectForKey:wanted] unsignedIntegerValue];
  }
  NSString *error = nil;
  BOOL onBackground = [destination isEqualToString:viewer.path];
  if (![collection dropPaths:paths
             ontoDestination:destination
                   operation:operation
                     atPoint:onBackground ? [NSValue valueWithPoint:local] : nil
                       error:&error]) {
    return WTPFail(error ?: @"the drop failed");
  }
  return WTPOK();
}

- (NSDictionary *)setViewOption:(NSString *)option
                        toValue:(bycopy id)value
                       ofWindow:(NSNumber *)window
{
  option = Plain(option);
  value = Plain(value);
  GWViewerWindowController *viewer = [self viewerNumbered:Plain(window)];
  if (viewer == nil) {
    return WTPFail(@"no such viewer window");
  }
  if ([option isEqualToString:@"listColumns"]) {
    if (![viewer.viewType isEqualToString:@"list"]) {
      return WTPFail(@"the window shows no list");
    }
    [viewer setVisibleListColumns:value];
    return WTPOK();
  }
  if ([option isEqualToString:@"sortColumn"]) {
    if (![viewer.viewType isEqualToString:@"list"]) {
      return WTPFail(@"the window shows no list");
    }
    [viewer setListSortColumn:value];
    return WTPOK();
  }
  if ([option isEqualToString:@"backgroundPicture"]) {
    if (![viewer.viewType isEqualToString:@"icon"]) {
      return WTPFail(@"the window shows no icon view");
    }
    [viewer setBackgroundPicture:value];
    return WTPOK();
  }
  return WTPFail(@"no such view option");
}

@end
