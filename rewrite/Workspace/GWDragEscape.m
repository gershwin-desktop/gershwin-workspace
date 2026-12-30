/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDragEscape.h"
#import <GNUstepGUI/GSDisplayServer.h>
#import <GWPlatform/GWWindowServer.h>

/* How often the drag loop's timer looks for Escape: often enough that a
 * cancel feels immediate. */
static const NSTimeInterval WatchInterval = 0.03;
/* Whether Escape cancelled the drag under way. */
static BOOL Cancelled;
/* The keys typed during that drag, in order: the toolkit's drag loop leaves
 * them queued, they are taken out to find an Escape among them. */
static NSMutableArray *TypedKeys;
/* Whether Space was typed during the drag since spring-loading last looked. */
static BOOL SpaceTapped;
/* The drag pasteboard, held so that it is one object for the life of the
 * application (S-CORE-117).  Nothing reads it, hence the attribute. */
static NSPasteboard *HeldDragPasteboard __attribute__((unused));

static BOOL IsEscapeDown(NSEvent *event)
{
  return [event type] == NSKeyDown && [[event charactersIgnoringModifiers] isEqualToString:@"\033"];
}

static BOOL IsSpace(NSEvent *event)
{
  return [[event charactersIgnoringModifiers] isEqualToString:@" "];
}

/* Whether an Escape was typed to the application since the last look.  The
 * key events are taken out of the queue as they are; a mode with no input
 * sources only scans it, it runs nothing (the drag loop is already in the
 * run loop, this is called from its timer). */
static BOOL EscapeTyped(void)
{
  BOOL typed = NO;
  NSEvent *key;

  while ((key = [NSApp nextEventMatchingMask:NSKeyDownMask | NSKeyUpMask
                                   untilDate:nil
                                      inMode:@"GWDragKeyScanMode"
                                     dequeue:YES]) != nil) {
    /* Space during a drag springs the folder under the pointer
     * (S-CORE-093); it is not typed anywhere afterwards. */
    if (IsSpace(key)) {
      SpaceTapped = SpaceTapped || [key type] == NSKeyDown;
      continue;
    }
    [TypedKeys addObject:key];
    typed = typed || IsEscapeDown(key);
  }
  return typed;
}

/* The timer's target: the window the drag started in, which the release
 * that ends a cancelled drag is sent to. */
@interface GWDragEscapeWatch : NSObject
@property (nonatomic, weak) NSWindow *window;
@end

@implementation GWDragEscapeWatch

/* Escape is looked for in what was typed to the application (a tap is over
 * before any look at the keyboard could see it) and on the keyboard
 * (another program may have it). */
- (void)tick:(NSTimer *)timer
{
  if (Cancelled) {
    return;
  }
  if (!EscapeTyped() && ![[GWWindowServer sharedServer] escapeKeyIsDown]) {
    return;
  }
  Cancelled = YES;
  [(NSObject *)[GSCurrentServer() dragInfo] setValue:@0 forKey:@"dragMask"];
  NSWindow *window = _window;
  [NSApp postEvent:[NSEvent mouseEventWithType:NSLeftMouseUp
                                      location:[window mouseLocationOutsideOfEventStream]
                                 modifierFlags:0
                                     timestamp:0
                                  windowNumber:[window windowNumber]
                                       context:nil
                                   eventNumber:0
                                    clickCount:1
                                      pressure:0]
           atStart:NO];
}

@end

BOOL GWDragImage(NSView *view, NSImage *image, NSPoint point, NSEvent *event, NSPasteboard *board,
                 id source)
{
  Cancelled = NO;
  SpaceTapped = NO;
  TypedKeys = [NSMutableArray array];
  GWDragEscapeWatch *watch = [[GWDragEscapeWatch alloc] init];
  watch.window = [view window];
  NSTimer *timer = [NSTimer timerWithTimeInterval:WatchInterval
                                           target:watch
                                         selector:@selector(tick:)
                                         userInfo:nil
                                          repeats:YES];
  [[NSRunLoop currentRunLoop] addTimer:timer forMode:NSEventTrackingRunLoopMode];
  [view dragImage:image
               at:point
           offset:NSZeroSize
            event:event
       pasteboard:board
           source:source
        slideBack:YES];
  [timer invalidate];
  BOOL cancelled = Cancelled;
  if (cancelled) {
    /* The Escape itself must not reach the window afterwards. */
    [NSApp discardEventsMatchingMask:NSKeyDownMask | NSKeyUpMask beforeEvent:nil];
  }
  else {
    /* Other keys typed meanwhile go where they would have gone, ahead of
     * what came after the drag. */
    for (NSEvent *key in [TypedKeys reverseObjectEnumerator]) {
      [NSApp postEvent:key atStart:YES];
    }
  }
  /* Drags from other programs are answered again. */
  Cancelled = NO;
  TypedKeys = nil;
  return cancelled;
}

BOOL GWDragIsCancelled(void)
{
  return Cancelled;
}

BOOL GWDragTakeSpaceTap(void)
{
  BOOL tapped = SpaceTapped;
  SpaceTapped = NO;
  return tapped;
}

void GWHoldDragPasteboard(void)
{
  HeldDragPasteboard = [NSPasteboard pasteboardWithName:NSDragPboard];
}
