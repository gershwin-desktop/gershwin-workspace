/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The end of a copy to a removable device (S-OPS-210): what the status
 * line says during the flush and the deletion of the originals, Stop
 * during the flush, and the alerts for the failures at this stage.  The
 * device is a folder whose flush the test controls. */

#import "GWDestination.h"
#import "OpsTestSupport.h"
#import "Testing.h"
#include <unistd.h>

@interface NoteDelegate : ScriptedDelegate
@property (nonatomic, retain) NSMutableArray *notes;
@end

@implementation NoteDelegate
@synthesize notes;
- (void)operation:(GWOperation *)operation
      handleError:(NSError *)error
            reply:(void (^)(GWErrorChoice))reply
{
  if (notes == nil) {
    self.notes = [NSMutableArray array];
  }
  [notes addObject:operation.statusNote ?: @""];
  [super operation:operation handleError:error reply:reply];
}
@end

/* The operation just started, for the flush blocks to look at. */
static GWOperation *volatile Started;

/* A move of names from src to the device dst, with flush run in place of
 * the device's flush.  The queue treats the folders as two volumes. */
static GWOperation *MoveToDevice(NSString *root, GWOperationKind kind, NSArray *names,
                                 int (^flush)(void), id<GWOperationDelegate> delegate,
                                 BOOL wait)
{
  GWDestinationSetClassForTesting(P(root, @"stick"), GWDestinationRemovable);
  GWDestinationSetFlushForTesting(flush);
  GWOperationQueue *queue = MakeQueue(root);
  queue.treatsMovesAsCrossVolume = YES;
  GWOperationRequest *request = [GWOperationRequest requestWithKind:kind
                                                             source:P(root, @"src")
                                                        destination:P(root, @"stick")
                                                              names:names];
  Started = nil;
  GWOperation *op = [queue addRequest:request delegate:delegate error:NULL];
  Started = op;
  if (wait) {
    SpinUntilDone(@[ op ], 15);
  }
  return op;
}

static void Reset(NSString *root)
{
  GWDestinationSetFlushForTesting(nil);
  GWDestinationSetClassForTesting(nil, GWDestinationLocal);
  RemoveFolder(P(root, @"src"));
  RemoveFolder(P(root, @"stick"));
  MakeFolder(root, @"src");
  MakeFolder(root, @"stick");
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  Reset(root);
  __block GWOperation *current = nil;
  __block NSString *duringFlush = nil;
  __block volatile BOOL freed = NO;
  __block volatile BOOL inFlush = NO;
  NoteDelegate *delegate = [[NoteDelegate new] autorelease];
  NSError *error = nil;
  NSDate *limit = nil;

  START_SET("S-OPS-210 status line")
  WriteText(P(root, @"src/a.txt"), @"a");
  current = MoveToDevice(root, GWOperationKindCopy, @[ @"a.txt" ],
                         ^int {
                           while (Started == nil) {
                             usleep(1000);
                           }
                           duringFlush = [Started.statusNote copy];
                           return 0;
                         },
                         delegate, YES);
  PASS([duringFlush isEqual:@"Writing the copied data to the device..."],
       "the status line says the data is being written to the device")
  PASS(current.statusNote == nil && [ReadText(P(root, @"stick/a.txt")) isEqual:@"a"],
       "the note goes when the copy is done")

  /* A source changed during the flush is kept, and the note then names the
   * last original the deletion came to. */
  Reset(root);
  WriteText(P(root, @"src/b.txt"), @"b");
  WriteText(P(root, @"src/c.txt"), @"c");
  current = MoveToDevice(root, GWOperationKindMove, @[ @"b.txt", @"c.txt" ],
                         ^int {
                           WriteText(P(root, @"src/b.txt"), @"changed b");
                           WriteText(P(root, @"src/c.txt"), @"changed c");
                           return 0;
                         },
                         delegate, YES);
  PASS([delegate.notes count] == 1 && [[delegate.notes objectAtIndex:0] hasPrefix:@"Deleting "],
       "the status line says which original is deleted")
  END_SET("S-OPS-210 status line")

  START_SET("S-OPS-210 alerts")
  error = [delegate.errors lastObject];
  PASS([delegate.errors count] == 1 && [error code] == GWOperationErrorSourceChanged,
       "originals that changed are one alert")
  PASS([[error localizedDescription]
           isEqual:@"These originals changed after they were copied and were kept:"] &&
           [[[error userInfo] objectForKey:NSLocalizedRecoverySuggestionErrorKey]
               isEqual:@"b.txt\nc.txt"],
       "the alert lists the originals that were kept")
  PASS([ReadText(P(root, @"src/b.txt")) isEqual:@"changed b"] &&
           [ReadText(P(root, @"stick/b.txt")) isEqual:@"b"],
       "they stay where they were")

  Reset(root);
  WriteText(P(root, @"src/d.txt"), @"d");
  delegate = [[NoteDelegate new] autorelease];
  current = MoveToDevice(root, GWOperationKindMove, @[ @"d.txt" ], ^int { return EIO; }, delegate,
                         YES);
  error = [delegate.errors lastObject];
  PASS([delegate.errors count] == 1 && [error code] == GWOperationErrorDeviceFlush &&
           [[error localizedDescription]
               isEqual:@"The copied data could not be written to the device: Input/output error"],
       "a failed flush is one alert with the reason")
  PASS([[[error userInfo] objectForKey:NSLocalizedRecoverySuggestionErrorKey]
           isEqual:@"The originals were kept."] &&
           Exists(P(root, @"src/d.txt")),
       "a move says its originals were kept, and keeps them")

  Reset(root);
  WriteText(P(root, @"src/e.txt"), @"e");
  delegate = [[NoteDelegate new] autorelease];
  current = MoveToDevice(root, GWOperationKindCopy, @[ @"e.txt" ], ^int { return EIO; }, delegate,
                         YES);
  error = [delegate.errors lastObject];
  PASS([error code] == GWOperationErrorDeviceFlush &&
           [[error userInfo] objectForKey:NSLocalizedRecoverySuggestionErrorKey] == nil,
       "a copy has nothing to say about originals")

  /* The folder of an original is swapped for a link: it cannot be opened,
   * so the original cannot be deleted. */
  Reset(root);
  MakeFolder(P(root, @"src"), @"sub");
  WriteText(P(root, @"src/sub/f.txt"), @"f");
  delegate = [[NoteDelegate new] autorelease];
  current = MoveToDevice(root, GWOperationKindMove, @[ @"sub" ],
                         ^int {
                           rename([P(root, @"src/sub") fileSystemRepresentation],
                                  [P(root, @"src/moved") fileSystemRepresentation]);
                           symlink([P(root, @"src/moved") fileSystemRepresentation],
                                   [P(root, @"src/sub") fileSystemRepresentation]);
                           return 0;
                         },
                         delegate, YES);
  error = [delegate.errors lastObject];
  PASS([delegate.errors count] == 1 && [error code] == GWOperationErrorSourceNotDeleted &&
           [[error localizedDescription] hasPrefix:@"f.txt could not be deleted: "],
       "an original that cannot be deleted is one alert with its name and the reason")
  PASS([[[error userInfo] objectForKey:NSLocalizedRecoverySuggestionErrorKey]
           isEqual:@"The originals not deleted yet were kept."] &&
           Exists(P(root, @"src/moved/f.txt")),
       "the originals not deleted yet are kept")
  END_SET("S-OPS-210 alerts")

  START_SET("S-OPS-210 Stop during the flush")
  Reset(root);
  WriteText(P(root, @"src/g.txt"), @"g");
  delegate = [[NoteDelegate new] autorelease];
  current = MoveToDevice(root, GWOperationKindMove, @[ @"g.txt" ],
                         ^int {
                           inFlush = YES;
                           for (int i = 0; i < 500 && !freed; i++) {
                             usleep(10000);
                           }
                           return 0;
                         },
                         delegate, NO);
  limit = [NSDate dateWithTimeIntervalSinceNow:10];
  while (!inFlush && [limit timeIntervalSinceNow] > 0) {
    SpinRunLoop(0.02);
  }
  [current stop];
  SpinUntilDone(@[ current ], 3);
  PASS(inFlush && !freed && OpEnded(current) && delegate.finishCount == 1,
       "Stop during the flush ends the operation for the user at once")
  freed = YES;
  SpinRunLoop(0.5);
  PASS(delegate.finishCount == 1 && [delegate.errors count] == 0 &&
           Exists(P(root, @"src/g.txt")),
       "the operation finishes behind it, and the originals stay")
  END_SET("S-OPS-210 Stop during the flush")

  GWDestinationSetFlushForTesting(nil);
  GWDestinationSetClassForTesting(nil, GWDestinationLocal);
  RemoveFolder(root);
  [pool release];
  return 0;
}
