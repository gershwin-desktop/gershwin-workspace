/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The items of a running operation are busy until it ends, and the folder
 * models dim them (S-OPS-007a).  A copy is held running by a conflict
 * question that is answered only later. */

#import "GWFolderModel.h"
#import "GWItem.h"
#import "OpsTestSupport.h"
#import "Testing.h"

@interface BusyCounter : NSObject <GWFolderModelObserver>
@property (nonatomic) NSUInteger notes;
@property (nonatomic) NSUInteger changes;
@end

@implementation BusyCounter
@synthesize notes, changes;
- (id)init
{
  self = [super init];
  if (self != nil) {
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(note:)
                                                 name:GWOperationBusyItemsDidChangeNotification
                                               object:nil];
  }
  return self;
}
- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [super dealloc];
}
- (void)note:(NSNotification *)note
{
  notes++;
}
- (void)folderModel:(GWFolderModel *)model didChange:(GWFolderChange *)change
{
  changes++;
}
@end

static BOOL Busy(NSString *path)
{
  return [GWOperationQueue pathIsBusy:path];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  GWOperationQueue *queue = MakeQueue(root);
  NSString *src = P(root, @"src");
  NSString *dst = P(root, @"dst");
  MakeFolder(root, @"src");
  MakeFolder(root, @"dst");
  MakeFolder(src, @"big");
  WriteText(P(src, @"big/b00"), @"x");
  WriteText(P(src, @"other"), @"x");
  MakeFolder(dst, @"big");
  WriteText(P(dst, @"old"), @"x");
  BusyCounter *counter = [[BusyCounter new] autorelease];
  GWFolderModel *srcModel = [GWFolderModel modelForPath:src];
  GWFolderModel *dstModel = [GWFolderModel modelForPath:dst];
  [srcModel addObserver:counter];

  START_SET("S-OPS-007a the items of a running copy are busy")
  ScriptedDelegate *asker = [[ScriptedDelegate new] autorelease];
  asker.holdConflict = YES;
  GWOperation *copy = [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindCopy
                                                                     source:src
                                                                destination:dst
                                                                      names:@[ @"big" ]]
                               delegate:asker
                                  error:NULL];
  PASS(copy != nil, "the copy starts")
  SpinRunLoop(0.2);
  PASS(!Busy(P(src, @"big")) && counter.notes == 0,
       "an operation that ends within the notice delay never dims anything")
  SpinRunLoop(GWOperationNoticeDelay);
  PASS(counter.notes == 1, "after the delay the change is announced once (%lu)",
       (unsigned long)counter.notes)
  PASS(Busy(P(src, @"big")) && Busy(P(src, @"big/b00")),
       "the source item and its contents are busy")
  PASS(Busy(P(dst, @"big")), "the new item in the destination is busy")
  PASS(Busy(dst) && Busy([dst stringByAppendingString:@"/"]), "the destination folder is busy")
  PASS(!Busy(P(dst, @"old")), "but not what else the destination holds")
  PASS(!Busy(src) && !Busy(root) && !Busy(P(src, @"other")) && !Busy(P(src, @"bigger")),
       "the source folder, its other items and the folders above are not busy")
  PASS([srcModel itemNamed:@"big"].busy && [srcModel itemNamed:@"big"].dimmed,
       "the folder model marks the source item busy, so it is drawn dimmed")
  PASS(![srcModel itemNamed:@"other"].dimmed, "and leaves the others alone")
  PASS(counter.changes >= 1, "and publishes the change to its observers")
  PASS([dstModel itemNamed:@"big"].busy && ![dstModel itemNamed:@"old"].busy,
       "the destination's model marks only the new item")

  asker.heldConflictReply(GWConflictChoiceSkip, NO);
  SpinUntilDone(@[ copy ], 15);
  PASS(counter.notes == 2, "the end is announced (%lu)", (unsigned long)counter.notes)
  PASS(!Busy(P(src, @"big")) && !Busy(dst) && !Busy(P(dst, @"big")),
       "nothing is busy once the operation has ended")
  PASS(![srcModel itemNamed:@"big"].dimmed && ![dstModel itemNamed:@"big"].dimmed,
       "and the models draw the items plainly again")
  END_SET("S-OPS-007a the items of a running copy are busy")

  START_SET("S-OPS-007a a cancelled operation frees its items")
  ScriptedDelegate *holder = [[ScriptedDelegate new] autorelease];
  holder.holdConfirmation = YES;
  GWOperation *del = [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindDelete
                                                                    source:src
                                                               destination:nil
                                                                     names:@[ @"other" ]]
                              delegate:holder
                                 error:NULL];
  SpinRunLoop(GWOperationNoticeDelay + 0.2);
  PASS(del != nil && Busy(P(src, @"other")) && [srcModel itemNamed:@"other"].dimmed,
       "what a delete waiting for its confirmation would remove is busy")
  PASS(!Busy(src), "a delete does not make its folder busy")
  holder.heldReply(NO);
  SpinUntilDone(@[ del ], 5);
  PASS(!Busy(P(src, @"other")) && ![srcModel itemNamed:@"other"].dimmed,
       "cancelling it frees the item")
  END_SET("S-OPS-007a a cancelled operation frees its items")

  [srcModel removeObserver:counter];
  RemoveFolder(root);
  [pool drain];
  return 0;
}
