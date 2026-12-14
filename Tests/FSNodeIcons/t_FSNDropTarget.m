/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Which folders files can be dropped or pasted into: not the folder they
 * are in, not one of them or a folder inside one of them, and not a folder
 * that would put one of them onto a folder of the same name.  Every view
 * that takes drops or pastes asks these rules. */

#import "FSNFunctions.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* Stands in for the desktop application a drop is handed to. */
@interface DropRecorder : NSObject
{
@public
  NSDictionary *performed;
  NSString *remoteDestination;
}
@end

@implementation DropRecorder
+ (id)sharedRecorder
{
  static DropRecorder *shared = nil;

  if (shared == nil)
    {
      shared = [DropRecorder new];
    }
  return shared;
}
- (NSString *)trashPath
{
  return @"/home/u/.Trash";
}
- (void)performFileOperation:(NSDictionary *)info
{
  ASSIGN(performed, info);
}
- (void)concludeRemoteFilesDragOperation:(NSData *)data atLocalPath:(NSString *)path
{
  ASSIGN(remoteDestination, path);
}
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_FSNDropTarget_%d", (int)getpid()]];
  NSString *a = [dir stringByAppendingPathComponent:@"A"];
  NSString *b = [dir stringByAppendingPathComponent:@"B"];
  NSString *inner = [a stringByAppendingPathComponent:@"Inner"];
  NSString *same = [inner stringByAppendingPathComponent:@"B"];
  NSString *file = [inner stringByAppendingPathComponent:@"file"];
  FSNode *dirNode;

  [fm removeFileAtPath:dir handler:nil];
  [fm createDirectoryAtPath:dir attributes:nil];
  [fm createDirectoryAtPath:a attributes:nil];
  [fm createDirectoryAtPath:b attributes:nil];
  [fm createDirectoryAtPath:inner attributes:nil];
  [fm createDirectoryAtPath:same attributes:nil];
  [fm createFileAtPath:file contents:[NSData data] attributes:nil];
  dirNode = [FSNode nodeWithPath:dir];

  PASS(FSNPathsCanGoIntoFolder([NSArray arrayWithObject:b], a),
       "a folder can go into a sibling");
  PASS(FSNPathsCanGoIntoFolder([NSArray arrayWithObject:b], dir) == NO,
       "but not into the folder it already is in");
  PASS(FSNPathsCanGoIntoFolder([NSArray arrayWithObject:a], a) == NO,
       "nor into itself");
  PASS(FSNPathsCanGoIntoFolder([NSArray arrayWithObject:a], inner) == NO,
       "nor into a folder inside it");
  PASS(FSNPathsCanGoIntoFolder([NSArray array], a) == NO, "nothing cannot go anywhere");

  PASS(FSNDropClashesWithSubfolder(dirNode, [NSArray arrayWithObject:same]),
       "a folder from inside lands on a folder of its name");
  PASS(FSNDropClashesWithSubfolder(dirNode, [NSArray arrayWithObject:file]) == NO,
       "a name no folder in it has does not");
  PASS(FSNDropClashesWithSubfolder([FSNode nodeWithPath:inner], [NSArray arrayWithObject:b])
         == NO,
       "files from outside never clash");
  PASS(FSNPathsCanDropIntoFolder([NSArray arrayWithObject:b], [FSNode nodeWithPath:a]),
       "a drop of a sibling into a folder is taken");
  PASS(FSNPathsCanDropIntoFolder([NSArray arrayWithObject:a], [FSNode nodeWithPath:a]) == NO,
       "a drop into itself is refused");
  PASS(FSNPathsCanDropIntoFolder([NSArray arrayWithObject:same], dirNode) == NO,
       "a drop landing on a folder of its name is refused");

  /* What the drop then does with them. */
  PASS([FSNFileOperationForDrop(@"/home/u/.Trash", @"/home/u/.Trash", NSDragOperationMove)
           isEqual:@"WorkspaceRecycleOutOperation"],
       "items from the Trash are put back, whatever the drag");
  PASS([FSNFileOperationForDrop(a, @"/home/u/.Trash", NSDragOperationMove)
           isEqual:NSWorkspaceMoveOperation],
       "a move moves");
  PASS([FSNFileOperationForDrop(a, @"/home/u/.Trash", NSDragOperationCopy)
           isEqual:NSWorkspaceCopyOperation],
       "a copy copies");
  PASS([FSNFileOperationForDrop(a, @"/home/u/.Trash", NSDragOperationGeneric)
           isEqual:NSWorkspaceCopyOperation],
       "and so does any other drag");
  PASS([FSNFileOperationForDrop(a, @"/home/u/.Trash", NSDragOperationLink)
           isEqual:FSNLinkDropOperation()],
       "a link drag links");

  {
    NSArray *paths =
        [NSArray arrayWithObjects:file, [inner stringByAppendingPathComponent:@"x"], nil];
    NSDictionary *info = FSNDropOperationInfo(NSWorkspaceCopyOperation, paths, b);

    PASS([[info objectForKey:@"operation"] isEqual:NSWorkspaceCopyOperation],
         "a drop asks for the operation it was given");
    PASS([[info objectForKey:@"source"] isEqual:inner],
         "from the folder of the first dropped path");
    PASS([[info objectForKey:@"destination"] isEqual:b], "into the drop folder");
    NSArray *names = [NSArray arrayWithObjects:@"file", @"x", nil];

    PASS([[info objectForKey:@"files"] isEqual:names], "naming the dropped files");
  }

  {
    DropRecorder *app = [[DropRecorder new] autorelease];
    NSPasteboard *pb = [NSPasteboard pasteboardWithUniqueName];

    [pb declareTypes:[NSArray arrayWithObject:NSFilenamesPboardType] owner:nil];
    [pb setPropertyList:[NSArray arrayWithObject:file] forType:NSFilenamesPboardType];
    FSNPerformDrop(app, pb, b, NSDragOperationMove);
    PASS([[app->performed objectForKey:@"operation"] isEqual:NSWorkspaceMoveOperation]
             && [[app->performed objectForKey:@"destination"] isEqual:b],
         "a drop of local files moves them into the drop folder");
    PASS(app->remoteDestination == nil, "without treating them as remote files");

    DESTROY(app->performed);
    [pb declareTypes:[NSArray arrayWithObject:@"GWRemoteFilenamesPboardType"] owner:nil];
    [pb setData:[NSData data] forType:@"GWRemoteFilenamesPboardType"];
    FSNPerformDrop(app, pb, b, NSDragOperationMove);
    PASS([app->remoteDestination isEqual:b] && app->performed == nil,
         "files from another host are handed over for copying instead");

    PASS(FSNDraggedPaths(pb, NO) == nil, "a view that takes no remote files sees nothing dragged");
    [pb setData:[NSArchiver archivedDataWithRootObject:
                                [NSDictionary dictionaryWithObject:[NSArray arrayWithObject:file]
                                                            forKey:@"paths"]]
        forType:@"GWRemoteFilenamesPboardType"];
    PASS([FSNDraggedPaths(pb, YES) isEqual:[NSArray arrayWithObject:file]],
         "the others see the remote paths");
    [pb declareTypes:[NSArray arrayWithObject:NSFilenamesPboardType] owner:nil];
    [pb setPropertyList:[NSArray arrayWithObject:b] forType:NSFilenamesPboardType];
    PASS([FSNDraggedPaths(pb, NO) isEqual:[NSArray arrayWithObject:b]],
         "and every view sees local files");
    [pb releaseGlobally];
  }

  {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

    [defaults removeObjectForKey:@"DesktopApplicationName"];
    PASS(FSNDesktopApplication() == nil, "outside Workspace there is no desktop application");
    [defaults setObject:@"DropRecorder" forKey:@"DesktopApplicationName"];
    [defaults setObject:@"sharedRecorder" forKey:@"DesktopApplicationSelName"];
    PASS(FSNDesktopApplication() == [DropRecorder sharedRecorder],
         "the views find the desktop application the defaults name");
    [defaults removeObjectForKey:@"DesktopApplicationName"];
    [defaults removeObjectForKey:@"DesktopApplicationSelName"];
  }

  [fm removeFileAtPath:dir handler:nil];
  [arp release];
  return 0;
}
