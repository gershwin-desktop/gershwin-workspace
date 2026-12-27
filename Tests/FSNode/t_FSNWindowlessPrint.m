/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_FSNWindowlessPrint.m - a window of icons that keep no X window prints
 * as fast as it did when they kept one.
 *
 * The cairo backend writes a partly transparent bitmap drawn straight
 * into PostScript so slowly that printing a folder window of a few icons
 * took minutes, and File > Print left the application without an answer
 * for as long.  Drawn through a cache made for the drawing, as images
 * were before, it takes a fraction of a second. */

#import <AppKit/AppKit.h>
#include <signal.h>
#include <unistd.h>
#import "Testing.h"
#import "FSNodeRep.h"
#import "FSNBitmap.h"

/* Seconds printing may take; it took 0.1 s with icons that kept a window. */
static const unsigned int Allowed = 20;

static NSImage *Icon;

@interface IconsView : NSView
@end

@implementation IconsView

- (void)drawRect:(NSRect)rect
{
  int i;

  [[NSColor whiteColor] set];
  NSRectFill(rect);
  for (i = 0; i < 20; i++)
    {
      [Icon drawInRect: NSMakeRect(10 + (i % 5) * 60, 10 + (i / 5) * 60, 48, 48)
              fromRect: NSZeroRect
             operation: NSCompositeSourceOver
              fraction: 1.0];
    }
}

@end

static void TooLong(int sig)
{
  const char *msg = "Failed test:     t_FSNWindowlessPrint.m ... printing a window of 20 icons "
                    "did not end in time\n";

  write(STDOUT_FILENO, msg, strlen(msg));
  _exit(1);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("FSNWindowlessPrint")
    NSBitmapImageRep *bitmap;
    NSImage *source;
    NSWindow *window;
    IconsView *view;
    NSPrintInfo *info;
    NSPrintOperation *op;
    NSString *file;
    NSDate *start;
    int x, y;

    NS_DURING
      [NSApplication sharedApplication];
    NS_HANDLER
      SKIP("needs a display")
    NS_ENDHANDLER

    /* A partly transparent picture, resized as the views resize icons. */
    bitmap = FSNRGBABitmap(96, 96, YES);
    for (y = 0; y < 96; y++)
      {
        for (x = 0; x < 96; x++)
          {
            unsigned char *px = [bitmap bitmapData] + y * [bitmap bytesPerRow] + x * 4;

            px[3] = (unsigned char)((x + y) % 256);
            px[0] = px[3] / 2;
            px[1] = px[3] / 3;
            px[2] = px[3];
          }
      }
    source = [[[NSImage alloc] initWithSize: NSMakeSize(96, 96)] autorelease];
    [source addRepresentation: bitmap];
    Icon = [[[FSNodeRep sharedInstance] resizedIcon: source ofSize: 48] retain];

    window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 320, 260)
                                         styleMask: NSBorderlessWindowMask
                                           backing: NSBackingStoreBuffered
                                             defer: NO];
    view = [[[IconsView alloc] initWithFrame: NSMakeRect(0, 0, 320, 260)] autorelease];
    [window setContentView: view];
    [view display];

    file = [NSTemporaryDirectory() stringByAppendingPathComponent:
             [NSString stringWithFormat: @"t_FSNWindowlessPrint-%d.ps",
                       [[NSProcessInfo processInfo] processIdentifier]]];
    info = [[[NSPrintInfo sharedPrintInfo] copy] autorelease];
    [info setJobDisposition: NSPrintSaveJob];
    [[info dictionary] setObject: file forKey: NSPrintSavePath];
    op = [NSPrintOperation printOperationWithView: view printInfo: info];
    [op setShowsPrintPanel: NO];
    [op setShowsProgressPanel: NO];

    signal(SIGALRM, TooLong);
    alarm(Allowed);
    start = [NSDate date];
    [op runOperation];
    alarm(0);
    PASS(-[start timeIntervalSinceNow] < Allowed,
         "a window of 20 icons that keep no X window prints in %.2f s",
         -[start timeIntervalSinceNow]);
    [[NSFileManager defaultManager] removeItemAtPath: file error: NULL];
    [window release];
  END_SET("FSNWindowlessPrint")

  [pool release];
  return 0;
}
