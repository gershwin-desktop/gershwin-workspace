/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Stand-ins for the operations engine and the two window controllers that
 * the alias commands extend, so the commands build as they are without a
 * window.  The engine records what it is asked. */

#import "GWAliasCommands.h"
#import "GWOperations.h"

#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wprotocol"
#pragma clang diagnostic ignored "-Wobjc-protocol-property-synthesis"

NSMutableArray *GWStubStartedRequests(void)
{
  static NSMutableArray *requests;
  if (requests == nil) {
    requests = [[NSMutableArray alloc] init];
  }
  return requests;
}

@implementation GWOperations
@synthesize host = _host;
@synthesize queue = _queue;

+ (instancetype)sharedOperations
{
  static GWOperations *shared;
  if (shared == nil) {
    shared = [[GWOperations alloc] init];
  }
  return shared;
}

- (NSArray *)startAll:(NSArray *)requests error:(NSString **)error
{
  [GWStubStartedRequests() addObjectsFromArray:requests];
  return nil;
}

- (void)afterOperation:(GWOperation *)operation perform:(void (^)(void))block
{
}
@end

@implementation GWDesktopWindowController
@end

@implementation GWViewerWindowController
@end
