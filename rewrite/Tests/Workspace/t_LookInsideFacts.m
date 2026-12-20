/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The facts a folder's preview shows (S-LOOK-106, S-LOOK-010): the count
 * leaves out names a folder window hides, and the size added up on a
 * worker thread is dropped when the view has gone. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWLookInsidePreview.h"
#import "Testing.h"
#import <objc/runtime.h>

/* What the preview takes from the rest of the application; nothing is drawn here. */
NSImage *GWIconForItem(GWItem *item, CGFloat size)
{
  return nil;
}

static id FieldOf(id object, const char *name)
{
  Ivar ivar = class_getInstanceVariable([object class], name);
  return ivar != NULL ? object_getIvar(object, ivar) : nil;
}

static NSString *MakeFolderWith(NSArray *names)
{
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-facts-%d-%lu", getpid(),
                                                                (unsigned long)random()]];
  [[NSFileManager defaultManager] createDirectoryAtPath:root
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  for (NSString *name in names) {
    [[NSData dataWithBytes:"0123456789" length:10]
        writeToFile:[root stringByAppendingPathComponent:name]
         atomically:NO];
  }
  return root;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  if (!StartApplicationServer()) {
    printf("SKIP: no private X server\n");
    return 0;
  }
  NSString *root = MakeFolderWith(@[ @"a.txt", @"b.txt", @".hidden", @".DS_Store" ]);
  NSRect frame = NSMakeRect(0, 0, 200, 200);

  START_SET("Q-C-0214 the folder preview lists no dot files")
  NSView *view = [GWLookInsidePreview viewForPath:root frame:frame style:GWPreviewStyleCompact];
  PASS_EQUAL(FieldOf(view, "_count"), @"2 items", "only the two visible names are counted");
  END_SET("Q-C-0214 the folder preview lists no dot files")

  START_SET("Q-C-0208 a folder size that arrives late is dropped")
  NSView *gone = [GWLookInsidePreview viewForPath:root frame:frame style:GWPreviewStyleCompact];
  PASS_EQUAL(FieldOf(gone, "_size"), @"--", "the size is not known at first");
  /* The view leaves its window: the result of the worker must not show. */
  NSWindow *window = [[NSWindow alloc] initWithContentRect:frame
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:YES];
  [[window contentView] addSubview:gone];
  [gone removeFromSuperview];
  [window release];
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
  PASS_EQUAL(FieldOf(gone, "_size"), @"--", "a cancelled view keeps showing no size");

  NSView *shown = [GWLookInsidePreview viewForPath:root frame:frame style:GWPreviewStyleCompact];
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5];
  while ([FieldOf(shown, "_size") isEqual:@"--"] && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  PASS(![FieldOf(shown, "_size") isEqual:@"--"], "a view that stays gets the size from the worker");
  END_SET("Q-C-0208 a folder size that arrives late is dropped")

  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
