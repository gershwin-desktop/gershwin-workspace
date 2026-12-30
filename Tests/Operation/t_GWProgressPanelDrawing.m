/* t_GWProgressPanelDrawing.m - an operation that begins or ends while the
 * progress window is being drawn.  Drawing a bar tells the Dock, and sending
 * that message serves the calls of the operations' executors, so the end of
 * one arrives in the middle of its own row's drawing.  Were the row taken
 * out of the window there, the drawing would fail with an exception, and the
 * application would never draw a window by itself again.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */
#import "GWProgressPanel.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* Stands in for the bar of a row: its drawing waits for a message to be
 * sent, and a call for the target is served meanwhile. */
@interface SendingBar : NSView {
@public
  id target;
  SEL action;
  id argument;
  NSUInteger draws;
}
@end

@implementation SendingBar

- (void)drawRect:(NSRect)rect
{
  NSRunLoop *loop = [NSRunLoop currentRunLoop];
  NSArray *modes = [NSArray arrayWithObject:NSConnectionReplyMode];
  id receiver = target;

  draws++;
  if (receiver == nil) {
    return;
  }
  target = nil;
  [loop performSelector:action target:receiver argument:argument order:0 modes:modes];
  [loop runMode:NSConnectionReplyMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
}

@end

static SendingBar *AddSendingBar(GWProgressRow *row)
{
  SendingBar *bar = [[SendingBar alloc] initWithFrame:NSMakeRect(0, 0, 20, 10)];

  [row addSubview:bar];
  RELEASE(bar);
  return bar;
}

/* Lets the application's loop turn, which draws the windows by itself. */
static void RunLoopTurns(void)
{
  int i;

  for (i = 0; i < 5; i++) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  GWProgressPanel *panel;
  NSPanel *win;

  [NSApplication sharedApplication];
  panel = [GWProgressPanel sharedPanel];
  win = [panel panel];

  START_SET("a row removed while it is drawn")
  GWProgressRow *stays = [panel addRowWithDelegate:nil];
  GWProgressRow *ends = [panel addRowWithDelegate:nil];
  NSView *list = [ends superview];
  SendingBar *bar = AddSendingBar(ends);

  bar->target = panel;
  bar->action = @selector(removeRow:);
  bar->argument = ends;
  PASS_RUNS([win orderFront:nil], "the window is drawn to the end as it comes up");
  PASS([[panel rows] isEqual:[NSArray arrayWithObject:stays]], "the row is not listed any more");
  RunLoopTurns();
  PASS([[list subviews] isEqual:[NSArray arrayWithObject:stays]],
       "it leaves the window once that is drawn");
  PASS(NSHeight([list frame]) == NSHeight([stays frame]), "and leaves no gap");
  PASS([win isVisible], "the window stays for the other row");
  [panel removeRow:stays];
  PASS([[list subviews] count] == 0 && ![win isVisible],
       "outside of any drawing a row goes at once, and the window with the last");
  END_SET("a row removed while it is drawn")

  START_SET("the last row removed while the loop draws")
  GWProgressRow *row = [panel addRowWithDelegate:nil];
  SendingBar *bar = AddSendingBar(row);
  NSWindow *other = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 50, 50)
                                                styleMask:NSBorderlessWindowMask
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];

  [win orderFront:nil];
  [other orderFront:nil];
  RunLoopTurns();
  bar->target = panel;
  bar->action = @selector(removeRow:);
  bar->argument = row;
  [bar setNeedsDisplay:YES];
  RunLoopTurns();
  PASS(bar->target == nil && [[panel rows] count] == 0, "the row ended in its drawing");
  PASS(![win isVisible], "the window goes with it");
  [[other contentView] setNeedsDisplay:YES];
  RunLoopTurns();
  PASS(![other viewsNeedDisplay], "the loop still draws the other windows");
  [other close];
  END_SET("the last row removed while the loop draws")

  START_SET("a row added while another is drawn")
  GWProgressRow *first = [panel addRowWithDelegate:nil];
  NSView *list = [first superview];
  SendingBar *bar = AddSendingBar(first);
  GWProgressRow *second;

  [win orderFront:nil];
  bar->target = panel;
  bar->action = @selector(addRowWithDelegate:);
  PASS_RUNS([win display], "the drawing goes on to its end");
  second = [[panel rows] lastObject];
  PASS([[panel rows] count] == 2 && [[list subviews] count] == 1,
       "the new row is listed, and is not put into the window that is being drawn");
  RunLoopTurns();
  PASS([second superview] == list && NSMinY([second frame]) == NSMaxY([first frame]),
       "it is below the other once that is drawn");
  [panel removeRow:second];
  [panel removeRow:first];
  END_SET("a row added while another is drawn")

  [pool release];
  return 0;
}
