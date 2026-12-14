/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Files dropped into a folder's icon view are moved, copied, linked or made
 * into aliases as the keys held at the drop ask: Option copies, Command
 * links, both make an alias, none moves within a volume.  A drag between
 * Workspace windows offers every operation, so the keys are all the view has
 * to go by.  The desktop asks the same questions of the same methods, which
 * is why they are tested here and not inside a drop. */

#import "FSNAlias.h"
#import "FSNIconsView.h"
#import "FSNode.h"
#import "OtherVolume.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* The views ask their desktop application where the trash is, and tell it
 * what is selected. */
@interface FakeDesktop : NSObject
+ (id)sharedFake;
- (NSString *)trashPath;
- (void)selectionChanged:(NSArray *)newsel;
@end

@implementation FakeDesktop
+ (id)sharedFake
{
  static id shared;

  if (shared == nil) {
    shared = [self new];
  }
  return shared;
}
- (NSString *)trashPath
{
  return @"/nonexistent/trash";
}
- (void)selectionChanged:(NSArray *)newsel
{
}
@end

/* Makes the keys in flags the ones held now, as a real key press would:
 * the view reads them from the application's current event. */
static void holdKeys(NSUInteger flags)
{
  NSEvent *event = [NSEvent keyEventWithType:NSFlagsChanged
                                    location:NSZeroPoint
                               modifierFlags:flags
                                   timestamp:0
                                windowNumber:0
                                     context:nil
                                  characters:@""
                 charactersIgnoringModifiers:@""
                                   isARepeat:NO
                                     keyCode:0];

  [NSApp postEvent:event atStart:YES];
  [NSApp nextEventMatchingMask:NSAnyEventMask
                     untilDate:[NSDate distantPast]
                        inMode:NSDefaultRunLoopMode
                       dequeue:YES];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir;
  NSString *from;
  NSString *into;
  NSArray *fromItems;
  FSNIconsView *view;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [[NSUserDefaults standardUserDefaults] setObject:@"FakeDesktop" forKey:@"DesktopApplicationName"];
  [[NSUserDefaults standardUserDefaults] setObject:@"sharedFake"
                                            forKey:@"DesktopApplicationSelName"];
  [NSApplication sharedApplication];

  dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_FSNIconsViewDropOperation_%d",
                                                                (int)getpid()]];
  from = [dir stringByAppendingPathComponent:@"From"];
  into = [dir stringByAppendingPathComponent:@"Into"];
  fromItems = [NSArray arrayWithObject:[from stringByAppendingPathComponent:@"item"]];
  [fm removeFileAtPath:dir handler:nil];
  [fm createDirectoryAtPath:dir attributes:nil];
  [fm createDirectoryAtPath:from attributes:nil];
  [fm createDirectoryAtPath:into attributes:nil];

  view = [[FSNIconsView alloc] init];
  [view showContentsOfNode:[FSNode nodeWithPath:into]];

  holdKeys(0);
  PASS([view negotiateDropOfPaths:fromItems] == NSDragOperationMove,
       "with no keys held, files from the same volume are moved");
  PASS([[view fileOperationForDropFromPath:from] isEqual:NSWorkspaceMoveOperation],
       "and the drop moves them");

  holdKeys(NSAlternateKeyMask);
  PASS([view renegotiateDrop] == NSDragOperationCopy,
       "Option pressed during the drag turns the drop into a copy");
  PASS([[view fileOperationForDropFromPath:from] isEqual:NSWorkspaceCopyOperation],
       "and the drop copies them");

  holdKeys(NSCommandKeyMask);
  PASS([view renegotiateDrop] == NSDragOperationLink, "Command turns it into a link");
  PASS([[view fileOperationForDropFromPath:from] isEqual:NSWorkspaceLinkOperation],
       "and the drop links them");

  holdKeys(NSCommandKeyMask | NSAlternateKeyMask);
  PASS([view renegotiateDrop] == NSDragOperationLink, "Command and Option are a link as well");
  PASS([[view fileOperationForDropFromPath:from] isEqual:FSNWorkspaceCreateAliasOperation],
       "which the drop makes aliases of");

  holdKeys(NSAlternateKeyMask);
  PASS([view negotiateDropOfPaths:fromItems] == NSDragOperationCopy,
       "Option held as the drag comes in copies from the start");

  START_SET("another volume")
  NSString *other = OtherVolumeThan(into);

  if (other == nil) {
    SKIP("the machine has a single volume")
  }
  holdKeys(0);
  PASS([view
           negotiateDropOfPaths:[NSArray
                                    arrayWithObject:[other
                                                        stringByAppendingPathComponent:@"item"]]] ==
           NSDragOperationCopy,
       "files from another volume are copied");
  PASS([view renegotiateDrop] == NSDragOperationCopy, "and stay copied while the drag goes on");
  PASS([[view fileOperationForDropFromPath:other] isEqual:NSWorkspaceCopyOperation],
       "and the drop copies them");
  holdKeys(NSCommandKeyMask);
  PASS([view renegotiateDrop] == NSDragOperationLink, "unless Command asks for a link");
  END_SET("another volume")

  PASS([[view fileOperationForDropFromPath:@"/nonexistent/trash"]
           isEqual:@"WorkspaceRecycleOutOperation"],
       "files dropped from the trash are put back, whatever the keys");

  [view draggingExited:nil];
  PASS([view renegotiateDrop] == NSDragOperationNone,
       "once the drag has left, there is no drop to renegotiate");

  [view release];
  [fm removeFileAtPath:dir handler:nil];
  [arp release];
  return 0;
}
