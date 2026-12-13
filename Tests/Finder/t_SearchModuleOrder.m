/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The search tool asks the cheap questions about a file first: its name,
 * kind, dates and size come with the directory listing, the metadata needs
 * the metadata store, and the contents need the whole file read.  A file
 * that fails a cheap check is never opened. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#include "../../Tools/searchtool/SearchModuleOrder.m"

@interface StubModule : NSObject
{
@public
  NSString *name;
  BOOL metadata;
  BOOL contents;
}
@end

@implementation StubModule
- (BOOL)metadataModule
{
  return metadata;
}
- (BOOL)readsFileContents
{
  return contents;
}
@end

/* A module of a bundle older than the question about the contents. */
@interface OlderStubModule : NSObject
{
@public
  NSString *name;
}
@end

@implementation OlderStubModule
- (BOOL)metadataModule
{
  return NO;
}
@end

static StubModule *stub(NSString *name, BOOL metadata, BOOL contents)
{
  StubModule *m = [[StubModule new] autorelease];

  m->name = name;
  m->metadata = metadata;
  m->contents = contents;
  return m;
}

static NSArray *names(NSArray *modules)
{
  NSMutableArray *result = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [modules count]; i++) {
    [result addObject:((StubModule *)[modules objectAtIndex:i])->name];
  }
  return result;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  OlderStubModule *older = [[OlderStubModule new] autorelease];
  NSArray *found;

  older->name = @"Older";
  found = GWSearchModulesCheapestFirst([NSArray
    arrayWithObjects:stub(@"Contents", NO, YES), stub(@"Annotations", YES, NO),
                     stub(@"Name", NO, NO), older, stub(@"Size", NO, NO), nil]);
  PASS_EQUAL(names(found),
             ([NSArray arrayWithObjects:@"Name", @"Older", @"Size", @"Annotations", @"Contents", nil]),
             "the file's own attributes first, in their order, then the metadata, the contents last");

  [arp release];
  return 0;
}
