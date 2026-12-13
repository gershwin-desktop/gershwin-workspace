/* t_DockStackPointer.m - a click anywhere outside a Dock stack puts it away.
 *
 * A stack shown from the Dock - a fan, a grid or a list - is put away by a
 * click outside it, even one into another application's window, which
 * Workspace does not otherwise hear of.  While the stack is up Workspace
 * holds the pointer, so every click comes to it; a click outside goes no
 * further than putting the stack away, and one inside reaches the stack.
 * The pointer is let go of with the stack.
 *
 * Compiles DockStack.m in-process, so the real DockStackWindow and
 * -showWithEvent: run.  Whether the pointer is held is asked of the X
 * server from a second connection, as another application would find it:
 * it cannot take the pointer while Workspace holds it.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#include <X11/Xlib.h>
#import "Testing.h"
#include "../../Workspace/Desktop/Dock/DockStack.m"

#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wprotocol"

/* DockStack opens what is chosen through it; nothing is chosen here. */
@implementation Workspace
+ (Workspace *)gworkspace
{
  return nil;
}
@end

/* What DockStack asks of the folder's icon in the Dock, and of the Dock. */
@interface StackTestIcon : NSView
{
  NSString *path;
}
- (id)initWithPath:(NSString *)aPath;
- (NSString *)path;
- (DockStackSort)stackSort;
- (DockStackViewStyle)stackViewStyle;
- (id)dock;
- (DockPosition)position;
@end

@implementation StackTestIcon
- (id)initWithPath:(NSString *)aPath
{
  self = [super initWithFrame: NSMakeRect(0, 0, 64, 64)];
  if (self != nil)
    ASSIGN (path, aPath);
  return self;
}
- (void)dealloc
{
  RELEASE (path);
  [super dealloc];
}
- (NSString *)path
{
  return path;
}
- (DockStackSort)stackSort
{
  return DockStackSortName;
}
- (DockStackViewStyle)stackViewStyle
{
  return DockStackViewList;
}
- (id)dock
{
  return self;
}
- (DockPosition)position
{
  return DockPositionBottom;
}
@end

/* Counts the clicks that reach the stack's own view. */
@interface StackTestContent : NSView
{
@public
  int presses;
}
@end

@implementation StackTestContent
- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
  return YES;
}
- (void)mouseDown:(NSEvent *)event
{
  presses++;
}
@end

@interface DockStack (PointerTest)
- (void)setTestWindow:(NSWindow *)aWindow;
@end

@implementation DockStack (PointerTest)
- (void)setTestWindow:(NSWindow *)aWindow
{
  ASSIGN (window, aWindow);
}
@end

static Display *otherClient = NULL;

/* Whether another application finds the pointer taken.  What Workspace
 * asked of the X server is sent first, as its run loop would. */
static BOOL pointerIsHeld(void)
{
  int r;

  XFlush((Display *)[GSCurrentServer() serverDevice]);
  r = XGrabPointer(otherClient, DefaultRootWindow(otherClient), False,
                   ButtonPressMask, GrabModeAsync, GrabModeAsync,
                   None, None, CurrentTime);
  if (r == GrabSuccess)
    {
      XUngrabPointer(otherClient, CurrentTime);
      XSync(otherClient, False);
    }
  return r == AlreadyGrabbed;
}

static DockStackWindow *shownStackWindow(StackTestContent **content)
{
  DockStackWindow *w = [[DockStackWindow alloc] initWithContentRect: NSMakeRect(200, 200, 160, 120)
                                                          styleMask: NSBorderlessWindowMask
                                                            backing: NSBackingStoreBuffered
                                                              defer: NO];
  StackTestContent *view = AUTORELEASE ([[StackTestContent alloc]
                                          initWithFrame: NSMakeRect(0, 0, 160, 120)]);

  [w setReleasedWhenClosed: NO];
  [w setContentView: view];
  [w orderFront: nil];
  [w display];
  if (content != NULL)
    *content = view;
  return AUTORELEASE (w);
}

static NSEvent *mouseEvent(NSEventType type, NSPoint where, NSWindow *w)
{
  return [NSEvent mouseEventWithType: type
                            location: where
                       modifierFlags: 0
                           timestamp: 0
                        windowNumber: [w windowNumber]
                             context: nil
                         eventNumber: 0
                          clickCount: 1
                            pressure: 1.0];
}

/* A stack shown on w, as -toggleForIcon:event: leaves it. */
static void showStackOn(NSWindow *w, StackTestIcon *icon)
{
  DockStack *stack = [[DockStack alloc] initWithIcon: (DockIcon *)icon];

  [stack setTestWindow: w];
  shownStack = stack;
}

static BOOL heldWhileTracking = NO;

@interface ListTrackingWatcher : NSObject
@end

@implementation ListTrackingWatcher
- (void)menuBeganTracking:(NSNotification *)note
{
  heldWhileTracking = pointerIsHeld();
}
@end

int main(void)
{
  CREATE_AUTORELEASE_POOL(arp);
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
                        [NSString stringWithFormat: @"t_DockStackPointer-%d",
                                  [[NSProcessInfo processInfo] processIdentifier]]];
  StackTestIcon *icon;
  NSWindow *dockWindow;
  DockStackWindow *w;
  StackTestContent *content;
  BOOL held;
  BOOL shown;
  int presses;

  [NSApplication sharedApplication];
  otherClient = XOpenDisplay(NULL);
  if (otherClient == NULL)
    {
      NSLog(@"t_DockStackPointer: no X display");
      return 1;
    }

  /* Outside the sets, which drain their own autorelease pools. */
  icon = AUTORELEASE ([[StackTestIcon alloc] initWithPath: folder]);

  START_SET("DockStackWindow holds the pointer while the stack is up")

  w = shownStackWindow(NULL);
  [w holdPointer];
  held = pointerIsHeld();
  PASS(held, "another application cannot take the pointer from a shown stack");
  [w releasePointer];
  held = pointerIsHeld();
  PASS(held == NO, "the pointer is free again once the stack lets go of it");
  [w orderOut: nil];

  END_SET("DockStackWindow holds the pointer while the stack is up")

  START_SET("a stack not yet on the screen takes the pointer once it is")

  /* Another application holding the pointer stands in for a window not
   * yet mapped: either way the stack cannot take it at first. */
  XGrabPointer(otherClient, DefaultRootWindow(otherClient), False,
               ButtonPressMask, GrabModeAsync, GrabModeAsync,
               None, None, CurrentTime);
  XSync(otherClient, False);
  w = shownStackWindow(NULL);
  [w holdPointer];
  XUngrabPointer(otherClient, CurrentTime);
  XSync(otherClient, False);
  held = pointerIsHeld();
  PASS(held == NO, "the stack does not hold the pointer it could not take");
  [w sendEvent: [NSEvent otherEventWithType: NSAppKitDefined
                                   location: NSZeroPoint
                              modifierFlags: 0
                                  timestamp: 0
                               windowNumber: [w windowNumber]
                                    context: nil
                                    subtype: GSAppKitRegionExposed
                                      data1: 0
                                      data2: 0]];
  held = pointerIsHeld();
  PASS(held, "the stack takes the pointer when its window is shown");
  [w releasePointer];
  [w orderOut: nil];

  END_SET("a stack not yet on the screen takes the pointer once it is")

  START_SET("a click outside a fan or grid puts it away")

  w = shownStackWindow(&content);
  showStackOn(w, icon);
  [w holdPointer];
  [w sendEvent: mouseEvent(NSLeftMouseDown, NSMakePoint(-40, -40), w)];
  shown = [DockStack isShown];
  PASS(shown, "the stack is still up while the button is down");
  [w sendEvent: mouseEvent(NSLeftMouseUp, NSMakePoint(-40, -40), w)];
  shown = [DockStack isShown];
  PASS(shown == NO, "a click outside the stack puts it away");
  presses = content->presses;
  PASS(presses == 0, "the click outside goes no further");
  held = pointerIsHeld();
  PASS(held == NO, "the pointer is let go of with the stack");

  w = shownStackWindow(&content);
  showStackOn(w, icon);
  [w holdPointer];
  [w sendEvent: mouseEvent(NSLeftMouseDown, NSMakePoint(80, 60), w)];
  [w sendEvent: mouseEvent(NSLeftMouseUp, NSMakePoint(80, 60), w)];
  shown = [DockStack isShown];
  PASS(shown, "a click inside the stack leaves it up");
  presses = content->presses;
  PASS(presses == 1, "a click inside the stack reaches it");
  [DockStack close];
  held = pointerIsHeld();
  PASS(held == NO, "closing the stack lets go of the pointer");

  END_SET("a click outside a fan or grid puts it away")

  START_SET("a list holds the pointer while it is open")

  [fm createDirectoryAtPath: folder withIntermediateDirectories: YES
                 attributes: nil error: NULL];
  [fm createFileAtPath: [folder stringByAppendingPathComponent: @"item"]
              contents: [NSData data] attributes: nil];

  dockWindow = AUTORELEASE ([[NSWindow alloc] initWithContentRect: NSMakeRect(100, 0, 64, 64)
                                                         styleMask: NSBorderlessWindowMask
                                                           backing: NSBackingStoreBuffered
                                                             defer: NO]);
  [dockWindow setReleasedWhenClosed: NO];
  [[dockWindow contentView] addSubview: icon];
  [dockWindow orderFront: nil];
  [dockWindow display];

  {
    ListTrackingWatcher *watcher = AUTORELEASE ([ListTrackingWatcher new]);
    NSPoint onIcon = NSMakePoint(32, 32);
    NSPoint away = NSMakePoint(600, 600);

    [[NSNotificationCenter defaultCenter] addObserver: watcher
                                             selector: @selector(menuBeganTracking:)
                                                 name: NSMenuDidBeginTrackingNotification
                                               object: nil];
    /* The click that ends the list, waiting for it. */
    [NSApp postEvent: mouseEvent(NSLeftMouseDown, away, dockWindow) atStart: NO];
    [NSApp postEvent: mouseEvent(NSLeftMouseUp, away, dockWindow) atStart: NO];
    [DockStack toggleForIcon: (DockIcon *)icon
                       event: mouseEvent(NSLeftMouseUp, onIcon, dockWindow)];
    [[NSNotificationCenter defaultCenter] removeObserver: watcher];
  }
  PASS(heldWhileTracking, "the pointer is held while the list is open");
  shown = [DockStack isShown];
  PASS(shown == NO, "the list is put away by the click");
  held = pointerIsHeld();
  PASS(held == NO, "the pointer is let go of with the list");

  [fm removeItemAtPath: folder error: NULL];

  END_SET("a list holds the pointer while it is open")

  XCloseDisplay(otherClient);
  RELEASE (arp);
  return 0;
}
