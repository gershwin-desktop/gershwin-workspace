/* t_GWPrivilegedChannel.m - the messages between Workspace and a file
 * operation it runs as root arrive whole, in order and unchanged, however
 * the pipe cuts them up, and a broken one is told apart.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import "GWPrivilegedChannel.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  /* A name may hold anything but "/" and NUL, control characters too. */
  NSString *oddName = @"tab\there\x01 bell\x07 über";
  NSArray *first =
      [NSArray arrayWithObjects:GWPrivilegedAskToSkip, oddName, @"permission denied", nil];
  NSArray *second =
      [NSArray arrayWithObjects:GWPrivilegedProgressDone, [NSNumber numberWithDouble:12],
                                [NSNumber numberWithDouble:4096.5], nil];
  NSData *a = GWPrivilegedEncodeMessage(first);
  NSData *b = GWPrivilegedEncodeMessage(second);
  NSMutableData *wire = [NSMutableData dataWithData:a];
  NSMutableData *buffer = [NSMutableData data];
  NSMutableArray *received = [NSMutableArray array];
  NSUInteger i;
  BOOL malformed = NO;
  NSArray *taken;
  unsigned char bogus[] = { 0, 0, 0, 3, 'x', 'y', 'z' };

  PASS(a != nil && b != nil, "messages with odd names and numbers encode");
  [wire appendData:b];

  /* One byte at a time: nothing is taken before it is complete. */
  for (i = 0; i < [wire length]; i++) {
    [buffer appendBytes:(const char *)[wire bytes] + i length:1];
    [received addObjectsFromArray:GWPrivilegedTakeMessages(buffer, &malformed)];
    if (malformed) {
      break;
    }
    if (i + 1 == [a length]) {
      PASS([received count] == 1, "the first message is there once it is complete");
    }
  }
  PASS(malformed == NO, "split messages are no malformed ones");
  PASS([received count] == 2, "both messages arrive");
  PASS([received count] == 2 && [[received objectAtIndex:0] isEqual:first],
       "a name with control characters arrives unchanged");
  PASS([received count] == 2 && [[received objectAtIndex:1] isEqual:second],
       "numbers arrive unchanged and in order");
  PASS([buffer length] == 0, "nothing is left once all messages are taken");

  [buffer setData:wire];
  [buffer appendBytes:bogus length:sizeof(bogus)];
  taken = GWPrivilegedTakeMessages(buffer, &malformed);
  PASS([taken count] == 2 && malformed, "a message that is no property list is malformed");

  [buffer setData:GWPrivilegedEncodeMessage([NSArray arrayWithObject:[NSNumber numberWithInt:1]])];
  taken = GWPrivilegedTakeMessages(buffer, &malformed);
  PASS([taken count] == 0 && malformed, "a message must start with its name");

  [arp release];
  return 0;
}
