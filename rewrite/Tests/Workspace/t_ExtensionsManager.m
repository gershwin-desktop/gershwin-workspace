/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The extension manager's own bookkeeping (S-EXT-010, S-EXT-012,
 * S-EXT-027): a bundle that does not load is left out, an extension that
 * raised three times is not called again, and many badge changes in one
 * pass post one notice.  Extensions are put in by hand; no bundle is
 * built. */

#import "GWExtensionsManager.h"
#import "GWLegacyExtension.h"
#import "Testing.h"
#include <unistd.h>

/* The application's copy engine is not linked here; the manager only names
 * it when an extension asks for a copy, which these tests never do. */
@interface GWOperations : NSObject
+ (instancetype)sharedOperations;
- (BOOL)transferPaths:(NSArray *)paths
             toFolder:(NSString *)folder
            operation:(NSDragOperation)operation
                error:(NSString **)error;
@end

@implementation GWOperations
+ (instancetype)sharedOperations
{
  return nil;
}
- (BOOL)transferPaths:(NSArray *)paths
             toFolder:(NSString *)folder
            operation:(NSDragOperation)operation
                error:(NSString **)error
{
  return NO;
}
@end

/* Counts what the manager asks it, and raises on demand. */
@interface CountingExtension : NSObject <GWWorkspaceExtension>
@property (nonatomic) NSUInteger calls;
@property (nonatomic) BOOL raises;
@end

@implementation CountingExtension
- (NSImage *)extensionBadgeImageForPath:(NSString *)path
{
  self.calls++;
  if (self.raises) {
    [NSException raise:NSInternalInconsistencyException format:@"broken"];
  }
  return nil;
}
- (NSInteger)extensionBadgeCountForPath:(NSString *)path
{
  return 2;
}
@end

/* An extension written to the shipping application's documented protocol
 * (S-EXT-030), declared here as its own copy of the header declares it. */
@protocol GWorkspaceExtension <NSObject>
@optional
- (BOOL)extensionCanHandleNodes:(NSArray *)nodes;
- (void)extensionAppendToContextMenu:(NSMenu *)menu forNodes:(NSArray *)nodes;
- (NSImage *)badgeImageForNode:(id)node;
@end

@interface OldStyleExtension : NSObject <GWorkspaceExtension>
@property (nonatomic, retain) NSMutableArray *seen;
@end

@implementation OldStyleExtension
- (BOOL)extensionCanHandleNodes:(NSArray *)nodes
{
  self.seen = [NSMutableArray array];
  for (id node in nodes) {
    [self.seen addObject:@[ [node path], [node name], @([node isDirectory]), [node parentPath] ]];
  }
  return [[nodes firstObject] isDirectory];
}
- (NSImage *)badgeImageForNode:(id)node
{
  return [[node name] hasPrefix:@"marked"]
             ? [[[NSImage alloc] initWithSize:NSMakeSize(8, 8)] autorelease]
             : nil;
}
@end

@interface OldStyleChild : OldStyleExtension
@end

@implementation OldStyleChild
- (void)extensionAppendToContextMenu:(NSMenu *)menu forNodes:(NSArray *)nodes
{
}
@end

/* What the manager keeps privately, reached the way the tests of other
 * classes do: by name. */
@interface GWExtensionsManager (Driven)
- (void)loadBundleAtPath:(NSString *)path;
@end

@interface NoticeCounter : NSObject
@property (nonatomic) NSUInteger notices;
- (void)notice:(NSNotification *)note;
@end

@implementation NoticeCounter
- (void)notice:(NSNotification *)note
{
  self.notices++;
}
@end

static void Put(GWExtensionsManager *manager, NSString *name, id instance)
{
  Class loadedClass = NSClassFromString(@"GWLoadedExtension");
  id loaded = [[[loadedClass alloc] init] autorelease];
  [loaded setValue:name forKey:@"name"];
  [loaded setValue:instance forKey:@"instance"];
  [[manager valueForKey:@"_extensions"] addObject:loaded];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_ExtensionsManager-%d",
                                                                (int)getpid()]];

  START_SET("S-EXT-010 a bundle that does not load is left out")
  [files createDirectoryAtPath:[root stringByAppendingPathComponent:@"Empty.gwext"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  NSString *noCode = [root stringByAppendingPathComponent:@"NoCode.gwext/Contents"];
  [files createDirectoryAtPath:noCode withIntermediateDirectories:YES attributes:nil error:NULL];
  [@{ @"CFBundleName" : @"NoCode", @"NSPrincipalClass" : @"NSObject" }
      writeToFile:[noCode stringByAppendingPathComponent:@"Info.plist"]
       atomically:NO];
  GWExtensionsManager *manager = [[[GWExtensionsManager alloc] init] autorelease];
  [manager loadBundleAtPath:[root stringByAppendingPathComponent:@"Empty.gwext"]];
  [manager loadBundleAtPath:[root stringByAppendingPathComponent:@"NoCode.gwext"]];
  [manager loadBundleAtPath:[root stringByAppendingPathComponent:@"Missing.gwext"]];
  PASS([[manager loadedNames] count] == 0,
       "an empty folder, a bundle without code and a missing one are left out");
  Put(manager, @"Counting", [[CountingExtension new] autorelease]);
  [manager loadBundleAtPath:[root stringByAppendingPathComponent:@"Empty.gwext"]];
  PASS_EQUAL([manager loadedNames], (@[ @"Counting" ]),
             "a bad bundle leaves the extensions already loaded alone");
  [files removeItemAtPath:root error:NULL];
  END_SET("S-EXT-010 a bundle that does not load is left out")

  START_SET("S-EXT-030 extensions of the older protocol")
  PASS(GWLegacyExtensionClassIsUsable([OldStyleExtension class]) &&
           GWLegacyExtensionClassIsUsable([OldStyleChild class]) &&
           !GWLegacyExtensionClassIsUsable([CountingExtension class]) &&
           !GWLegacyExtensionClassIsUsable(Nil),
       "a class is of the older protocol when it, or a class above it, adopts it by name");
  PASS([GWLegacyExtensionReplacedNames() containsObject:@"GitContextMenu"] &&
           [GWLegacyExtensionReplacedNames() containsObject:@"CloudContextMenu"],
       "the shipping application's own Git and Cloud extensions are replaced, not loaded");
  PASS([[[GWLegacyExtensionSearchFolders() lastObject] lastPathComponent]
           isEqualToString:@"Bundles"],
       "they are looked for in the Bundles folders, where the shipping application finds them");
  NSString *dir = [root stringByAppendingPathComponent:@"Repo"];
  [files createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  OldStyleExtension *old = [[OldStyleExtension new] autorelease];
  GWLegacyExtension *wrapped = [[[GWLegacyExtension alloc] initWithExtension:old] autorelease];
  PASS(![wrapped extensionCanHandlePaths:@[ dir ]],
       "an extension without menu items is not asked for them");
  OldStyleChild *child = [[OldStyleChild new] autorelease];
  GWLegacyExtension *asks = [[[GWLegacyExtension alloc] initWithExtension:child] autorelease];
  NSString *file = [root stringByAppendingPathComponent:@"marked.txt"];
  NSArray *both = @[ dir, file ];
  PASS([asks extensionCanHandlePaths:both], "its answer for the nodes of the paths is the answer");
  PASS([child.seen count] == 2 && [child.seen[0][0] isEqual:dir] && [child.seen[1][0] isEqual:file],
       "the nodes come in selection order");
  PASS(![asks extensionCanHandlePaths:@[ file ]], "and a NO stays a NO");
  GWLegacyNode *node = [GWLegacyNode nodeWithPath:dir];
  PASS([[node path] isEqualToString:dir] && [[node name] isEqualToString:@"Repo"] &&
           [node isDirectory] && ![node isPlain] && ![node isLink] && [node isValid] &&
           [[node parentPath] isEqualToString:root] && [[[node parent] path] isEqualToString:root],
       "a node answers the calls the documentation names from the file system");
  GWExtensionsManager *mixed = [[[GWExtensionsManager alloc] init] autorelease];
  Put(mixed, @"Old", wrapped);
  PASS([mixed badgeImageForPath:[root stringByAppendingPathComponent:@"marked.txt"]] != nil &&
           [mixed badgeImageForPath:dir] == nil,
       "its badge for a node is the badge of the path");
  [files removeItemAtPath:root error:NULL];
  END_SET("S-EXT-030 extensions of the older protocol")

  START_SET("S-EXT-012 three failures turn an extension off")
  GWExtensionsManager *busy = [[[GWExtensionsManager alloc] init] autorelease];
  CountingExtension *broken = [[CountingExtension new] autorelease];
  CountingExtension *sound = [[CountingExtension new] autorelease];
  broken.raises = YES;
  Put(busy, @"Broken", broken);
  Put(busy, @"Sound", sound);
  [busy badgeImageForPath:@"/tmp/a"];
  [busy badgeImageForPath:@"/tmp/a"];
  PASS(broken.calls == 2 && sound.calls == 2,
       "an extension that raised twice is still called");
  [busy badgeImageForPath:@"/tmp/a"];
  PASS(broken.calls == 3, "the third failure is its last call");
  [busy badgeImageForPath:@"/tmp/a"];
  [busy badgeCountForPath:@"/tmp/a"];
  PASS(broken.calls == 3, "after three failures it is not called again");
  PASS(sound.calls == 4, "the others go on being called");
  PASS([busy badgeCountForPath:@"/tmp/a"] == 2,
       "and still answer, as the failed one does not take part");
  PASS_EQUAL([busy loadedNames], (@[ @"Broken", @"Sound" ]),
             "it stays loaded until the next start, only silent");
  END_SET("S-EXT-012 three failures turn an extension off")

  START_SET("S-EXT-027 many badge changes post one notice")
  NoticeCounter *counter = [[NoticeCounter new] autorelease];
  GWExtensionsManager *notifier = [[[GWExtensionsManager alloc] init] autorelease];
  [[NSNotificationCenter defaultCenter] addObserver:counter
                                           selector:@selector(notice:)
                                               name:GWExtensionBadgesDidChangeNotification
                                             object:notifier];
  for (int i = 0; i < 5; i++) {
    [notifier extensionBadgesDidChange];
  }
  PASS(counter.notices == 0, "nothing is posted inside the pass");
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
  PASS(counter.notices == 1, "five changes in one pass draw the icons once");
  [notifier extensionBadgesDidChange];
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
  PASS(counter.notices == 2, "a later change posts again");
  [[NSNotificationCenter defaultCenter] removeObserver:counter];
  END_SET("S-EXT-027 many badge changes post one notice")

  [pool release];
  return 0;
}
