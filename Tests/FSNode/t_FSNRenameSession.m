/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNRenameSession - renaming an item in place goes through one phase at
 * a time, and a view that goes away takes its own rename with it, and only
 * its own. */

#import "FSNIconsView.h"
#import "FSNRenameController.h"
#import "FSNRenameSession.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* A view that only counts the editors asked of it. */
@interface FakeHost : NSObject <FSNRenameHost> {
@public
  int asked;
}
@end

@implementation FakeHost
- (NSTextField *)nameEditorForRenamingRep:(id)rep
{
  asked++;
  return nil;
}
- (void)stopRepNameEditing
{
}
@end

static void waitPastDoubleClick(void)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:[NSEvent doubleClickInterval] + 0.3];

  while ([end timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  FSNRenameController *renamer;
  FakeHost *a, *b;

  /* The table. */
  PASS(FSNRenamePhaseAfterEvent(FSNRenameIdle, FSNRenameEventSchedule) == FSNRenameScheduled,
       "a click on the name schedules a rename");
  PASS(FSNRenamePhaseAfterEvent(FSNRenameScheduled, FSNRenameEventCancel) == FSNRenameIdle,
       "a cancelled rename is over");
  PASS(FSNRenamePhaseAfterEvent(FSNRenameScheduled, FSNRenameEventBegin) == FSNRenameEditing,
       "a scheduled rename begins");
  PASS(FSNRenamePhaseAfterEvent(FSNRenameEditing, FSNRenameEventEndCommitting) ==
           FSNRenameCommitting,
       "Return applies the typed name");
  PASS(FSNRenamePhaseAfterEvent(FSNRenameCommitting, FSNRenameEventApplied) == FSNRenameIdle,
       "an applied name ends the session");
  PASS(FSNRenamePhaseAfterEvent(FSNRenameEditing, FSNRenameEventEndKeeping) == FSNRenameIdle,
       "Escape ends the session");
  PASS(FSNRenamePhaseAfterEvent(FSNRenameCommitting, FSNRenameEventBegin) == FSNRenameCommitting,
       "nothing begins while the alerts of a rename are up");
  PASS(FSNRenamePhaseAfterEvent(FSNRenameCommitting, FSNRenameEventSchedule) == FSNRenameCommitting,
       "nothing is scheduled while the alerts of a rename are up");
  PASS(FSNRenamePhaseAfterEvent(FSNRenameEditing, FSNRenameEventCancel) == FSNRenameEditing,
       "cancelling a schedule leaves typing alone");

  [NSApplication sharedApplication];
  renamer = [FSNRenameController sharedController];
  a = [FakeHost new];
  b = [FakeHost new];

  PASS([renamer phase] == FSNRenameIdle, "nothing is renamed at first");

  [renamer scheduleRenameOfRep:@"rep" inHost:a];
  PASS([renamer phase] == FSNRenameScheduled, "a click schedules a rename");
  [renamer hostWillGoAway:b];
  PASS([renamer phase] == FSNRenameScheduled, "another view going away leaves it scheduled");
  waitPastDoubleClick();
  PASS(a->asked == 1, "the scheduled rename begins in its own view");
  PASS([renamer phase] == FSNRenameIdle, "a view with no editor leaves nothing being renamed");

  [renamer scheduleRenameOfRep:@"rep" inHost:a];
  [renamer hostWillGoAway:a];
  PASS([renamer phase] == FSNRenameIdle, "its view going away cancels the rename");
  waitPastDoubleClick();
  PASS(a->asked == 1, "a rename never begins in a view that is gone");

  [renamer scheduleRenameOfRep:@"rep" inHost:a];
  [renamer cancelScheduledRename];
  waitPastDoubleClick();
  PASS(a->asked == 1 && [renamer phase] == FSNRenameIdle, "a second click cancels the rename");

  /* Closing a window right after a click on a name frees its view. */
  {
    FSNIconsView *view = [[FSNIconsView alloc] init];

    [renamer scheduleRenameOfRep:@"rep" inHost:view];
    [view release];
    PASS([renamer phase] == FSNRenameIdle, "a view that is freed takes its rename with it");
    waitPastDoubleClick();
    PASS([renamer phase] == FSNRenameIdle, "and nothing begins in it afterwards");
  }

  [a release];
  [b release];
  [arp release];
  return 0;
}
