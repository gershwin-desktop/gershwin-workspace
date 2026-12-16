/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* For a system without a native backend (the Windows one is not written
 * yet): it names nothing and tells the stream, whenever asked, that every
 * root must be scanned again.  Costly but correct. */

#import "GWEventBackend.h"

@interface GWStubBackend : NSObject <GWEventBackend>
@property (nonatomic, copy) NSArray *roots;
@end

@implementation GWStubBackend

- (int)descriptor
{
  return -1;
}

- (void)drain:(GWEventEmit)emit
{
  for (NSString *root in _roots) {
    emit(root, kFSEventStreamEventFlagMustScanSubDirs);
  }
}

- (void)close
{
}

@end

id<GWEventBackend> GWMakeStubBackend(NSArray *paths, BOOL recursive, BOOL watchRoot)
{
  GWStubBackend *backend = [[GWStubBackend alloc] init];
  backend.roots = paths;
  return backend;
}
