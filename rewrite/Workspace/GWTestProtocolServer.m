/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWTestProtocolServer.h"
#import "GWAppDelegate.h"
#import "GWCommandTable.h"
#import "GWDesktopWindowController.h"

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

- (NSWindow *)windowNumbered:(NSNumber *)number
{
  GWViewerWindowController *viewer = [self viewerNumbered:number];
  if (viewer != nil) {
    return [viewer window];
  }
  NSWindow *desktop = [[_delegate desktop] window];
  if ([[NSNumber numberWithInteger:[desktop windowNumber]] isEqual:number]) {
    return desktop;
  }
  return nil;
}

static NSNumber *NumberOf(NSWindow *window)
{
  return [NSNumber numberWithInteger:[window windowNumber]];
}

#pragma mark - Queries

- (NSUInteger)wtpVersion
{
  return WTPProtocolVersion;
}

- (BOOL)needsDisplay
{
  for (GWViewerWindowController *viewer in [_delegate viewers]) {
    NSWindow *window = [viewer window];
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
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];
  /* Changes reach the views through timers of the folder model (0.05 s)
   * and the event stream; a quiet spell longer than both means settled. */
  const NSTimeInterval quiet = 0.2;
  while ([deadline timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.03]];
    BOOL settled = ![self needsDisplay];
    for (GWViewerWindowController *viewer in [_delegate viewers]) {
      if (-[viewer.lastActivity timeIntervalSinceNow] < quiet) {
        settled = NO;
      }
    }
    if (settled) {
      return WTPOK();
    }
  }
  return WTPFail(@"timed out waiting for idle");
}

- (NSDictionary *)describeWindow:(NSWindow *)window viewer:(GWViewerWindowController *)viewer
{
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  NSScrollView *scroll = [viewer activeScrollView];
  [d setObject:NumberOf(window) forKey:WTPWindowNumber];
  [d setObject:viewer != nil ? WTPKindViewer : WTPKindDesktop forKey:WTPWindowKind];
  [d setObject:[window title] ?: @"" forKey:WTPWindowTitle];
  [d setObject:NSStringFromRect([window frame]) forKey:WTPWindowFrame];
  [d setObject:@(NO) forKey:WTPWindowSpatial];
  [d setObject:@([window isKeyWindow]) forKey:WTPWindowKey];
  [d setObject:@([window isMainWindow]) forKey:WTPWindowMain];
  [d setObject:@(NO) forKey:WTPWindowModal];
  [d setObject:@([window isVisible]) forKey:WTPWindowVisible];
  [d setObject:@(NO) forKey:WTPWindowFullScreen];
  [d setObject:@(NO) forKey:WTPWindowToolbar];
  [d setObject:@(NO) forKey:WTPWindowSidebar];
  [d setObject:@(NO) forKey:WTPWindowPathBar];
  [d setObject:@(NO) forKey:WTPWindowStatusBar];
  [d setObject:@(scroll != nil && [scroll hasVerticalScroller]) forKey:WTPWindowHasVScroller];
  [d setObject:@(scroll != nil && [scroll hasHorizontalScroller]) forKey:WTPWindowHasHScroller];
  [d setObject:[viewer selectedPaths] ?: @[] forKey:WTPWindowSelectedPaths];
  if (viewer != nil) {
    [d setObject:viewer.path forKey:WTPWindowPath];
    [d setObject:[viewer viewTypeName] forKey:WTPWindowViewType];
    [d setObject:NSStringFromPoint([[viewer layoutView] visibleRect].origin)
          forKey:WTPWindowScrollOffset];
  }
  return d;
}

- (NSArray *)windows
{
  NSMutableArray *all = [NSMutableArray array];
  NSWindow *desktop = [[_delegate desktop] window];
  if (desktop != nil) {
    [all addObject:[self describeWindow:desktop viewer:nil]];
  }
  for (GWViewerWindowController *viewer in [_delegate viewers]) {
    [all addObject:[self describeWindow:[viewer window] viewer:viewer]];
  }
  return all;
}

- (NSArray *)itemsInWindow:(NSNumber *)window
{
  window = Plain(window);
  GWViewerWindowController *viewer = [self viewerNumbered:window];
  NSMutableArray *result = [NSMutableArray array];
  NSArray *items = [viewer items];
  for (NSUInteger i = 0; i < [items count]; i++) {
    GWItem *item = [items objectAtIndex:i];
    [result addObject:@{
      WTPItemName : item.name,
      WTPItemPath : item.path,
      WTPItemFrame : NSStringFromRect([viewer screenRectOfPart:GWItemPartWhole forItemAtIndex:i]),
      WTPItemIconFrame :
          NSStringFromRect([viewer screenRectOfPart:GWItemPartIcon forItemAtIndex:i]),
      WTPItemLabelFrame :
          NSStringFromRect([viewer screenRectOfPart:GWItemPartLabel forItemAtIndex:i]),
      WTPItemSelected : @([viewer layoutItemIsSelected:item]),
      WTPItemDimmed : @(item.cut),
      WTPItemLabel : @((int)item.label),
      WTPItemEditing : @NO,
      WTPItemVisible : @([viewer itemAtIndexIsVisible:i])
    }];
  }
  return result;
}

- (NSArray *)dockTiles
{
  return @[];
}

- (NSArray *)operations
{
  return @[];
}

- (NSArray *)columnsInWindow:(NSNumber *)window
{
  return @[];
}

- (NSArray *)toolbarItemsInWindow:(NSNumber *)window
{
  return @[];
}

#pragma mark - Menus

/* The viewer a window command acts on, or the delegate when there is none
 * and the command belongs to the application. */
- (id)targetForAction:(SEL)action
{
  GWViewerWindowController *viewer = [_delegate activeViewer];
  if (viewer != nil && [viewer respondsToSelector:action]) {
    return viewer;
  }
  if ([NSApp respondsToSelector:action]) {
    return NSApp;
  }
  return nil;
}

- (BOOL)validateItem:(NSMenuItem *)item
{
  if ([item hasSubmenu]) {
    return YES;
  }
  id target = [self targetForAction:[item action]];
  if (target == nil) {
    return NO;
  }
  if ([target respondsToSelector:@selector(validateMenuItem:)]) {
    return [target validateMenuItem:item];
  }
  return YES;
}

- (NSArray *)menuItemsUnder:(NSString *)menuPath
{
  menuPath = Plain(menuPath);
  NSMenu *menu = [NSApp mainMenu];
  if ([menuPath length] > 0) {
    menu = [[GWCommandTable menuItemAtPath:menuPath] submenu];
  }
  NSMutableArray *result = [NSMutableArray array];
  for (NSMenuItem *item in [menu itemArray]) {
    if ([item isSeparatorItem]) {
      continue;
    }
    NSString *path = [menuPath length] > 0
                         ? [[menuPath stringByAppendingString:@" > "] stringByAppendingString:[item title]]
                         : [item title];
    [result addObject:@{
      WTPMenuPath : path,
      WTPMenuTitle : [item title],
      WTPMenuEnabled : @([self validateItem:item]),
      WTPMenuState : @((int)[item state]),
      WTPMenuKey : [item keyEquivalent] ?: @"",
      WTPMenuModifiers : @((unsigned long)[item keyEquivalentModifierMask])
    }];
  }
  return result;
}

- (NSDictionary *)performMenuItem:(NSString *)menuPath
{
  menuPath = Plain(menuPath);
  NSMenuItem *item = [GWCommandTable menuItemAtPath:menuPath];
  if (item == nil || [item hasSubmenu]) {
    return WTPFail([NSString stringWithFormat:@"no menu item %@", menuPath]);
  }
  BOOL enabled = [self validateItem:item];
  if (enabled) {
    id target = [self targetForAction:[item action]];
    [NSApp sendAction:[item action] to:target from:item];
  }
  return @{WTPKeyOK : @YES, WTPKeyEnabled : @(enabled)};
}

#pragma mark - Commands

- (NSDictionary *)openFolder:(NSString *)path newBrowser:(BOOL)newBrowser
{
  path = Plain(path);
  BOOL isFolder = NO;
  if (![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isFolder]) {
    return WTPFail(@"no such folder");
  }
  if (!isFolder) {
    return WTPFail(@"not a folder");
  }
  GWViewerWindowController *viewer = [_delegate openFolderAtPath:path];
  return @{WTPKeyOK : @YES, WTPKeyWindow : NumberOf([viewer window])};
}

- (NSDictionary *)selectItems:(NSArray *)names inWindow:(NSNumber *)window
{
  names = Plain(names);
  window = Plain(window);
  GWViewerWindowController *viewer = [self viewerNumbered:window];
  if (viewer == nil) {
    return WTPFail(@"no such viewer window");
  }
  [[viewer window] makeKeyAndOrderFront:nil];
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
      @"delete" : @"\x7f",
      @"backspace" : @"\x7f",
      @"up" : [NSString stringWithFormat:@"%C", (unichar)NSUpArrowFunctionKey],
      @"down" : [NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey],
      @"left" : [NSString stringWithFormat:@"%C", (unichar)NSLeftArrowFunctionKey],
      @"right" : [NSString stringWithFormat:@"%C", (unichar)NSRightArrowFunctionKey]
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
    } else if ([name isEqualToString:@"alt"]) {
      mask |= NSAlternateKeyMask;
    } else if ([name isEqualToString:@"ctrl"]) {
      mask |= NSControlKeyMask;
    } else if ([name isEqualToString:@"shift"]) {
      mask |= NSShiftKeyMask;
    }
  }
  return mask;
}

- (void)deliverKey:(NSString *)characters modifiers:(NSUInteger)flags toWindow:(NSWindow *)window
{
  NSEvent *event = [NSEvent keyEventWithType:NSKeyDown
                                    location:NSZeroPoint
                               modifierFlags:flags
                                   timestamp:[[NSProcessInfo processInfo] systemUptime]
                                windowNumber:[window windowNumber]
                                     context:[NSGraphicsContext currentContext]
                                  characters:characters
                 charactersIgnoringModifiers:[characters lowercaseString]
                                   isARepeat:NO
                                     keyCode:0];
  /* A command key goes through the menu as the window would send it; the
   * window may not be key yet under a window manager that is still
   * moving focus, so do not rely on NSApp's key window. */
  if ((flags & NSCommandKeyMask) != 0) {
    if (![window performKeyEquivalent:event]) {
      [[NSApp mainMenu] performKeyEquivalent:event];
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
  if (viewer != nil) {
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
    } else {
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
  for (NSString *name in names) {
    BOOL found = NO;
    for (GWItem *item in [viewer items]) {
      found = found || [item.displayName isEqualToString:name] || [item.name isEqualToString:name];
    }
    if (!found) {
      return WTPFail([NSString stringWithFormat:@"no item named %@", name]);
    }
  }
  /* The target is judged as a drop would judge it. */
  BOOL isFolder = NO;
  if (![[NSFileManager defaultManager] fileExistsAtPath:destination isDirectory:&isFolder]) {
    return WTPFail(@"the destination does not exist");
  }
  if (!isFolder) {
    return WTPFail(@"the destination is not a folder");
  }
  return WTPFail(@"not implemented");
}

- (NSDictionary *)setFrame:(NSString *)frame ofWindow:(NSNumber *)window
{
  frame = Plain(frame);
  window = Plain(window);
  NSWindow *target = [self windowNumbered:window];
  if (target == nil) {
    return WTPFail(@"no such window");
  }
  [target setFrame:NSRectFromString(frame) display:YES];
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
    return WTPFail(@"not implemented");
  }
  return WTPOK();
}

- (NSDictionary *)closeWindow:(NSNumber *)window
{
  window = Plain(window);
  GWViewerWindowController *viewer = [self viewerNumbered:window];
  if (viewer == nil) {
    return WTPFail(@"no such viewer window");
  }
  [[viewer window] close];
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

- (NSDictionary *)pressButton:(NSString *)title inWindow:(NSNumber *)window
{
  title = Plain(title);
  window = Plain(window);
  NSWindow *target = [self windowNumbered:window];
  NSButton *button = [self buttonTitled:title inView:[target contentView]];
  if (button == nil) {
    return WTPFail([NSString stringWithFormat:@"no button titled %@", title]);
  }
  /* After the answer, as the window may be a modal question whose session
   * would otherwise keep this request from returning. */
  [button performSelector:@selector(performClick:) withObject:nil afterDelay:0];
  return WTPOK();
}

- (NSDictionary *)typeIntoSearchField:(NSString *)text inWindow:(NSNumber *)window
{
  return WTPFail(@"not implemented");
}

- (NSDictionary *)mouse:(bycopy NSDictionary *)action inWindow:(NSNumber *)window
{
  return WTPFail(@"not implemented");
}

- (NSArray *)contextMenuItemsAtPoint:(NSString *)point inWindow:(NSNumber *)window
{
  return @[];
}

- (NSDictionary *)performContextMenuItem:(NSString *)title
                                 atPoint:(NSString *)point
                                inWindow:(NSNumber *)window
{
  return WTPFail(@"not implemented");
}

- (NSDictionary *)scrollWindow:(NSNumber *)window toOffset:(NSString *)offset
{
  window = Plain(window);
  offset = Plain(offset);
  GWViewerWindowController *viewer = [self viewerNumbered:window];
  if (viewer == nil) {
    return WTPFail(@"no such viewer window");
  }
  [viewer scrollToOffset:NSPointFromString(offset)];
  return WTPOK();
}

- (NSDictionary *)dropPayload:(bycopy NSDictionary *)payload
                     inWindow:(NSNumber *)window
                      atPoint:(NSString *)point
{
  return WTPFail(@"not implemented");
}

- (NSDictionary *)setViewOption:(NSString *)option toValue:(bycopy id)value ofWindow:(NSNumber *)window
{
  return WTPFail(@"not implemented");
}

@end
