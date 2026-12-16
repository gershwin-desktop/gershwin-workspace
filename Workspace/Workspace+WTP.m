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

- (NSArray *)itemsInWindow:(NSNumber *)window
{
  NSWindow *win = [self windowNumbered: window];
  id viewer = [self viewerOfWindow: win];
  id itemView = [self itemViewOfViewer: viewer];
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
  return [[[[self app] valueForKey: @"fileOpsManager"] valueForKey: @"fileOperations"] count] > 0;
}

- (NSDictionary *)waitForIdle:(NSTimeInterval)timeout
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];
  /* Inside a modal session the loop must keep running that session's mode. */
  NSString *mode = [[NSRunLoop currentRunLoop] currentMode];
  int quiet = 0;

  if (mode == nil)
    {
      mode = NSDefaultRunLoopMode;
    }

  /* Slices keep the loop - timers, display, the connection itself - running;
   * idle means several quiet slices in a row, which also covers timers that
   * were due within the next few tens of milliseconds. */
  while ([deadline timeIntervalSinceNow] > 0)
    {
      [[NSRunLoop currentRunLoop] runMode: mode
                               beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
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
  id viewer = [self viewerOfWindow: win];
  id itemView = [self itemViewOfViewer: viewer];
  NSMutableArray *paths = [NSMutableArray array];
  FSNode *folder;
  NSUInteger i;

  if (viewer == nil || itemView == nil)
    {
      return WTPFail(@"no such viewer window");
    }
  folder = [viewer shownFolderNode];
  for (i = 0; i < [names count]; i++)
    {
      [paths addObject: [[folder path] stringByAppendingPathComponent: [names objectAtIndex: i]]];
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

  if (viewer == nil)
    {
      return WTPFail(@"no such viewer window");
    }
  for (i = 0; i < [names count]; i++)
    {
      [paths addObject: [[[viewer shownFolderNode] path]
                          stringByAppendingPathComponent: [names objectAtIndex: i]]];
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
   * a synthesized mouse drag would need the window server's drag session. */
  operation = FSNFileOperationForDrop(nil, nil, op);
  [[self app] performFileOperation: FSNDropOperationInfo(operation, paths, destination)];
  return WTPOK();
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
  [button performSelector: @selector(performClick:)
               withObject: nil
               afterDelay: 0.0
                  inModes: [NSArray arrayWithObjects: NSDefaultRunLoopMode,
                                    NSModalPanelRunLoopMode, nil]];
  return WTPOK();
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
