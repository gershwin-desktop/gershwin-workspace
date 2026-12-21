/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Quirk cards about selection identity, arrow keys, path containment, sizes
 * on disk, name folding, alias files and the stored list columns:
 * Q-A-0186, Q-A-0193, Q-A-0204, Q-A-0227, Q-A-0260, Q-A-0272, Q-A-0274,
 * Q-A-0277. */

#import "GWAlias.h"
#import "GWCollectionRules.h"
#import "GWFolderViewState.h"
#import "GWItemInfo.h"
#import "GWItemPrivate.h"
#import "GWSort.h"
#import "OpsTestSupport.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <sys/stat.h>
#include <unistd.h>

/* Defaults that live in memory only, so the view state never touches the
 * user's own. */
@interface A3Defaults : NSUserDefaults {
  NSMutableDictionary *_store;
}
@end

@implementation A3Defaults
- (NSMutableDictionary *)store
{
  if (_store == nil) {
    _store = [[NSMutableDictionary alloc] init];
  }
  return _store;
}
- (id)objectForKey:(NSString *)key
{
  return [[self store] objectForKey:key];
}
- (void)setObject:(id)value forKey:(NSString *)key
{
  [[self store] setObject:value forKey:key];
}
- (void)removeObjectForKey:(NSString *)key
{
  [[self store] removeObjectForKey:key];
}
- (BOOL)boolForKey:(NSString *)key
{
  return [[[self store] objectForKey:key] boolValue];
}
- (NSArray *)arrayForKey:(NSString *)key
{
  id value = [[self store] objectForKey:key];
  return [value isKindOfClass:[NSArray class]] ? value : nil;
}
- (NSDictionary *)dictionaryForKey:(NSString *)key
{
  id value = [[self store] objectForKey:key];
  return [value isKindOfClass:[NSDictionary class]] ? value : nil;
}
@end

static NSInteger CodeOf(GWOperationQueue *queue, GWOperationRequest *request)
{
  NSError *error = nil;
  GWOperation *op = [queue addRequest:request delegate:nil error:&error];
  if (op != nil) {
    SpinUntilDone(@[ op ], 10);
    return 0;
  }
  return [error code];
}

int main(void)
{
  @autoreleasepool {
    NSString *root = MakeTempFolder();
    struct stat st;
    NSString *link = P(root, @"link.txt");

    START_SET("Q-A-0186 an item is identified by device and inode, a link is not followed")
    WriteFile(root, @"target.txt", 100000);
    NSString *target = P(root, @"target.txt");
    symlink([target fileSystemRepresentation], [link fileSystemRepresentation]);
    GWItem *original = [GWItem itemAtPath:target];
    GWItem *viaLink = [GWItem itemAtPath:link];
    stat([target fileSystemRepresentation], &st);
    PASS([original.identity
             isEqual:[GWItemIdentity identityWithDevice:(unsigned long long)st.st_dev
                                                  inode:(unsigned long long)st.st_ino]],
         "an item's identity is its device and inode")
    PASS(![viaLink.identity isEqual:original.identity], "a link has an identity of its own")
    NSString *renamed = P(root, @"renamed.txt");
    rename([target fileSystemRepresentation], [renamed fileSystemRepresentation]);
    PASS([[GWItem itemAtPath:renamed].identity isEqual:original.identity],
         "a rename keeps the identity")
    END_SET("Q-A-0186 an item is identified by device and inode, a link is not followed")

    START_SET("Q-A-0193 a lined-up item is chosen before a nearer one off course")
    NSArray *rects = @[
      [NSValue valueWithRect:NSMakeRect(0, 0, 50, 50)],
      [NSValue valueWithRect:NSMakeRect(400, 0, 50, 50)],
      [NSValue valueWithRect:NSMakeRect(60, 60, 50, 50)]
    ];
    PASS(GWNearestRectInDirection(rects, 0, 1) == 1,
         "the lined-up item far to the right wins over the near one off course")
    PASS(GWNearestRectInDirection(rects, 1, 0) == 0,
         "going left, the nearest lined-up item is the first")
    PASS(GWNearestRectInDirection(@[ rects[0], rects[2] ], 0, 1) == 1,
         "with nothing in line, the one within 45 degrees counts")
    PASS(
        GWNearestRectInDirection(@[ rects[0], [NSValue valueWithRect:NSMakeRect(60, 200, 50, 50)] ],
                                 0, 1) == NSNotFound,
        "an item more than 45 degrees off the arrow does not")
    END_SET("Q-A-0193 a lined-up item is chosen before a nearer one off course")

    START_SET("Q-A-0204 containment is judged by whole path components")
    GWOperationQueue *queue = MakeQueue(root);
    MakeFolder(root, @"box");
    MakeFolder(root, @"box2");
    PASS(CodeOf(queue, [GWOperationRequest requestWithKind:GWOperationKindMove
                                                    source:root
                                               destination:P(root, @"box2")
                                                     names:@[ @"box" ]]) == 0,
         "a folder moves into a sibling whose name starts with its own name")
    PASS(Exists(P(root, @"box2/box")), "and it is there")
    MakeFolder(P(root, @"box2/box"), @"inner");
    PASS(CodeOf(queue, [GWOperationRequest requestWithKind:GWOperationKindMove
                                                    source:P(root, @"box2")
                                               destination:P(root, @"box2/box/inner")
                                                     names:@[ @"box" ]]) ==
             GWOperationErrorIntoItself,
         "a folder still cannot move into itself")
    END_SET("Q-A-0204 containment is judged by whole path components")

    START_SET("Q-A-0227 the size on disk is the blocks used, a link is not followed")
    WriteFile(root, @"blocks.bin", 5000);
    GWItemInfo *info = [GWItemInfo infoForPath:P(root, @"blocks.bin")];
    stat([P(root, @"blocks.bin") fileSystemRepresentation], &st);
    PASS(info.sizeOnDisk == (unsigned long long)st.st_blocks * 512, "the blocks used times 512")
    PASS(info.size == 5000, "beside the size in bytes")
    GWItemInfo *linkInfo = [GWItemInfo infoForPath:link];
    lstat([link fileSystemRepresentation], &st);
    PASS(linkInfo.sizeOnDisk == (unsigned long long)st.st_blocks * 512 &&
             linkInfo.sizeOnDisk < 100000,
         "a link counts as itself, not as what it leads to")
    END_SET("Q-A-0227 the size on disk is the blocks used, a link is not followed")

    START_SET("Q-A-0260 the stored list columns carry Finder's names in Finder's order")
    A3Defaults *defaults = [[[A3Defaults alloc] init] autorelease];
    MakeFolder(root, @"listed");
    GWFolderViewState *state = [[[GWFolderViewState alloc] initWithFolder:P(root, @"listed")
                                                                  spatial:NO
                                                                 defaults:defaults] autorelease];
    NSDictionary *columns = [state option:@"columns" ofRecord:GWViewRecordList];
    NSArray *order = [columns keysSortedByValueUsingComparator:^NSComparisonResult(id a, id b) {
      return [[a objectForKey:@"index"] compare:[b objectForKey:@"index"]];
    }];
    PASS_EQUAL(order, (@[
                 @"name", @"dateModified", @"dateCreated", @"size", @"kind", @"label", @"version",
                 @"comments", @"dateLastOpened"
               ]),
               "the default order uses the names of the lsvp record")
    END_SET("Q-A-0260 the stored list columns carry Finder's names in Finder's order")

    START_SET("Q-A-0272 a sort folds each display name once")
    WriteFile(root, @"Zed.txt", 1);
    WriteFile(root, @"alpha.txt", 1);
    GWItem *zed = [GWItem itemAtPath:P(root, @"Zed.txt")];
    GWItem *alpha = [GWItem itemAtPath:P(root, @"alpha.txt")];
    NSString *first = [zed foldedDisplayName];
    NSArray *sorted = GWSortedItems(@[ zed, alpha ], GWSortByName, YES);
    PASS([[sorted firstObject] isEqual:alpha], "alpha sorts before Zed")
    PASS([zed foldedDisplayName] == first && [zed foldedDisplayName] == [zed foldedDisplayName],
         "the folded name is kept, not computed again for every comparison")
    END_SET("Q-A-0272 a sort folds each display name once")

    /* The old rule that only an empty file is an alias is not kept: an
     * alias written by current systems keeps its bookmark in the data
     * fork, and the Finder flag alone decides (S-ALIAS-001). */
    START_SET("Q-A-0274 Q-A-0277 the Finder flag, not an empty file, makes an alias")
    WriteFile(root, @"orig.txt", 10);
    NSString *aliased = P(root, @"empty-alias");
    WriteText(aliased, @"");
    GWAlias *alias = [GWAlias aliasForPath:P(root, @"orig.txt")];
    BOOL stored = [GWAlias storeFinderInfo:[alias finderInfo]
                              resourceFork:[GWAlias resourceForkWithRecord:[alias record]]
                                    atPath:aliased
                                useSidecar:YES
                                     error:NULL];
    PASS(stored && [GWAlias isAliasFileAtPath:aliased], "an empty file with the record is an alias")
    NSString *full = P(root, @"full-alias");
    WriteText(full, @"data in the data fork");
    stored = [GWAlias storeFinderInfo:[alias finderInfo]
                         resourceFork:[GWAlias resourceForkWithRecord:[alias record]]
                               atPath:full
                           useSidecar:YES
                                error:NULL];
    PASS(stored, "the metadata goes next to a file that has contents")
    PASS([GWAlias isAliasFileAtPath:full], "a file with contents and the flag is an alias")
    PASS([[GWItem itemAtPath:full] isAlias], "and its item shows the alias badge")
    END_SET("Q-A-0274 Q-A-0277 the Finder flag, not an empty file, makes an alias")

    RemoveFolder(root);
  }
  return 0;
}
