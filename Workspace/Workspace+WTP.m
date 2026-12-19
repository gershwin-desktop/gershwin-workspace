/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The server side of the Workspace Test Protocol for this application.  It
 * answers in property list values only and uses the application's own
 * classes to find what the protocol asks for. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Workspace+WTP.h"
#import "../Tests/Contract/WTP.h"
#import "Workspace.h"
#import "GWViewersManager.h"
#import "GWViewerBase.h"
#import "GWViewer.h"
#import "GWDesktopManager.h"
#import "Dock.h"
#import "DockIcon.h"
#import "X11AppSupport.h"
#import "FSNode.h"
#import "FSNodeRep.h"
#import "FSNCutMarker.h"
#import "FSNFunctions.h"
#import "FSNBrowser.h"
#import "FSNBrowserColumn.h"
#import "ViewOptions/GWViewOptionsPanel.h"
#import "ViewOptions/GWViewOptionsModel.h"
#import "DSStore.h"

@interface WTPServer : NSObject <WTP>
@end

static NSDictionary *WTPOK(void)
{
  return [NSDictionary dictionaryWithObject: [NSNumber numberWithBool: YES] forKey: WTPKeyOK];
}

static NSDictionary *WTPFail(NSString *reason)
{
  return [NSDictionary dictionaryWithObjectsAndKeys: [NSNumber numberWithBool: NO], WTPKeyOK,
                       reason, WTPKeyError, nil];
}

static NSDictionary *WTPOKWith(NSString *key, id value)
{
  return [NSDictionary dictionaryWithObjectsAndKeys: [NSNumber numberWithBool: YES], WTPKeyOK,
                       value, key, nil];
}

static NSNumber *WTPBool(BOOL value)
{
  return [NSNumber numberWithBool: value];
}

/* A rect of a view in screen coordinates, as the protocol wants frames. */
static NSString *WTPScreenRect(NSView *view, NSRect rect)
{
  NSWindow *win = [view window];
  NSRect inWindow;
  NSRect frame;

  if (win == nil)
    {
      return NSStringFromRect(NSZeroRect);
    }
  inWindow = [view convertRect: rect toView: nil];
  frame = [win frame];
  inWindow.origin.x += frame.origin.x;
  inWindow.origin.y += frame.origin.y;
  return NSStringFromRect(inWindow);
}

/* The top left of the visible part of a scroll view's document, y down. */
static NSPoint WTPScrollOffset(NSScrollView *scroll)
{
  NSView *doc = [scroll documentView];
  NSRect visible = [scroll documentVisibleRect];

  if ([doc isFlipped])
    {
      return visible.origin;
    }
  return NSMakePoint(visible.origin.x, NSMaxY([doc bounds]) - NSMaxY(visible));
}

/* What a drop target is told about a drag that did not start in this
 * application: the pasteboard, where it is, what the source allows.  Only
 * the questions a target asks while it takes a drop. */
@interface WTPDraggingInfo : NSObject <NSDraggingInfo>
{
  NSPasteboard *_pasteboard;
  NSPoint _location;
  NSWindow *_window;
  NSDragOperation _mask;
}
- (id)initWithPasteboard:(NSPasteboard *)pb
                location:(NSPoint)location
                  window:(NSWindow *)win
                    mask:(NSDragOperation)mask;
@end

@implementation WTPDraggingInfo

- (id)initWithPasteboard:(NSPasteboard *)pb
                location:(NSPoint)location
                  window:(NSWindow *)win
                    mask:(NSDragOperation)mask
{
  self = [super init];
  if (self != nil)
    {
      _pasteboard = [pb retain];
      _location = location;
      _window = win;
      _mask = mask;
    }
  return self;
}

- (void)dealloc
{
  [_pasteboard release];
  [super dealloc];
}

- (NSWindow *)draggingDestinationWindow
{
  return _window;
}

- (NSDragOperation)draggingSourceOperationMask
{
  return _mask;
}

- (NSPoint)draggingLocation
{
  return _location;
}

- (NSPoint)draggedImageLocation
{
  return _location;
}

- (NSImage *)draggedImage
{
  return nil;
}

- (NSPasteboard *)draggingPasteboard
{
  return _pasteboard;
}

- (id)draggingSource
{
  return nil;
}

- (NSInteger)draggingSequenceNumber
{
  return 1;
}

- (void)slideDraggedImageTo:(NSPoint)screenPoint
{
}

- (NSArray *)namesOfPromisedFilesDroppedAtDestination:(NSURL *)dropDestination
{
  return nil;
}

@end

/* Modifier names as -typeKeys: spells them, comma separated, to a mask. */
static NSUInteger WTPModifierMask(NSString *list)
{
  NSArray *names = [[list lowercaseString] componentsSeparatedByString: @","];
  NSUInteger mask = 0;

  if ([names containsObject: @"cmd"])
    {
      mask |= NSCommandKeyMask;
    }
  if ([names containsObject: @"shift"])
    {
      mask |= NSShiftKeyMask;
    }
  if ([names containsObject: @"alt"])
    {
      mask |= NSAlternateKeyMask;
    }
  if ([names containsObject: @"ctrl"])
    {
      mask |= NSControlKeyMask;
    }
  return mask;
}

@implementation WTPServer

- (Workspace *)app
{
  return [Workspace gworkspace];
}

/* The viewer that owns win, or nil. */
- (id)viewerOfWindow:(NSWindow *)win
{
  GWViewersManager *manager = [[self app] viewersManager];

  if (win != nil && [manager hasViewerWithWindow: win])
    {
      return [manager viewerWithWindow: win];
    }
  return nil;
}

- (NSWindow *)windowNumbered:(NSNumber *)number
{
  NSArray *all = [NSApp windows];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSWindow *win = [all objectAtIndex: i];

      if ((NSInteger)[win windowNumber] == [number integerValue])
        {
          return win;
        }
    }
  return nil;
}

/* The view that lists the folder's items: icons, rows or columns. */
- (id)itemViewOfViewer:(id)viewer
{
  return [viewer respondsToSelector: @selector(nodeView)] ? [viewer nodeView] : nil;
}

/* The view that lists the items of any window that has some: a viewer's and
 * the desktop's. */
- (id)itemViewOfWindow:(NSWindow *)win
{
  id viewer = [self viewerOfWindow: win];
  GWDesktopManager *desktop = [[self app] desktopManager];

  if (viewer != nil)
    {
      return [self itemViewOfViewer: viewer];
    }
  if (win != nil && [desktop hasWindow: win])
    {
      return [desktop desktopView];
    }
  return nil;
}

- (NSString *)viewTypeNameOfViewer:(id)viewer
{
  if ([viewer respondsToSelector: @selector(viewType)])
    {
      switch ((GWViewType)[viewer viewType])
        {
          case GWViewTypeIcon:
            return WTPViewTypeIcon;
          case GWViewTypeList:
            return WTPViewTypeList;
          case GWViewTypeBrowser:
            return WTPViewTypeColumn;
          case GWViewTypeItemFlow:
            return WTPViewTypeFlow;
        }
    }
  return WTPViewTypeIcon;
}

- (NSString *)kindOfWindow:(NSWindow *)win
{
  GWDesktopManager *desktop = [[self app] desktopManager];

  if ([self viewerOfWindow: win] != nil)
    {
      return WTPKindViewer;
    }
  if ([desktop hasWindow: win])
    {
      return WTPKindDesktop;
    }
  if ([[desktop dock] window] == win)
    {
      return WTPKindDock;
    }
  if ([win isKindOfClass: [NSPanel class]])
    {
      return WTPKindPanel;
    }
  return WTPKindOther;
}

- (NSDictionary *)describeWindow:(NSWindow *)win
{
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  id viewer = [self viewerOfWindow: win];
  NSString *kind = [self kindOfWindow: win];
  GWX11WindowManager *wm = [GWX11WindowManager sharedManager];

  [d setObject: [NSNumber numberWithInteger: [win windowNumber]] forKey: WTPWindowNumber];
  [d setObject: kind forKey: WTPWindowKind];
  [d setObject: ([win title] ? [win title] : @"") forKey: WTPWindowTitle];
  [d setObject: NSStringFromRect([win frame]) forKey: WTPWindowFrame];
  [d setObject: WTPBool([win isKeyWindow]) forKey: WTPWindowKey];
  [d setObject: WTPBool([win isMainWindow]) forKey: WTPWindowMain];
  [d setObject: WTPBool([NSApp modalWindow] == win) forKey: WTPWindowModal];
  [d setObject: WTPBool([win isVisible]) forKey: WTPWindowVisible];
  [d setObject: WTPBool(NO) forKey: WTPWindowFullScreen];

  if (viewer != nil)
    {
      FSNode *shown = [viewer respondsToSelector: @selector(shownFolderNode)]
                        ? [viewer shownFolderNode] : [viewer baseNode];
      NSView *itemView = [self itemViewOfViewer: viewer];
      NSScrollView *scroll = [itemView enclosingScrollView];
      unsigned long xid = [viewer nativeWindowID];

      [d setObject: ([shown path] ? [shown path] : @"") forKey: WTPWindowPath];
      [d setObject: [self viewTypeNameOfViewer: viewer] forKey: WTPWindowViewType];
      [d setObject: WTPBool([viewer isSpatial]) forKey: WTPWindowSpatial];
      [d setObject: WTPBool(xid != 0 && [wm isWindowFullScreen: xid]) forKey: WTPWindowFullScreen];
      [d setObject: WTPBool([win toolbar] != nil && [[win toolbar] isVisible])
            forKey: WTPWindowToolbar];
      [d setObject: WTPBool([viewer respondsToSelector: @selector(isSidebarShown)]
                            && [viewer isSidebarShown])
            forKey: WTPWindowSidebar];
      /* Each window's own state: a spatial window has no path bar whatever
       * the global switch says. */
      [d setObject: WTPBool([viewer respondsToSelector: @selector(isPathBarShown)]
                            && [viewer isPathBarShown])
            forKey: WTPWindowPathBar];
      [d setObject: WTPBool([viewer respondsToSelector: @selector(isStatusBarShown)]
                            && [viewer isStatusBarShown])
            forKey: WTPWindowStatusBar];
      [d setObject: WTPBool(scroll != nil && [scroll hasVerticalScroller]
                            && ![[scroll verticalScroller] isHidden])
            forKey: WTPWindowHasVScroller];
      [d setObject: WTPBool(scroll != nil && [scroll hasHorizontalScroller]
                            && ![[scroll horizontalScroller] isHidden])
            forKey: WTPWindowHasHScroller];
      scroll = [self scrollViewOfWindow: win];
      [d setObject: NSStringFromPoint(scroll != nil ? WTPScrollOffset(scroll) : NSZeroPoint)
            forKey: WTPWindowScrollOffset];
    }
  if (viewer != nil || [kind isEqualToString: WTPKindDesktop])
    {
      id itemView = [self itemViewOfWindow: win];

      [d setObject: ([itemView respondsToSelector: @selector(selectedPaths)]
                       && [itemView selectedPaths] != nil)
                      ? [itemView selectedPaths] : [NSArray array]
            forKey: WTPWindowSelectedPaths];
    }
  return d;
}

- (NSArray *)windows
{
  NSMutableArray *out = [NSMutableArray array];
  NSArray *all = [NSApp windows];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSWindow *win = [all objectAtIndex: i];

      /* A closed window may live on, hidden, for reuse; the user sees only
       * what is on screen or in the Dock. */
      if ([win windowNumber] > 0 && ([win isVisible] || [win isMiniaturized]))
        {
          [out addObject: [self describeWindow: win]];
        }
    }
  return out;
}

/* The scroll view whose document shows a window's items; a column view
 * scrolls per column, so its last listing column stands for it. */
- (NSScrollView *)scrollViewOfWindow:(NSWindow *)win
{
  id itemView = [self itemViewOfWindow: win];

  if ([itemView isKindOfClass: [FSNBrowser class]])
    {
      FSNBrowserColumn *bc = [(FSNBrowser *)itemView lastLoadedColumn];

      return [[bc cmatrix] enclosingScrollView];
    }
  return [itemView enclosingScrollView];
}

/* The rect of a column view cell, in screen coordinates, and whether any of
 * it is in view. */
- (NSString *)frameOfCell:(id)cell inBrowser:(FSNBrowser *)browser visible:(BOOL *)visible
{
  FSNBrowserColumn *bc = [browser lastLoadedColumn];
  NSMatrix *matrix = [bc cmatrix];
  NSInteger row = -1;
  NSInteger col = -1;
  NSRect rect;

  if (![matrix getRow: &row column: &col ofCell: cell])
    {
      return NSStringFromRect(NSZeroRect);
    }
  rect = [matrix cellFrameAtRow: row column: col];
  *visible = !NSIsEmptyRect(NSIntersectionRect(rect, [matrix visibleRect]));
  return WTPScreenRect(matrix, rect);
}

- (NSArray *)itemsInWindow:(NSNumber *)window
{
  NSWindow *win = [self windowNumbered: window];
  id itemView = [self itemViewOfWindow: win];
  NSArray *reps;
  NSArray *selected;
  NSMutableArray *out = [NSMutableArray array];
  NSUInteger i;

  if (itemView == nil || ![itemView respondsToSelector: @selector(reps)])
    {
      return out;
    }
  reps = [itemView reps];
  selected = [itemView respondsToSelector: @selector(selectedPaths)] ? [itemView selectedPaths]
                                                                   : nil;

  for (i = 0; i < [reps count]; i++)
    {
      id rep = [reps objectAtIndex: i];
      FSNode *node = [rep respondsToSelector: @selector(node)] ? [rep node] : nil;
      NSMutableDictionary *d = [NSMutableDictionary dictionary];
      NSString *frame = NSStringFromRect(NSZeroRect);
      NSString *iconFrame = frame;
      NSString *labelFrame = frame;
      BOOL visible = NO;

      if (node == nil)
        {
          continue;
        }
      if ([rep isKindOfClass: [NSView class]])
        {
          NSView *view = rep;

          frame = WTPScreenRect(view, [view bounds]);
          if ([view respondsToSelector: @selector(iconImageRect)])
            {
              iconFrame = WTPScreenRect(view, [(id)view iconImageRect]);
            }
          if ([view respondsToSelector: @selector(labelRect)])
            {
              labelFrame = WTPScreenRect(view, [(id)view labelRect]);
            }
          visible = !NSIsEmptyRect(NSIntersectionRect([view frame], [[view superview] visibleRect]));
        }
      else if ([itemView isKindOfClass: [NSTableView class]])
        {
          NSRect row = [(NSTableView *)itemView rectOfRow: (NSInteger)i];

          frame = WTPScreenRect(itemView, row);
          visible = !NSIsEmptyRect(NSIntersectionRect(row, [itemView visibleRect]));
        }
      else if ([itemView isKindOfClass: [FSNBrowser class]])
        {
          frame = [self frameOfCell: rep inBrowser: itemView visible: &visible];
        }

      [d setObject: [node name] forKey: WTPItemName];
      [d setObject: [node path] forKey: WTPItemPath];
      [d setObject: frame forKey: WTPItemFrame];
      [d setObject: iconFrame forKey: WTPItemIconFrame];
      [d setObject: labelFrame forKey: WTPItemLabelFrame];
      [d setObject: WTPBool([selected containsObject: [node path]]) forKey: WTPItemSelected];
      [d setObject: WTPBool([FSNCutMarker isPathCut: [node path]]) forKey: WTPItemDimmed];
      [d setObject: [NSNumber numberWithInteger:
                                 [rep respondsToSelector: @selector(labelIndex)]
                                   ? [rep labelIndex] : 0]
            forKey: WTPItemLabel];
      [d setObject: WTPBool(NO) forKey: WTPItemEditing];
      [d setObject: WTPBool(visible) forKey: WTPItemVisible];
      [out addObject: d];
    }
  return out;
}

- (NSArray *)columnsInWindow:(NSNumber *)window
{
  NSWindow *win = [self windowNumbered: window];
  id itemView = [self itemViewOfWindow: win];
  NSArray *columns;
  NSMutableArray *out = [NSMutableArray array];
  NSUInteger i;

  if (![itemView isKindOfClass: [FSNBrowser class]])
    {
      return out;
    }
  columns = [itemView valueForKey: @"columns"];
  for (i = 0; i < [columns count]; i++)
    {
      FSNBrowserColumn *col = [columns objectAtIndex: i];
      NSMutableDictionary *d = [NSMutableDictionary dictionary];
      FSNode *shown = [col shownNode];
      FSNode *previewed = [col previewNode];

      /* Empty columns that fill the unused width show nothing. */
      if (shown == nil && previewed == nil)
        {
          continue;
        }
      [d setObject: ([shown ? shown : previewed path]) forKey: WTPColumnPath];
      [d setObject: WTPBool(shown == nil) forKey: WTPColumnPreview];
      [d setObject: WTPScreenRect(col, [col bounds]) forKey: WTPColumnFrame];
      [d setObject: NSStringFromPoint(WTPScrollOffset([[col cmatrix] enclosingScrollView]))
            forKey: WTPColumnScrollOffset];
      [out addObject: d];
    }
  return out;
}

/* English title to the title the menu shows. */
- (NSString *)localized:(NSString *)english
{
  return [[NSBundle mainBundle] localizedStringForKey: english value: english table: nil];
}

/* The menu item an English path names; nil when a part is missing.  An empty
 * path names the main menu itself, answered through *menuOut. */
- (NSMenuItem *)itemForPath:(NSString *)path menu:(NSMenu **)menuOut
{
  NSMenu *menu = [NSApp mainMenu];
  NSMenuItem *found = nil;
  NSArray *parts = [path length] ? [path componentsSeparatedByString: @" > "] : [NSArray array];
  NSUInteger i;

  for (i = 0; i < [parts count]; i++)
    {
      NSString *english = [parts objectAtIndex: i];
      NSString *loc = [self localized: english];
      NSArray *items;
      NSUInteger j;

      if (menu == nil)
        {
          return nil;
        }
      [menu update];
      items = [menu itemArray];
      found = nil;
      for (j = 0; j < [items count]; j++)
        {
          NSMenuItem *item = [items objectAtIndex: j];

          if ([[item title] isEqualToString: english] || [[item title] isEqualToString: loc])
            {
              found = item;
              break;
            }
        }
      if (found == nil)
        {
          return nil;
        }
      menu = [found hasSubmenu] ? [found submenu] : nil;
    }
  if (menuOut != NULL)
    {
      *menuOut = ([parts count] == 0) ? [NSApp mainMenu] : menu;
    }
  return found;
}

- (NSArray *)menuItemsUnder:(NSString *)menuPath
{
  NSMenu *menu = nil;
  NSMutableArray *out = [NSMutableArray array];
  NSArray *items;
  NSUInteger i;

  [self itemForPath: menuPath menu: &menu];
  if (menu == nil)
    {
      return out;
    }
  [menu update];
  items = [menu itemArray];
  for (i = 0; i < [items count]; i++)
    {
      NSMenuItem *item = [items objectAtIndex: i];
      NSMutableDictionary *d = [NSMutableDictionary dictionary];
      NSString *title = [item title];

      if ([item isSeparatorItem])
        {
          continue;
        }
      /* The path is made of English titles, which the localized one only
       * differs from in a localized build; the title is all there is to go by. */
      [d setObject: ([menuPath length] ? [menuPath stringByAppendingFormat: @" > %@", title]
                                       : title)
            forKey: WTPMenuPath];
      [d setObject: title forKey: WTPMenuTitle];
      [d setObject: WTPBool([item isEnabled]) forKey: WTPMenuEnabled];
      [d setObject: [NSNumber numberWithInteger: [item state]] forKey: WTPMenuState];
      [d setObject: ([item keyEquivalent] ? [item keyEquivalent] : @"") forKey: WTPMenuKey];
      [d setObject: [NSNumber numberWithUnsignedInteger: [item keyEquivalentModifierMask]]
            forKey: WTPMenuModifiers];
      [out addObject: d];
    }
  return out;
}

- (NSArray *)dockTiles
{
  Dock *dock = [[[self app] desktopManager] dock];
  NSArray *subs = [dock subviews];
  NSMutableArray *out = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [subs count]; i++)
    {
      id view = [subs objectAtIndex: i];
      NSMutableDictionary *d = [NSMutableDictionary dictionary];

      if (![view isKindOfClass: [DockIcon class]])
        {
          continue;
        }
      [d setObject: ([view labelText] ? [view labelText] : @"") forKey: WTPTileName];
      [d setObject: ([view path] ? [view path] : @"") forKey: WTPTilePath];
      [d setObject: WTPBool([view isLaunched]) forKey: WTPTileRunning];
      [d setObject: WTPScreenRect(view, [view bounds]) forKey: WTPTileFrame];
      [out addObject: d];
    }
  return out;
}

- (NSArray *)operations
{
  id manager = nil;
  NSArray *ops = nil;
  NSMutableArray *out = [NSMutableArray array];
  NSUInteger i;

  @try
    {
      manager = [[self app] valueForKey: @"fileOpsManager"];
      ops = [manager valueForKey: @"fileOperations"];
    }
  @catch (NSException *e)
    {
      return out;
    }

  for (i = 0; i < [ops count]; i++)
    {
      id op = [ops objectAtIndex: i];
      NSMutableDictionary *d = [NSMutableDictionary dictionary];
      NSString *type = [op valueForKey: @"type"];
      double total = [[op valueForKey: @"measuresBytes"] boolValue]
                       ? [[op valueForKey: @"byteTotal"] doubleValue]
                       : [[op valueForKey: @"itemTotal"] doubleValue];
      double done = [[op valueForKey: @"bytesDone"] doubleValue];

      [d setObject: [op valueForKey: @"ref"] forKey: WTPOperationID];
      [d setObject: (type ? type : @"") forKey: WTPOperationType];
      /* Finished operations leave the manager's list, so every listed one runs. */
      [d setObject: @"running" forKey: WTPOperationState];
      [d setObject: [NSNumber numberWithDouble: (total > 0 ? MIN(1.0, done / total) : 0.0)]
            forKey: WTPOperationProgress];
      [out addObject: d];
    }
  return out;
}

- (NSUInteger)wtpVersion
{
  return WTPProtocolVersion;
}

/* Calls deferred by -performSoon:target:argument: that have not run yet. */
static NSMutableArray *WTPSoonCalls = nil;

- (BOOL)isBusy
{
  NSArray *all = [NSApp windows];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSWindow *win = [all objectAtIndex: i];

      if ([win isVisible] && [win viewsNeedDisplay])
        {
          return YES;
        }
    }
  /* A press or other call answered before it ran is still to come. */
  if ([WTPSoonCalls count] > 0)
    {
      return YES;
    }
  return [[[[self app] valueForKey: @"fileOpsManager"] valueForKey: @"fileOperations"] count] > 0;
}

- (NSDictionary *)waitForIdle:(NSTimeInterval)timeout
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];
  /* Not the mode this request arrived in: while a request is served that
   * can be a mode the file operations' connections do not listen in, so an
   * operation's end would wait for this very loop to give up.  Inside a
   * modal session the loop runs that session's mode, as the panel does. */
  NSWindow *modal = [NSApp modalWindow];
  NSString *mode = (modal != nil) ? NSModalPanelRunLoopMode : NSDefaultRunLoopMode;
  int quiet = 0;

  /* Served while the application waits for the answer to a call of its own
   * (an operation thread's, a distributed notification's): that call holds
   * up the work this would wait for. */
  if ([[[NSRunLoop currentRunLoop] currentMode] isEqual: NSConnectionReplyMode])
    {
      return WTPFail(WTPErrorNested);
    }

  /* Slices keep the loop - timers, display, the connection itself - running;
   * idle means several quiet slices in a row, which also covers timers that
   * were due within the next few tens of milliseconds. */
  while ([deadline timeIntervalSinceNow] > 0)
    {
      [[NSRunLoop currentRunLoop] runMode: mode
                               beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
      /* Served inside a modal session that has since been answered: what
       * the answer starts (an operation ending, say) runs only once that
       * session returns, after this request. */
      if (modal != nil && [NSApp modalWindow] != modal)
        {
          return WTPFail(WTPErrorNested);
        }
      if ([self isBusy])
        {
          quiet = 0;
        }
      else if (++quiet >= 3)
        {
          return WTPOK();
        }
    }
  return WTPFail(@"timeout");
}

- (NSDictionary *)openFolder:(NSString *)path newBrowser:(BOOL)newBrowser
{
  BOOL isDir = NO;
  FSNode *node;
  GWViewersManager *manager = [[self app] viewersManager];
  id viewer = nil;

  if (![[NSFileManager defaultManager] fileExistsAtPath: path isDirectory: &isDir] || !isDir)
    {
      return WTPFail(@"not a folder");
    }
  node = [FSNode nodeWithPath: path];
  if (newBrowser)
    {
      viewer = [manager viewerOfType: BROWSING
                            showType: nil
                             forNode: node
                       showSelection: NO
                      closeOldViewer: nil
                            forceNew: YES];
    }
  else
    {
      [manager openNode: node fromViewer: nil asFolder: YES];
      viewer = [manager viewerShowingNode: node];
    }
  if (viewer == nil)
    {
      viewer = [manager viewerShowingNode: node];
    }
  if ([viewer win] == nil)
    {
      return WTPFail(@"no window opened");
    }
  return WTPOKWith(WTPKeyWindow, [NSNumber numberWithInteger: [[viewer win] windowNumber]]);
}

- (NSDictionary *)selectItems:(NSArray *)names inWindow:(NSNumber *)window
{
  NSWindow *win = [self windowNumbered: window];
  id itemView = [self itemViewOfWindow: win];
  id viewer = [self viewerOfWindow: win];
  NSMutableArray *paths = [NSMutableArray array];
  NSArray *reps;
  NSUInteger i;
  NSUInteger j;

  if (itemView == nil)
    {
      return WTPFail(@"no such viewer or desktop window");
    }
  /* Items are named as the window shows them; on the desktop that is the
   * only way to find the root disk and volumes, which are not in its folder. */
  reps = [itemView respondsToSelector: @selector(reps)] ? [itemView reps] : nil;
  for (i = 0; i < [names count]; i++)
    {
      NSString *name = [names objectAtIndex: i];
      NSString *path = nil;

      for (j = 0; j < [reps count]; j++)
        {
          id rep = [reps objectAtIndex: j];

          if ([rep respondsToSelector: @selector(node)] && [[[rep node] name] isEqual: name])
            {
              path = [[rep node] path];
              break;
            }
        }
      if (path == nil && viewer != nil)
        {
          path = [[[viewer shownFolderNode] path] stringByAppendingPathComponent: name];
        }
      if (path != nil)
        {
          [paths addObject: path];
        }
    }
  [win makeKeyAndOrderFront: nil];
  [itemView selectRepsOfPaths: paths];
  return WTPOK();
}

- (NSDictionary *)performMenuItem:(NSString *)menuPath
{
  NSMenuItem *item = [self itemForPath: menuPath menu: NULL];
  NSMutableDictionary *answer;
  BOOL enabled;

  if (item == nil)
    {
      return WTPFail(@"menu item not found");
    }
  [[item menu] update];
  enabled = [item isEnabled];
  answer = [NSMutableDictionary dictionaryWithObject: WTPBool(enabled) forKey: WTPKeyEnabled];
  if (!enabled)
    {
      [answer setObject: WTPBool(NO) forKey: WTPKeyOK];
      [answer setObject: @"menu item is disabled" forKey: WTPKeyError];
      return answer;
    }
  if ([item hasSubmenu])
    {
      [answer setObject: WTPBool(NO) forKey: WTPKeyOK];
      [answer setObject: @"item is a submenu" forKey: WTPKeyError];
      return answer;
    }
  /* As NSMenu does for a click: target if there is one, else the responder
   * chain. */
  [NSApp sendAction: [item action] to: [item target] from: item];
  [answer setObject: WTPBool(YES) forKey: WTPKeyOK];
  return answer;
}

/* One key token to its characters and modifier mask; NO when unknown. */
- (BOOL)parseKey:(NSString *)token
      characters:(NSString **)chars
       modifiers:(NSUInteger *)mods
{
  NSArray *parts = [[token lowercaseString] componentsSeparatedByString: @"+"];
  NSString *name = [parts lastObject];
  NSUInteger i;
  unichar fn = 0;

  *mods = 0;
  for (i = 0; i + 1 < [parts count]; i++)
    {
      NSString *m = [parts objectAtIndex: i];

      if ([m isEqualToString: @"cmd"])
        {
          *mods |= NSCommandKeyMask;
        }
      else if ([m isEqualToString: @"shift"])
        {
          *mods |= NSShiftKeyMask;
        }
      else if ([m isEqualToString: @"alt"])
        {
          *mods |= NSAlternateKeyMask;
        }
      else if ([m isEqualToString: @"ctrl"])
        {
          *mods |= NSControlKeyMask;
        }
      else
        {
          return NO;
        }
    }
  if ([name isEqualToString: @"return"] || [name isEqualToString: @"enter"])
    {
      *chars = @"\r";
    }
  else if ([name isEqualToString: @"escape"] || [name isEqualToString: @"esc"])
    {
      *chars = @"\033";
    }
  else if ([name isEqualToString: @"tab"])
    {
      *chars = @"\t";
    }
  else if ([name isEqualToString: @"space"])
    {
      *chars = @" ";
    }
  else if ([name isEqualToString: @"backspace"])
    {
      *chars = @"\x7f";
    }
  else if ([name isEqualToString: @"delete"])
    {
      fn = NSDeleteFunctionKey;
    }
  else if ([name isEqualToString: @"up"])
    {
      fn = NSUpArrowFunctionKey;
    }
  else if ([name isEqualToString: @"down"])
    {
      fn = NSDownArrowFunctionKey;
    }
  else if ([name isEqualToString: @"left"])
    {
      fn = NSLeftArrowFunctionKey;
    }
  else if ([name isEqualToString: @"right"])
    {
      fn = NSRightArrowFunctionKey;
    }
  else if ([name isEqualToString: @"home"])
    {
      fn = NSHomeFunctionKey;
    }
  else if ([name isEqualToString: @"end"])
    {
      fn = NSEndFunctionKey;
    }
  else if ([name isEqualToString: @"pageup"])
    {
      fn = NSPageUpFunctionKey;
    }
  else if ([name isEqualToString: @"pagedown"])
    {
      fn = NSPageDownFunctionKey;
    }
  else if ([name length] == 1)
    {
      *chars = ((*mods & NSShiftKeyMask) ? [name uppercaseString] : name);
    }
  else
    {
      return NO;
    }
  if (fn != 0)
    {
      *chars = [NSString stringWithCharacters: &fn length: 1];
      *mods |= NSFunctionKeyMask;
    }
  return YES;
}

- (void)postKey:(NSString *)chars modifiers:(NSUInteger)mods window:(NSWindow *)win
{
  NSTimeInterval now = [[NSProcessInfo processInfo] systemUptime];
  int kind;

  for (kind = 0; kind < 2; kind++)
    {
      NSEvent *event = [NSEvent keyEventWithType: (kind == 0 ? NSKeyDown : NSKeyUp)
                                        location: NSZeroPoint
                                   modifierFlags: mods
                                       timestamp: now
                                    windowNumber: [win windowNumber]
                                         context: nil
                                      characters: chars
                     charactersIgnoringModifiers: [chars lowercaseString]
                                       isARepeat: NO
                                         keyCode: 0];

      [NSApp sendEvent: event];
    }
}

- (NSDictionary *)typeKeys:(NSString *)keys inWindow:(NSNumber *)window
{
  NSWindow *win = [self windowNumbered: window];
  NSUInteger i = 0;

  if (win == nil)
    {
      return WTPFail(@"no such window");
    }
  [win makeKeyAndOrderFront: nil];

  while (i < [keys length])
    {
      unichar c = [keys characterAtIndex: i];
      NSString *chars;
      NSUInteger mods;

      if (c == '{')
        {
          NSRange close = [keys rangeOfString: @"}"
                                      options: 0
                                        range: NSMakeRange(i, [keys length] - i)];

          if (close.location == NSNotFound)
            {
              return WTPFail(@"unterminated {");
            }
          if (![self parseKey: [keys substringWithRange:
                                       NSMakeRange(i + 1, close.location - i - 1)]
                   characters: &chars
                    modifiers: &mods])
            {
              return WTPFail(@"unknown key");
            }
          i = close.location + 1;
        }
      else
        {
          chars = [keys substringWithRange: NSMakeRange(i, 1)];
          mods = 0;
          i++;
        }
      [self postKey: chars modifiers: mods window: win];
    }
  return WTPOK();
}

- (NSDictionary *)dragItems:(NSArray *)names
                   inWindow:(NSNumber *)window
                     toPath:(NSString *)destination
                  modifiers:(NSString *)modifiers
{
  NSWindow *win = [self windowNumbered: window];
  id viewer = [self viewerOfWindow: win];
  NSMutableArray *paths = [NSMutableArray array];
  NSArray *mods = [[modifiers lowercaseString] componentsSeparatedByString: @","];
  NSDragOperation op = NSDragOperationMove;
  NSString *operation;
  NSUInteger i;
  BOOL isDir = NO;

  if (viewer == nil)
    {
      return WTPFail(@"no such viewer window");
    }
  /* A drop on a missing path or on a plain file starts a file operation
   * that waits for an answer nobody gives; refuse it as the Finder's
   * drag would, which never offers such a target. */
  if (![[NSFileManager defaultManager] fileExistsAtPath: destination isDirectory: &isDir])
    {
      return WTPFail(@"no such destination");
    }
  if (!isDir)
    {
      return WTPFail(@"destination is not a folder");
    }
  for (i = 0; i < [names count]; i++)
    {
      NSString *path = [[[viewer shownFolderNode] path]
                         stringByAppendingPathComponent: [names objectAtIndex: i]];

      if (![[NSFileManager defaultManager] fileExistsAtPath: path])
        {
          return WTPFail([NSString stringWithFormat: @"no such item %@", [names objectAtIndex: i]]);
        }
      [paths addObject: path];
    }
  if ([mods containsObject: @"alt"])
    {
      op = NSDragOperationCopy;
    }
  else if ([mods containsObject: @"cmd"] || [mods containsObject: @"ctrl"])
    {
      op = NSDragOperationLink;
    }
  /* The drop target's own code (FSNIcon, the list rows) ends in this call;
   * a synthesized mouse drag would need the window server's drag session.
   * It runs after the answer is sent: a merge or replace question raises a
   * modal panel, which a test can answer only if this call has returned. */
  operation = FSNFileOperationForDrop(nil, nil, op);
  [self performSoon: @selector(performDrop:)
              target: self
            argument: FSNDropOperationInfo(operation, paths, destination)];
  return WTPOK();
}

- (void)performDrop:(NSDictionary *)info
{
  [[self app] performFileOperation: info];
}

- (NSDictionary *)setFrame:(NSString *)frame ofWindow:(NSNumber *)window
{
  NSWindow *win = [self windowNumbered: window];

  if (win == nil)
    {
      return WTPFail(@"no such window");
    }
  [win setFrame: NSRectFromString(frame) display: YES];
  return WTPOK();
}

- (NSDictionary *)setViewType:(NSString *)viewType ofWindow:(NSNumber *)window
{
  id viewer = [self viewerOfWindow: [self windowNumbered: window]];
  GWViewType type;

  if (viewer == nil || ![viewer respondsToSelector: @selector(showViewType:)])
    {
      return WTPFail(@"no such browsing viewer window");
    }
  if ([viewType isEqualToString: WTPViewTypeIcon])
    {
      type = GWViewTypeIcon;
    }
  else if ([viewType isEqualToString: WTPViewTypeList])
    {
      type = GWViewTypeList;
    }
  else if ([viewType isEqualToString: WTPViewTypeColumn])
    {
      type = GWViewTypeBrowser;
    }
  else if ([viewType isEqualToString: WTPViewTypeFlow])
    {
      type = GWViewTypeItemFlow;
    }
  else
    {
      return WTPFail(@"unsupported: view type");
    }
  [viewer showViewType: type];
  return WTPOK();
}

- (NSDictionary *)closeWindow:(NSNumber *)window
{
  NSWindow *win = [self windowNumbered: window];

  if (win == nil)
    {
      return WTPFail(@"no such window");
    }
  [win performClose: nil];
  return WTPOK();
}

/* The button titled title among the views under view, or nil. */
static NSButton *WTPButtonTitled(NSView *view, NSString *title)
{
  NSEnumerator *e;
  NSView *sub;

  if ([view isKindOfClass: [NSButton class]] && [[(NSButton *)view title] isEqual: title])
    {
      return (NSButton *)view;
    }
  e = [[view subviews] objectEnumerator];
  while ((sub = [e nextObject]) != nil)
    {
      NSButton *found = WTPButtonTitled(sub, title);

      if (found != nil)
        {
          return found;
        }
    }
  return nil;
}

- (NSDictionary *)pressButton:(NSString *)title inWindow:(NSNumber *)window
{
  NSWindow *win = [self windowNumbered: window];
  NSButton *button;

  if (win == nil)
    {
      return WTPFail(@"no such window");
    }
  button = WTPButtonTitled([win contentView], title);
  if (button == nil)
    {
      return WTPFail([NSString stringWithFormat: @"no button titled %@", title]);
    }
  /* Pressing a modal panel's button ends its session; deferred so the
   * answer to this call goes out first. */
  [self performSoon: @selector(pressButton:) target: self argument: button];
  return WTPOK();
}

/* What -performClick: does, less its highlight: that runs the run loop for
 * a tenth of a second with the button's window as the current graphics
 * context, and the next request served there can close the panel (a sheet
 * goes with its parent viewer), freeing that context under the press. */
- (void)pressButton:(NSButton *)button
{
  if (![button isEnabled])
    {
      return;
    }
  [button setNextState];
  [button sendAction: [button action] to: [button target]];
}

/* The point of a screen point in a window's own coordinates. */
static NSPoint WTPWindowPoint(NSWindow *win, NSPoint screenPoint)
{
  NSRect frame = [win frame];

  return NSMakePoint(screenPoint.x - frame.origin.x, screenPoint.y - frame.origin.y);
}

/* The deepest view of the window at a point in the window's coordinates. */
static NSView *WTPHitView(NSWindow *win, NSPoint windowPoint)
{
  NSView *frameView = [[win contentView] superview];

  return frameView != nil ? [frameView hitTest: windowPoint]
                          : [[win contentView] hitTest: windowPoint];
}

- (NSEvent *)mouseEventOfType:(NSEventType)type
                      atPoint:(NSPoint)point
                       window:(NSWindow *)win
                    modifiers:(NSUInteger)mods
                       clicks:(NSInteger)clicks
{
  static NSInteger number = 5000;

  return [NSEvent mouseEventWithType: type
                            location: point
                       modifierFlags: mods
                           timestamp: [[NSProcessInfo processInfo] systemUptime]
                        windowNumber: [win windowNumber]
                             context: nil
                         eventNumber: number++
                          clickCount: clicks
                            pressure: (type == NSLeftMouseUp ? 0.0 : 1.0)];
}

- (NSDictionary *)mouse:(bycopy NSDictionary *)action inWindow:(NSNumber *)window
{
  NSWindow *win = [self windowNumbered: window];
  NSString *kind = [action objectForKey: WTPMouseKind];
  NSUInteger mods = WTPModifierMask([action objectForKey: WTPMouseModifiers]);
  NSInteger clicks = [action objectForKey: WTPMouseClicks]
                       ? [[action objectForKey: WTPMouseClicks] integerValue] : 1;
  NSPoint from;
  NSPoint to;
  NSView *hit;
  NSEvent *down;
  NSEvent *next;
  int step;
  NSInteger count;

  if (win == nil || [action objectForKey: WTPMousePoint] == nil)
    {
      return WTPFail(@"no such window or no point");
    }
  /* A control-click is the one-button way to a context menu, whose tracking
   * loop would take the answer to this call hostage. */
  if (mods & NSControlKeyMask)
    {
      return WTPFail(@"use contextMenuItemsAtPoint: for the context menu");
    }
  from = WTPWindowPoint(win, NSPointFromString([action objectForKey: WTPMousePoint]));
  to = [action objectForKey: WTPMouseToPoint]
         ? WTPWindowPoint(win, NSPointFromString([action objectForKey: WTPMouseToPoint])) : from;
  hit = WTPHitView(win, from);
  if (![kind isEqualToString: @"click"] && ![kind isEqualToString: @"drag"])
    {
      return WTPFail(@"unknown kind of mouse action");
    }
  /* Dragging an item begins a drag-and-drop session that needs the pointer
   * grab of a real device; only a drag over empty space (a band selection)
   * is a gesture this call can finish. */
  if ([kind isEqualToString: @"drag"]
      && ([hit respondsToSelector: @selector(node)] || [hit isKindOfClass: [NSMatrix class]]
          || [hit isKindOfClass: [NSTableView class]]))
    {
      return WTPFail(@"a drag from an item cannot be synthesized; use dragItems:");
    }

  [win makeKeyAndOrderFront: nil];
  /* Rapid clicks are one gesture whose presses count 1, 2, ...; a drag is a
   * single press. */
  for (count = 1; count <= ([kind isEqualToString: @"click"] ? clicks : 1); count++)
    {
      NSInteger pressCount = [kind isEqualToString: @"click"] ? count : clicks;

      down = [self mouseEventOfType: NSLeftMouseDown atPoint: from window: win modifiers: mods
                             clicks: pressCount];
      /* A view that tracks the button inside its mouseDown: reads the rest
       * of the gesture from the queue, so the rest is queued first. */
      if ([kind isEqualToString: @"drag"])
        {
          for (step = 1; step <= 4; step++)
            {
              NSPoint p = NSMakePoint(from.x + (to.x - from.x) * step / 4.0,
                                      from.y + (to.y - from.y) * step / 4.0);

              [NSApp postEvent: [self mouseEventOfType: NSLeftMouseDragged atPoint: p window: win
                                             modifiers: mods clicks: pressCount]
                       atStart: NO];
            }
        }
      [NSApp postEvent: [self mouseEventOfType: NSLeftMouseUp atPoint: to window: win
                                     modifiers: mods clicks: pressCount]
               atStart: NO];
      [NSApp sendEvent: down];
      /* A view that does not track leaves the rest queued; deliver it now,
       * in order, so the gesture is over when this call answers. */
      while ((next = [NSApp nextEventMatchingMask: (NSLeftMouseUpMask | NSLeftMouseDraggedMask)
                                        untilDate: [NSDate distantPast]
                                           inMode: NSDefaultRunLoopMode
                                          dequeue: YES]) != nil)
        {
          [NSApp sendEvent: next];
        }
    }
  return WTPOK();
}

/* The context menu a right click at a window point opens, built as the
 * click builds it. */
- (NSMenu *)contextMenuAtPoint:(NSString *)point window:(NSWindow *)win
{
  NSPoint where = WTPWindowPoint(win, NSPointFromString(point));
  NSMenu *menu;

  [win makeKeyAndOrderFront: nil];
  menu = [WTPHitView(win, where) menuForEvent: [self mouseEventOfType: NSRightMouseDown
                                                              atPoint: where
                                                               window: win
                                                            modifiers: 0
                                                               clicks: 1]];
  [menu update];
  return menu;
}

- (NSArray *)contextMenuItemsAtPoint:(NSString *)point inWindow:(NSNumber *)window
{
  NSWindow *win = [self windowNumbered: window];
  NSMutableArray *out = [NSMutableArray array];
  NSArray *items;
  NSUInteger i;

  if (win == nil)
    {
      return out;
    }
  items = [[self contextMenuAtPoint: point window: win] itemArray];
  for (i = 0; i < [items count]; i++)
    {
      NSMenuItem *item = [items objectAtIndex: i];

      if ([item isSeparatorItem])
        {
          continue;
        }
      [out addObject: [NSDictionary dictionaryWithObjectsAndKeys:
                                      [item title], WTPMenuPath, [item title], WTPMenuTitle,
                                      WTPBool([item isEnabled]), WTPMenuEnabled,
                                      [NSNumber numberWithInteger: [item state]], WTPMenuState,
                                      [item keyEquivalent], WTPMenuKey,
                                      [NSNumber numberWithUnsignedInteger:
                                                  [item keyEquivalentModifierMask]],
                                      WTPMenuModifiers, nil]];
    }
  return out;
}

/* Runs target's selector once the current request has been answered, in
 * the default or a modal panel's mode, whichever the loop runs next.  The
 * request is scheduled in both modes, and GNUstep can fire it once per
 * mode: a modal panel the selector opens would run it a second time, so
 * each call runs only while it is still pending. */
- (void)performSoon:(SEL)selector target:(id)target argument:(id)argument
{
  NSArray *call = [NSArray arrayWithObjects: target, NSStringFromSelector(selector),
                           argument, nil];

  if (WTPSoonCalls == nil)
    {
      WTPSoonCalls = [NSMutableArray new];
    }
  [WTPSoonCalls addObject: call];
  [self performSelector: @selector(runSoon:)
             withObject: call
             afterDelay: 0.0
                inModes: [NSArray arrayWithObjects: NSDefaultRunLoopMode,
                                  NSModalPanelRunLoopMode, nil]];
}

- (void)runSoon:(NSArray *)call
{
  NSUInteger index = [WTPSoonCalls indexOfObjectIdenticalTo: call];
  id target = [call objectAtIndex: 0];
  SEL selector = NSSelectorFromString([call objectAtIndex: 1]);
  id argument = [call count] > 2 ? [call objectAtIndex: 2] : nil;

  if (index == NSNotFound)
    {
      return;
    }
  /* The array keeps the call alive while it runs. */
  RETAIN(call);
  [WTPSoonCalls removeObjectAtIndex: index];
  [target performSelector: selector withObject: argument];
  RELEASE(call);
  /* A modal session notices that it was stopped only once its loop takes
   * an event, and a call from a timer is none: without one, a panel the
   * call answered would stay up until the next real event arrives. */
  [NSApp postEvent: [NSEvent otherEventWithType: NSApplicationDefined
                                       location: NSZeroPoint
                                  modifierFlags: 0
                                      timestamp: 0
                                   windowNumber: 0
                                        context: nil
                                        subtype: 0
                                          data1: 0
                                          data2: 0]
           atStart: NO];
}

- (void)fireMenuItem:(NSMenuItem *)item
{
  [NSApp sendAction: [item action] to: [item target] from: item];
}

- (NSDictionary *)performContextMenuItem:(NSString *)title
                                 atPoint:(NSString *)point
                                inWindow:(NSNumber *)window
{
  NSWindow *win = [self windowNumbered: window];
  NSMenu *menu = win != nil ? [self contextMenuAtPoint: point window: win] : nil;
  NSMenuItem *item = nil;
  NSUInteger i;

  for (i = 0; i < [[menu itemArray] count]; i++)
    {
      if ([[[[menu itemArray] objectAtIndex: i] title] isEqual: title])
        {
          item = [[menu itemArray] objectAtIndex: i];
        }
    }
  if (item == nil)
    {
      return WTPFail(@"no such context menu item");
    }
  if (![item isEnabled] || [item hasSubmenu])
    {
      return WTPFail(@"menu item is disabled or a submenu");
    }
  /* After the answer: the command may raise a modal question. */
  [self performSoon: @selector(fireMenuItem:) target: self argument: item];
  return WTPOK();
}

- (NSDictionary *)scrollWindow:(NSNumber *)window toOffset:(NSString *)offset
{
  NSWindow *win = [self windowNumbered: window];
  NSScrollView *scroll = [self scrollViewOfWindow: win];
  NSView *doc = [scroll documentView];
  NSPoint top = NSPointFromString(offset);
  NSPoint origin = top;
  NSClipView *clip = [scroll contentView];

  if (scroll == nil)
    {
      return WTPFail(@"no scrolling items in that window");
    }
  /* The offset is of the top left corner, y down; a document that is not
   * flipped counts its y from the bottom. */
  if (![doc isFlipped])
    {
      origin.y = NSMaxY([doc bounds]) - top.y - NSHeight([scroll documentVisibleRect]);
    }
  [clip scrollToPoint: [clip constrainScrollPoint: origin]];
  [scroll reflectScrolledClipView: clip];
  return WTPOK();
}

- (NSDictionary *)dropPayload:(bycopy NSDictionary *)payload
                     inWindow:(NSNumber *)window
                      atPoint:(NSString *)point
{
  NSWindow *win = [self windowNumbered: window];
  id itemView = [self itemViewOfWindow: win];
  NSPasteboard *pb;
  NSString *op = [payload objectForKey: WTPDropOperation];
  NSDragOperation mask = [op isEqual: @"copy"] ? NSDragOperationCopy
                           : ([op isEqual: @"link"] ? NSDragOperationLink : NSDragOperationEvery);
  NSPoint where;
  NSView *target;
  WTPDraggingInfo *info;
  NSArray *paths = [payload objectForKey: WTPDropPaths];
  BOOL taken;

  if (win == nil || itemView == nil)
    {
      return WTPFail(@"no such viewer or desktop window");
    }
  if ([point length] > 0)
    {
      where = WTPWindowPoint(win, NSPointFromString(point));
    }
  else
    {
      NSRect visible = [itemView visibleRect];

      where = [itemView convertPoint: NSMakePoint(NSMidX(visible), NSMidY(visible)) toView: nil];
    }
  /* A target that is not an item takes the drop for the whole view. */
  target = WTPHitView(win, where);
  while (target != nil && ![target respondsToSelector: @selector(draggingEntered:)])
    {
      target = [target superview];
    }
  if (target == nil)
    {
      return WTPFail(@"nothing there takes drops");
    }

  /* A private pasteboard: the drop must not touch the user's clipboard. */
  pb = [NSPasteboard pasteboardWithUniqueName];
  if ([paths count] > 0)
    {
      [pb declareTypes: [NSArray arrayWithObject: NSFilenamesPboardType] owner: nil];
      [pb setPropertyList: paths forType: NSFilenamesPboardType];
    }
  else if ([payload objectForKey: WTPDropURL] != nil)
    {
      NSURL *url = [NSURL URLWithString: [payload objectForKey: WTPDropURL]];

      [pb declareTypes: [NSArray arrayWithObjects: NSURLPboardType, NSStringPboardType, nil]
                 owner: nil];
      [url writeToPasteboard: pb];
      [pb setString: [payload objectForKey: WTPDropURL] forType: NSStringPboardType];
    }
  else if ([payload objectForKey: WTPDropText] != nil)
    {
      [pb declareTypes: [NSArray arrayWithObject: NSStringPboardType] owner: nil];
      [pb setString: [payload objectForKey: WTPDropText] forType: NSStringPboardType];
    }
  else
    {
      return WTPFail(@"empty payload");
    }
  info = [[[WTPDraggingInfo alloc] initWithPasteboard: pb location: where window: win mask: mask]
           autorelease];

  if ([(id)target draggingEntered: info] == NSDragOperationNone)
    {
      [(id)target draggingExited: info];
      return WTPFail(@"the target refused the drag");
    }
  taken = [(id)target prepareForDragOperation: info] && [(id)target performDragOperation: info];
  if (taken)
    {
      [(id)target concludeDragOperation: info];
      return WTPOK();
    }
  [(id)target draggingExited: info];
  return WTPFail(@"the target refused the drop");
}

- (NSArray *)toolbarItemsInWindow:(NSNumber *)window
{
  NSWindow *win = [self windowNumbered: window];
  NSToolbar *toolbar = [win toolbar];
  NSArray *items;
  NSMutableArray *out = [NSMutableArray array];
  NSUInteger i;

  if (toolbar == nil)
    {
      return out;
    }
  [toolbar validateVisibleItems];
  items = [toolbar visibleItems];
  for (i = 0; i < [items count]; i++)
    {
      NSToolbarItem *item = [items objectAtIndex: i];
      NSView *view = [item view];

      [out addObject: [NSDictionary dictionaryWithObjectsAndKeys:
                                      ([item label] ? [item label] : @""), WTPToolbarLabel,
                                      WTPBool([item isEnabled]), WTPToolbarEnabled,
                                      (view != nil ? WTPScreenRect(view, [view bounds])
                                                   : NSStringFromRect(NSZeroRect)),
                                      WTPToolbarFrame, nil]];
    }
  return out;
}

- (NSDictionary *)typeIntoSearchField:(NSString *)text inWindow:(NSNumber *)window
{
  NSWindow *win = [self windowNumbered: window];
  NSArray *items = [[win toolbar] visibleItems];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSView *view = [[items objectAtIndex: i] view];

      if ([view isKindOfClass: [NSSearchField class]])
        {
          NSSearchField *field = (NSSearchField *)view;

          [win makeKeyAndOrderFront: nil];
          [win makeFirstResponder: field];
          [field setStringValue: text];
          /* The field sends its action as the user's typing would. */
          [field sendAction: [field action] to: [field target]];
          return WTPOK();
        }
    }
  return WTPFail(@"no search field in the toolbar");
}

- (NSDictionary *)setViewOption:(NSString *)option toValue:(bycopy id)value ofWindow:(NSNumber *)window
{
  id viewer = [self viewerOfWindow: [self windowNumbered: window]];
  GWViewOptionsPanel *panel = [GWViewOptionsPanel sharedPanel];
  NSPopUpButton *backgroundPopUp;
  NSDictionary *columnButtons;
  NSString *columnId;

  if (viewer == nil)
    {
      return WTPFail(@"no such viewer window");
    }
  /* Through the panel's own controls, so what the user's choice does is
   * what the test sees: the view, the folder's record on disk. */
  [panel panel];
  [panel showForViewer: viewer];
  if ([option isEqualToString: @"backgroundPicture"])
    {
      NSString *picture = value;

      backgroundPopUp = [panel valueForKey: @"backgroundPopUp"];
      if (![self viewerOfWindow: [self windowNumbered: window]] || backgroundPopUp == nil
          || [[panel valueForKey: @"iconPane"] isHidden])
        {
          return WTPFail(@"the window does not show icons");
        }
      if ([picture length] > 0)
        {
          [(GWViewOptionsModel *)[panel valueForKey: @"model"] setBackgroundImagePath: picture];
          [backgroundPopUp selectItemAtIndex: DSStoreBackgroundPicture];
        }
      else
        {
          [backgroundPopUp selectItemAtIndex: DSStoreBackgroundDefault];
        }
      [panel performSelector: @selector(controlsChanged:)
           withObject: [panel valueForKey: @"pictureWell"]];
      [panel performSelector: @selector(saveChanges)];
      return WTPOK();
    }
  if ([option isEqualToString: @"listColumns"])
    {
      columnButtons = [panel valueForKey: @"columnButtons"];
      if ([[panel valueForKey: @"listPane"] isHidden])
        {
          return WTPFail(@"the window does not show a list");
        }
      for (columnId in columnButtons)
        {
          [[columnButtons objectForKey: columnId]
            setState: [value containsObject: columnId] ? NSOnState : NSOffState];
        }
      [panel performSelector: @selector(controlsChanged:) withObject: nil];
      return WTPOK();
    }
  return WTPFail(@"unknown view option");
}

@end

void WTPStartServer(void)
{
  static NSConnection *connection = nil;
  static WTPServer *server = nil;

  if (connection != nil)
    {
      return;
    }
  server = [WTPServer new];
  connection = [[NSConnection alloc] init];
  [connection setRootObject: server];
  /* A test must reach the app while an alert or sheet runs its modal
   * session, or the first panel would wedge every later call. */
  [connection addRequestMode: NSModalPanelRunLoopMode];
  if (![connection registerName: WTPConnectionName])
    {
      NSLog(@"WTP: could not register %@", WTPConnectionName);
    }
}
