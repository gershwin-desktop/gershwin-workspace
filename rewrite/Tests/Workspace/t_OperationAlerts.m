/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Which alerts an operation's end may raise: none for informational
 * results (S-OPS-112, Q-B-0100) and one for an error that is not about one
 * item (S-OPS-113). */

#import "GWOperations.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

extern NSMutableArray *GWStubAsked(void);
extern void GWStubAnswer(NSUInteger index, BOOL checked);

/* Answers every item error with Skip, as a user pressing the default
 * button does. */
@interface Skipper : NSObject <GWOperationDelegate>
@end

@implementation Skipper
- (void)operation:(GWOperation *)operation confirmWithReply:(void (^)(BOOL))reply
{
  reply(YES);
}
- (void)operation:(GWOperation *)operation
    resolveConflict:(GWOperationConflict *)conflict
              reply:(void (^)(GWConflictChoice, BOOL))reply
{
  reply(GWConflictChoiceStop, NO);
}
- (void)operation:(GWOperation *)operation
      handleError:(NSError *)error
            reply:(void (^)(GWErrorChoice))reply
{
  reply(GWErrorChoiceSkip);
}
@end

static NSString *P(NSString *folder, NSString *name)
{
  return [folder stringByAppendingPathComponent:name];
}

static void MakeSocket(NSString *path)
{
  struct sockaddr_un address;
  memset(&address, 0, sizeof(address));
  address.sun_family = AF_UNIX;
  strncpy(address.sun_path, [path fileSystemRepresentation], sizeof(address.sun_path) - 1);
  int fd = socket(AF_UNIX, SOCK_STREAM, 0);
  if (fd >= 0) {
    bind(fd, (struct sockaddr *)&address, sizeof(address));
    close(fd);
  }
}

static void Wait(GWOperation *op)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:15];
  while (op.state != GWOperationStateDone && op.state != GWOperationStateFailed &&
         [end timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
}

/* The entries of the stand-in that were alerts or notices, not questions. */
static NSUInteger AlertsAsked(void)
{
  NSUInteger count = 0;
  for (NSDictionary *entry in GWStubAsked()) {
    if ([entry objectForKey:@"tell"] != nil || [entry objectForKey:@"note"] != nil) {
      count++;
    }
  }
  return count;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwalerts%d", getpid()]];
  NSFileManager *fm = [NSFileManager defaultManager];
  [fm createDirectoryAtPath:P(root, @"src/tree")
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  [fm createDirectoryAtPath:P(root, @"dst")
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  [@"data" writeToFile:P(root, @"src/tree/a.txt")
            atomically:NO
              encoding:NSUTF8StringEncoding
                 error:NULL];
  /* A socket is not copied: one item that cannot be copied. */
  MakeSocket(P(root, @"src/tree/sock"));
  [@"x" writeToFile:P(root, @"src/b.txt") atomically:NO encoding:NSUTF8StringEncoding error:NULL];

  GWTrash *trash = [[GWTrash alloc] initWithPath:P(root, @"Trash")];
  GWOperationQueue *queue = [[GWOperationQueue alloc] initWithTrash:trash];
  queue.protectedPaths = @[];
  queue.postsDistributedNotifications = NO;
  GWOperations *ops = [[GWOperations alloc] init];
  Skipper *skipper = [[Skipper new] autorelease];
  GWOperation *op = nil;
  GWOperationRequest *request = nil;
  NSDictionary *alert = nil;

  START_SET("S-OPS-112 Q-B-0100 a partial result opens no alert")
  [GWStubAsked() removeAllObjects];
  GWStubAnswer(0, NO);
  op = [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindCopy
                                                      source:P(root, @"src")
                                                 destination:P(root, @"dst")
                                                       names:@[ @"tree", @"b.txt" ]]
                delegate:skipper
                   error:NULL];
  Wait(op);
  PASS(op != nil && op.state == GWOperationStateDone,
       "the copy ends done though an item was skipped")
  PASS([op.skippedPaths count] > 0, "an item was skipped")
  [ops operationDidFinish:op];
  PASS(AlertsAsked() == 0, "the end of a partial copy raises no alert or notice")
  PASS([GWStubAsked() count] == 0, "and asks nothing more")
  END_SET("S-OPS-112 Q-B-0100 a partial result opens no alert")

  START_SET("S-OPS-112 a clean end opens no alert")
  [GWStubAsked() removeAllObjects];
  op = [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindCopy
                                                      source:P(root, @"src")
                                                 destination:P(root, @"dst")
                                                       names:@[ @"b.txt" ]]
                delegate:nil
                   error:NULL];
  Wait(op);
  [ops operationDidFinish:op];
  PASS(AlertsAsked() == 0, "a finished operation with no error raises no alert")
  END_SET("S-OPS-112 a clean end opens no alert")

  START_SET("S-OPS-113 an error that is not about one item shows one alert")
  [GWStubAsked() removeAllObjects];
  /* The Trash cannot be made (its parent is a file): a failure that is not
   * about any one item. */
  [@"x" writeToFile:P(root, @"notafolder") atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  GWTrash *blocked = [[GWTrash alloc] initWithPath:P(root, @"notafolder/Trash")];
  GWOperationQueue *other = [[GWOperationQueue alloc] initWithTrash:blocked];
  other.protectedPaths = @[];
  other.postsDistributedNotifications = NO;
  request = [GWOperationRequest requestWithKind:GWOperationKindTrash
                                         source:P(root, @"src")
                                    destination:nil
                                          names:@[ @"b.txt" ]];
  op = [other addRequest:request delegate:skipper error:NULL];
  Wait(op);
  PASS(op != nil && op.state == GWOperationStateFailed && op.error != nil,
       "the operation fails with an error")
  [ops operationDidFinish:op];
  PASS(AlertsAsked() == 1, "exactly one alert")
  alert = [GWStubAsked() lastObject];
  PASS_EQUAL([alert objectForKey:@"title"], @"The operation can\u2019t be completed.", "its title")
  PASS([[alert objectForKey:@"text"] length] > 0, "its text is the reason")
  PASS([alert objectForKey:@"tell"] != nil, "it is an alert with one OK button")
  END_SET("S-OPS-113 an error that is not about one item shows one alert")

  START_SET("S-CORE-079 a queued rename of an item in the Trash is refused")
  /* The refusal comes before anything is looked up, so the item need not
   * exist; the shared queue's Trash is the one asked. */
  NSString *trashed =
      [[[[GWOperationQueue sharedQueue] trash] path] stringByAppendingPathComponent:@"a.txt"];
  NSString *told = nil;
  PASS(![ops renamePath:trashed toName:@"b.txt" error:&told], "the rename is not made");
  PASS_EQUAL(told, @"An item in the Trash cannot be renamed.", "and the user is told why");
  END_SET("S-CORE-079 a queued rename of an item in the Trash is refused")

  [fm removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
