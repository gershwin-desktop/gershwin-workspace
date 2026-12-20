/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Which folders a drag may spring open (S-CORE-094): only a readable,
 * searchable folder that is no package and neither dragged nor inside a
 * dragged item, and a link to a folder opens its target.  The loader is
 * built as it is; only the package test of the operations layer is stood in
 * for. */

#import "GWItemCollectionController.h"
#import "GWOperations.h"
#import "GWSpringLoader.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <sys/stat.h>
#include <unistd.h>

@interface GWSpringLoader (Testing)
- (BOOL)qualifies:(GWItem *)item paths:(NSArray *)paths;
@end

static GWItem *ItemAt(NSString *path, GWItemKind kind, NSUInteger inode)
{
  return [[[GWItem alloc] initWithFolder:[path stringByDeletingLastPathComponent]
                                    name:[path lastPathComponent]
                                    kind:kind
                                identity:[GWItemIdentity identityWithDevice:1
                                                                      inode:inode]] autorelease];
}

static void Make(NSString *path)
{
  [[NSFileManager defaultManager] createDirectoryAtPath:path
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[@"gwspring-"
                                         stringByAppendingString:[[NSProcessInfo processInfo]
                                                                     globallyUniqueString]]]
      stringByResolvingSymlinksInPath];
  Make(root);
  NSString *plain = [root stringByAppendingPathComponent:@"plain"];
  NSString *inner = [plain stringByAppendingPathComponent:@"inner"];
  NSString *package = [root stringByAppendingPathComponent:@"Tool.app"];
  NSString *file = [root stringByAppendingPathComponent:@"file.txt"];
  NSString *link = [root stringByAppendingPathComponent:@"link"];
  NSString *closed = [root stringByAppendingPathComponent:@"closed"];
  Make(inner);
  Make(package);
  Make(closed);
  [@"x" writeToFile:file atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  symlink([plain fileSystemRepresentation], [link fileSystemRepresentation]);
  GWSpringLoader *loader = [GWSpringLoader sharedLoader];

  START_SET("S-CORE-094 which folders spring open")
  PASS([loader qualifies:ItemAt(plain, GWItemKindFolder, 1) paths:@[ file ]],
       "a plain readable folder qualifies");
  PASS(![loader qualifies:nil paths:@[ file ]], "empty space is no folder");
  PASS(![loader qualifies:ItemAt(file, GWItemKindFile, 2) paths:@[ plain ]],
       "a file does not qualify");
  PASS(![loader qualifies:ItemAt(package, GWItemKindFolder, 3) paths:@[ file ]],
       "a package does not qualify");
  PASS([loader qualifies:ItemAt(link, GWItemKindSymbolicLink, 4) paths:@[ file ]],
       "a link to a folder opens its target");
  PASS(![loader qualifies:ItemAt(plain, GWItemKindFolder, 1) paths:@[ plain ]],
       "a folder that is itself dragged does not qualify");
  PASS(![loader qualifies:ItemAt(inner, GWItemKindFolder, 5) paths:@[ plain ]],
       "nor one that lies inside a dragged item");
  PASS(![loader qualifies:ItemAt(link, GWItemKindSymbolicLink, 4) paths:@[ plain ]],
       "nor a link whose target is dragged");
  PASS([loader qualifies:ItemAt(plain, GWItemKindFolder, 1)
                   paths:@[ [root stringByAppendingPathComponent:@"plain2"] ]],
       "a sibling with a longer name is not the dragged one");
  chmod([closed fileSystemRepresentation], 0);
  if (access([closed fileSystemRepresentation], R_OK | X_OK) != 0) {
    PASS(![loader qualifies:ItemAt(closed, GWItemKindFolder, 6) paths:@[ file ]],
         "a folder that cannot be read and searched does not qualify");
  }
  chmod([closed fileSystemRepresentation], 0755);
  END_SET("S-CORE-094 which folders spring open")

  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  [pool drain];
  return 0;
}
