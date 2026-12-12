/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNSelectAfterCopy.m - items pasted, dropped, duplicated or moved into
 * a folder come up selected in the list and icon views showing it, so the
 * user sees at once what arrived. */

#import "FSNIconsView.h"
#import "FSNListView.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static NSDictionary *operation(NSString *type, NSString *destination, NSArray *files)
{
  return
      [NSDictionary dictionaryWithObjectsAndKeys:type, @"operation", @"/nonexistent", @"source",
                                                 destination, @"destination", files, @"files", nil];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir;
  NSArray *arrived;
  NSArray *paths;
  id views[2];
  int v;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];

  dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_FSNSelectAfterCopy_%d",
                                                                (int)getpid()]];
  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  [@"x" writeToFile:[dir stringByAppendingPathComponent:@"old.txt"] atomically:NO];

  views[0] = [[FSNListView alloc] initWithFrame:NSMakeRect(0, 0, 600, 300)
                                dataSourceClass:[FSNListViewDataSource class]];
  views[1] = [[FSNIconsView alloc] init];
  [views[1] setFrame:NSMakeRect(0, 0, 600, 300)];

  for (v = 0; v < 2; v++) {
    id view = views[v];
    NSString *kind = (v == 0) ? @"list" : @"icons";

    [view showContentsOfNode:[FSNode nodeWithPath:dir]];
    [view selectRepsOfPaths:[NSArray
                                arrayWithObject:[dir stringByAppendingPathComponent:@"old.txt"]]];

    arrived = [NSArray arrayWithObjects:[NSString stringWithFormat:@"%@-a.txt", kind],
                                        [NSString stringWithFormat:@"%@-b.txt", kind], nil];
    paths = [NSArray
        arrayWithObjects:[dir stringByAppendingPathComponent:[arrived objectAtIndex:0]],
                         [dir stringByAppendingPathComponent:[arrived objectAtIndex:1]], nil];
    [@"x" writeToFile:[paths objectAtIndex:0] atomically:NO];
    [@"x" writeToFile:[paths objectAtIndex:1] atomically:NO];
    [view nodeContentsDidChange:operation(NSWorkspaceCopyOperation, dir, arrived)];
    PASS_EQUAL([NSSet setWithArray:[view selectedPaths]], [NSSet setWithArray:paths],
               "%s view: copied items come up selected", [kind UTF8String]);

    [@"x" writeToFile:[dir stringByAppendingPathComponent:@"moved.txt"] atomically:NO];
    [view nodeContentsDidChange:operation(NSWorkspaceMoveOperation, dir,
                                          [NSArray arrayWithObject:@"moved.txt"])];
    PASS_EQUAL([view selectedPaths],
               [NSArray arrayWithObject:[dir stringByAppendingPathComponent:@"moved.txt"]],
               "%s view: a moved item comes up selected alone", [kind UTF8String]);
    [fm removeItemAtPath:[dir stringByAppendingPathComponent:@"moved.txt"] error:NULL];
    [view nodeContentsDidChange:operation(NSWorkspaceMoveOperation, @"/elsewhere",
                                          [NSArray arrayWithObject:@"moved.txt"])];
    [view release];
  }

  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
