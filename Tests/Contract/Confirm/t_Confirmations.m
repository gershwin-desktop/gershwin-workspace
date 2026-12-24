/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Confirmations.m - with every box of the Confirmation preferences
 * ticked (the suite starts the application with each <operation>Confirm
 * false, as the ticked boxes store it), each operation asks before it
 * starts, from the menu, from its key and from a drag, and Cancel leaves
 * everything where it was (S-OPS-008, S-PREF-108).  The question has the
 * operation as the button that goes on (S-OPS-009); that button runs it. */

#import "ItemsSupport.h"
#import "Testing.h"
#import "WTPClient.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>

static WTPClient *C;

/* Commands that may raise a modal question answer late: the timeout
 * absorbs it. */
static void Guarded(void (^command)(void))
{
  [[(NSDistantObject *)C.app connectionForProxy] setReplyTimeout:4.0];
  NS_DURING
  command();
  NS_HANDLER
  NS_ENDHANDLER
  [[(NSDistantObject *)C.app connectionForProxy] setReplyTimeout:60.0];
}

static NSNumber *Modal(NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];

  do {
    NSArray *all = [NSArray arrayWithArray:[C.app windows]];
    NSUInteger i;

    for (i = 0; i < [all count]; i++) {
      NSDictionary *d = [NSDictionary dictionaryWithDictionary:[all objectAtIndex:i]];

      if ([[d objectForKey:WTPWindowModal] boolValue]) {
        return [d objectForKey:WTPWindowNumber];
      }
    }
    [NSThread sleepForTimeInterval:0.2];
  } while ([deadline timeIntervalSinceNow] > 0);
  return nil;
}

static BOOL Press(NSString *title, NSNumber *modal)
{
  BOOL ok = modal != nil && [WTPClient succeeded:[C.app pressButton:title inWindow:modal]];

  [C waitUntilIdle:20.0];
  [NSThread sleepForTimeInterval:0.5];
  return ok;
}

/* Whether a question came, answered with Cancel, or with OK when the
 * question has no Cancel. */
static BOOL AskedAndCancelled(void)
{
  NSNumber *modal = Modal(5.0);

  if (modal == nil) {
    return NO;
  }
  if (!Press(@"Cancel", modal)) {
    Press(@"OK", modal);
  }
  return YES;
}

static BOOL Exists(NSString *path)
{
  return [[NSFileManager defaultManager] fileExistsAtPath:path];
}

static NSUInteger Count(NSString *folder)
{
  return [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder error:NULL] count];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];

  START_SET("Confirm: every ticked box asks, from every entry point")
  NSString *root, *a, *b, *trashed;
  NSNumber *wa, *modal;
  BOOL asked;

  C = [WTPClient connectWithTimeout:3.0];
  if (C == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  [C waitUntilIdle:20.0];
  root = ItemsTempRoot(@"confirm");
  a = [root stringByAppendingPathComponent:@"a"];
  b = [root stringByAppendingPathComponent:@"b"];
  [fm createDirectoryAtPath:a withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createDirectoryAtPath:b withIntermediateDirectories:YES attributes:nil error:NULL];
  ItemsWrite([a stringByAppendingPathComponent:@"one.txt"], @"1");
  ItemsWrite([a stringByAppendingPathComponent:@"two.txt"], @"2");
  trashed = [[NSHomeDirectory() stringByAppendingPathComponent:@".Trash"]
      stringByAppendingPathComponent:@"two.txt"];
  [fm removeItemAtPath:trashed error:NULL];
  wa = ItemsOpen(C, a);
  PASS(wa != nil, "the folder opens")

  /* The menu. */
  [C.app selectItems:@[ @"one.txt" ] inWindow:wa];
  [C waitUntilIdle:20.0];
  Guarded(^{
    [C.app performMenuItem:@"File > Duplicate"];
  });
  PASS(AskedAndCancelled(), "S-OPS-008 Duplicate from the menu asks when its box is ticked")
  PASS(Count(a) == 2, "S-OPS-008 and Cancel makes no copy")

  [C.app selectItems:@[ @"two.txt" ] inWindow:wa];
  [C waitUntilIdle:20.0];
  Guarded(^{
    [C.app performMenuItem:@"File > Move to Trash"];
  });
  PASS(AskedAndCancelled(), "S-OPS-008 Move to Trash from the menu asks when its box is ticked")
  PASS(Exists([a stringByAppendingPathComponent:@"two.txt"]) && !Exists(trashed),
       "S-OPS-008 and Cancel leaves the item where it was")

  Guarded(^{
    [C.app performMenuItem:@"File > Make Alias"];
  });
  /* The old application lets Make Alias go without the Link question. */
  WTP_PASS_FIXED(AskedAndCancelled(), "S-OPS-008",
                 "Make Alias asks when the Link box is ticked");
  WTP_PASS_FIXED(Count(a) == 2, "S-OPS-008", "and Cancel makes nothing");
  [fm removeItemAtPath:[a stringByAppendingPathComponent:@"two.txt alias"] error:NULL];
  [fm removeItemAtPath:[a stringByAppendingPathComponent:@"two alias.txt"] error:NULL];

  /* The key, once the window has settled after the alias came and
   * went. */
  [C waitUntilIdle:20.0];
  [NSThread sleepForTimeInterval:1.0];
  [C.app selectItems:@[ @"two.txt" ] inWindow:wa];
  [C waitUntilIdle:20.0];
  Guarded(^{
    [C.app typeKeys:@"{cmd+backspace}" inWindow:wa];
  });
  PASS(AskedAndCancelled(), "S-OPS-008 Move to Trash by its key asks too")
  PASS(Exists([a stringByAppendingPathComponent:@"two.txt"]) && !Exists(trashed),
       "S-OPS-008 and Cancel leaves the item where it was")

  /* A drag, a move and a copy. */
  Guarded(^{
    [C.app dragItems:@[ @"one.txt" ] inWindow:wa toPath:b modifiers:@""];
  });
  PASS(AskedAndCancelled(), "S-OPS-008 a drag that moves asks when the Move box is ticked")
  PASS(Exists([a stringByAppendingPathComponent:@"one.txt"]) && Count(b) == 0,
       "S-OPS-008 and Cancel leaves the item where it was")
  Guarded(^{
    [C.app dragItems:@[ @"one.txt" ] inWindow:wa toPath:b modifiers:@"alt"];
  });
  PASS(AskedAndCancelled(), "S-OPS-008 a drag that copies asks when the Copy box is ticked")
  PASS(Count(b) == 0, "S-OPS-008 and Cancel makes no copy")

  /* The button that goes on is the operation, and it runs it. */
  [C.app selectItems:@[ @"two.txt" ] inWindow:wa];
  [C waitUntilIdle:20.0];
  Guarded(^{
    [C.app performMenuItem:@"File > Move to Trash"];
  });
  modal = Modal(5.0);
  asked = Press(@"Move to Trash", modal);
  WTP_PASS_FIXED(asked, "S-OPS-009", "the question goes on with a Move to Trash button");
  if (!asked && modal != nil) {
    Press(@"OK", modal);
  }
  [C waitUntilIdle:20.0];
  PASS(!Exists([a stringByAppendingPathComponent:@"two.txt"]),
       "S-OPS-008 and going on moves the item to the Trash")
  Guarded(^{
    [C.app dragItems:@[ @"one.txt" ] inWindow:wa toPath:b modifiers:@"alt"];
  });
  modal = Modal(5.0);
  asked = Press(@"Copy", modal);
  WTP_PASS_FIXED(asked, "S-OPS-009", "a copy goes on with a Copy button");
  if (!asked && modal != nil) {
    Press(@"OK", modal);
  }
  [C waitUntilIdle:20.0];
  PASS(Exists([b stringByAppendingPathComponent:@"one.txt"]) &&
           Exists([a stringByAppendingPathComponent:@"one.txt"]),
       "S-OPS-008 and going on copies it")

  ItemsClose(C, wa);
  [fm removeItemAtPath:trashed error:NULL];
  [fm removeItemAtPath:root error:NULL];
  END_SET("Confirm: every ticked box asks, from every entry point")

  [pool release];
  return 0;
}
