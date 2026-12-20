/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Results are a snapshot (Search.md S-SRCH-231): a result the user deleted or
 * moved leaves the list on the file system change notice, without a new search. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWSearchController.h"
#import "Testing.h"

void GWSaveSearchSpec(GWSearchSpec *spec, NSString *suggestedName) {}
extern void PostFileSystemChange(NSString *source, NSArray *originalNames);

@interface SnapHost : NSObject <GWSearchHost>
@property (nonatomic, copy) NSString *folder;
@property (nonatomic) NSUInteger changes;
@end

@implementation SnapHost
- (NSString *)searchFolderPath
{
  return _folder;
}
- (void)searchDidChange
{
  _changes++;
}
- (void)searchShouldEnd
{
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-SRCH-231 results are a snapshot")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-snapshot-%d", getpid()]]
      stringByResolvingSymlinksInPath];
  NSString *other = [root stringByAppendingPathComponent:@"other"];
  [files createDirectoryAtPath:other withIntermediateDirectories:YES attributes:nil error:NULL];
  NSMutableArray *items = [NSMutableArray array];
  for (NSString *name in @[ @"a.txt", @"b.txt", @"c.txt" ]) {
    NSString *path = [root stringByAppendingPathComponent:name];
    [[NSData dataWithBytes:"x" length:1] writeToFile:path atomically:NO];
    [items addObject:[GWItem itemAtPath:path]];
  }
  SnapHost *host = [[SnapHost alloc] init];
  host.folder = root;
  GWSearchController *search = [[GWSearchController alloc] initWithHost:host];
  [search beginInFolder:root];
  /* The results as a finished search would have left them. */
  [search setValue:[items mutableCopy] forKey:@"_items"];
  [search setValue:[items copy] forKey:@"resultItems"];
  NSUInteger before = host.changes;

  [files removeItemAtPath:[root stringByAppendingPathComponent:@"a.txt"] error:NULL];
  [files moveItemAtPath:[root stringByAppendingPathComponent:@"b.txt"]
                 toPath:[other stringByAppendingPathComponent:@"b.txt"]
                  error:NULL];
  /* As the operations post it: the folder and the names they took away. */
  PostFileSystemChange(root, @[ @"a.txt", @"b.txt" ]);
  PASS([search.resultItems count] == 1 &&
           [[[search.resultItems objectAtIndex:0] path] hasSuffix:@"c.txt"],
       "a deleted and a moved result leave the list");
  PASS(host.changes > before, "the window is told");

  before = host.changes;
  PostFileSystemChange(other, @[ @"x" ]);
  PASS(host.changes == before, "a change that leaves every result alone does not redraw");
  [files removeItemAtPath:[root stringByAppendingPathComponent:@"c.txt"] error:NULL];
  PostFileSystemChange(other, @[ @"x" ]);
  PASS([search.resultItems count] == 1, "only results the operation named are looked at again");
  [search end];
  [files removeItemAtPath:root error:NULL];
  END_SET("S-SRCH-231 results are a snapshot")
  [pool release];
  return 0;
}
