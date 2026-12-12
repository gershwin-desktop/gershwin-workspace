/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWTrashOrigins - an item moved to the Trash remembers where it came
 * from, in the Trash's .DS_Store under the reference's codes, and can be
 * put back there: in one move with the others from its folder, or with a
 * rename when the Trash had to give it another name. */

#import "DSStore.h"
#import "GWFileUndoRecord.h"
#import "GWTrashOrigins.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_TrashOrigins_%d", (int)getpid()]];
  NSString *trash = [root stringByAppendingPathComponent:@"Trash"];
  NSString *docs = [root stringByAppendingPathComponent:@"Docs"];
  NSString *a = [trash stringByAppendingPathComponent:@"A.txt"];
  NSString *b = [trash stringByAppendingPathComponent:@"B.txt"];
  NSString *c = [trash stringByAppendingPathComponent:@"C 2.txt"];
  NSString *stray = [trash stringByAppendingPathComponent:@"Stray.txt"];
  DSStore *store;
  NSArray *ops;
  NSDictionary *op;
  NSArray *names;

  [fm createDirectoryAtPath:trash withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createDirectoryAtPath:docs withIntermediateDirectories:YES attributes:nil error:NULL];
  [@"a" writeToFile:a atomically:NO];
  [@"b" writeToFile:b atomically:NO];
  [@"c" writeToFile:c atomically:NO];
  [@"s" writeToFile:stray atomically:NO];

  [GWTrashOrigins
      recordOrigins:[NSDictionary
                        dictionaryWithObjectsAndKeys:[docs stringByAppendingPathComponent:@"A.txt"],
                                                     a,
                                                     [docs stringByAppendingPathComponent:@"B.txt"],
                                                     b,
                                                     [docs stringByAppendingPathComponent:@"C.txt"],
                                                     c, nil]];

  store = [DSStore storeWithPath:[trash stringByAppendingPathComponent:@".DS_Store"]];
  PASS([store load], "the origins are kept in the Trash's .DS_Store");
  PASS([[[store entryForFilename:@"C 2.txt" code:@"ptbN"] value] isEqual:@"C.txt"] &&
           [[[store entryForFilename:@"C 2.txt" code:@"ptbL"] value]
               isEqual:[[docs substringFromIndex:1] stringByAppendingString:@"/"]],
       "as the reference keeps them: the name, and the folder from the root with a slash");

  PASS([[GWTrashOrigins originOfTrashedItemAtPath:c]
           isEqual:[docs stringByAppendingPathComponent:@"C.txt"]],
       "an item's origin is read back");
  PASS([GWTrashOrigins originOfTrashedItemAtPath:stray] == nil,
       "an item put in the Trash some other way has none");

  ops = [GWTrashOrigins putBackOperationsForPaths:[NSArray arrayWithObjects:a, b, c, nil]];
  PASS([ops count] == 2, "items from one folder go back in one move, a renamed one on its own");
  op = [ops objectAtIndex:0];
  names = [NSArray arrayWithObjects:@"A.txt", @"B.txt", nil];
  PASS([[op objectForKey:@"operation"] isEqual:GWFileUndoRecycleOutOperation] &&
           [[op objectForKey:@"source"] isEqual:trash] &&
           [[op objectForKey:@"destination"] isEqual:docs] &&
           [[op objectForKey:@"files"] isEqual:names],
       "out of the Trash into their folder");
  op = [ops objectAtIndex:1];
  PASS(
      [[op objectForKey:@"operation"] isEqual:GWFileUndoRenameOperation] &&
          [[op objectForKey:@"source"] isEqual:c] &&
          [[op objectForKey:@"destination"] isEqual:[docs stringByAppendingPathComponent:@"C.txt"]],
      "the renamed one under its old name");

  names = [NSArray arrayWithObjects:a, stray, nil];
  PASS([GWTrashOrigins putBackOperationsForPaths:names] == nil,
       "nothing goes back when one of the items has no origin");
  [@"x" writeToFile:[docs stringByAppendingPathComponent:@"A.txt"] atomically:NO];
  PASS([GWTrashOrigins putBackOperationsForPaths:[NSArray arrayWithObject:a]] == nil,
       "nor when its name is taken where it goes back");
  [fm removeItemAtPath:docs error:NULL];
  PASS([GWTrashOrigins putBackOperationsForPaths:[NSArray arrayWithObject:b]] == nil,
       "nor when its folder is gone");

  /* Recording again forgets what is no longer in the Trash. */
  [fm removeItemAtPath:b error:NULL];
  [GWTrashOrigins recordOrigins:[NSDictionary dictionaryWithObject:@"/elsewhere/S.txt"
                                                            forKey:stray]];
  store = [DSStore storeWithPath:[trash stringByAppendingPathComponent:@".DS_Store"]];
  [store load];
  PASS([store entryForFilename:@"B.txt" code:@"ptbN"] == nil &&
           [store entryForFilename:@"A.txt" code:@"ptbN"] != nil,
       "the origins of items gone from the Trash are dropped");

  [fm removeItemAtPath:root error:NULL];
  [arp release];
  return 0;
}
