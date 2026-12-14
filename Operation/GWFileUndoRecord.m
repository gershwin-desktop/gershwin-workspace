/* GWFileUndoRecord.m
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */

#import <AppKit/AppKit.h>

#import "GWFileUndoRecord.h"
#import "FSNAlias.h"

NSString * const GWFileUndoFromKey = @"from";
NSString * const GWFileUndoToKey = @"to";
NSString * const GWFileUndoMergedFolderModeKey = @"mergedFolderMode";
NSString * const GWFileUndoErrorDomain = @"GWFileUndoErrorDomain";
NSString * const GWFileUndoCreateDirOperation = @"WorkspaceCreateDirOperation";
NSString * const GWFileUndoRenameOperation = @"WorkspaceRenameOperation";
NSString * const GWFileUndoRecycleOutOperation = @"WorkspaceRecycleOutOperation";

/* Device and inode: a path still holding "the same item" means it holds
 * this pair, which survives renames and moves within a filesystem but not
 * a delete-and-recreate under the same name. */
static NSDictionary *identityAtPath(NSString *path)
{
  NSDictionary *attrs = [[NSFileManager defaultManager]
                          attributesOfItemAtPath: path error: NULL];
  id dev = [attrs objectForKey: NSFileSystemNumber];
  id ino = [attrs objectForKey: NSFileSystemFileNumber];

  if (attrs == nil || dev == nil || ino == nil)
    return nil;
  return [NSDictionary dictionaryWithObjectsAndKeys: dev, @"dev", ino, @"ino", nil];
}

/* lstat semantics: a dangling symbolic link still takes the name. */
static BOOL itemExistsAtPath(NSString *path)
{
  return [[NSFileManager defaultManager] attributesOfItemAtPath: path
                                                          error: NULL] != nil;
}

static NSError *undoError(NSInteger code, NSString *path)
{
  NSString *name = [path lastPathComponent];
  NSString *dir = [[path stringByDeletingLastPathComponent] lastPathComponent];
  NSString *msg;

  switch (code)
    {
    case GWFileUndoErrorNameTaken:
      msg = [NSString stringWithFormat:
        NSLocalizedString(@"An item named \"%@\" already exists in \"%@\".", @""),
        name, dir];
      break;
    case GWFileUndoErrorItemReplaced:
      msg = [NSString stringWithFormat:
        NSLocalizedString(@"\"%@\" in \"%@\" has been replaced by another item.", @""),
        name, dir];
      break;
    default:
      msg = [NSString stringWithFormat:
        NSLocalizedString(@"\"%@\" can no longer be found in \"%@\".", @""),
        name, dir];
      break;
    }

  return [NSError errorWithDomain: GWFileUndoErrorDomain
                             code: code
                         userInfo: [NSDictionary dictionaryWithObjectsAndKeys:
                                      msg, NSLocalizedDescriptionKey,
                                      path, NSFilePathErrorKey, nil]];
}

static NSDictionary *operationDict(NSString *type, NSString *source,
                                   NSString *destination, NSArray *files)
{
  /* The user asked for this by choosing Undo or Redo; asking again whether
   * to move these items would be noise. */
  return [NSDictionary dictionaryWithObjectsAndKeys:
                         type, @"operation",
                         source, @"source",
                         destination, @"destination",
                         files, @"files",
                         [NSNumber numberWithBool: NO], @"confirm", nil];
}

@implementation GWFileUndoRecord

+ (BOOL)isUndoableOperation:(NSString *)type
{
  return [type isEqual: NSWorkspaceMoveOperation]
    || [type isEqual: GWFileUndoRecycleOutOperation]
    || [type isEqual: NSWorkspaceCopyOperation]
    || [type isEqual: NSWorkspaceDuplicateOperation]
    || [type isEqual: GWFileUndoRenameOperation]
    || [type isEqual: NSWorkspaceRecycleOperation]
    || [type isEqual: FSNWorkspaceCreateAliasOperation]
    || [type isEqual: GWFileUndoCreateDirOperation];
}

+ (instancetype)recordWithOperation:(NSString *)type
                              items:(NSArray *)doneItems
{
  NSMutableArray *ids;
  NSUInteger i;
  GWFileUndoRecord *rec;

  if ([self isUndoableOperation: type] == NO || [doneItems count] == 0)
    return nil;

  ids = [NSMutableArray arrayWithCapacity: [doneItems count]];
  for (i = 0; i < [doneItems count]; i++)
    {
      NSString *to = [[doneItems objectAtIndex: i] objectForKey: GWFileUndoToKey];
      NSDictionary *ident = identityAtPath(to);

      /* An item gone already when the operation reports it done would make
       * any later undo act on a guess. */
      if (ident == nil)
        return nil;
      [ids addObject: ident];
    }

  rec = [[self alloc] init];
  rec->operation = [type copy];
  rec->items = [doneItems copy];
  rec->identities = [ids copy];
  return [rec autorelease];
}

- (void)dealloc
{
  [operation release];
  [items release];
  [identities release];
  [super dealloc];
}

- (NSString *)operation
{
  return operation;
}

- (NSArray *)items
{
  return items;
}

- (NSString *)fromAtIndex:(NSUInteger)i
{
  return [[items objectAtIndex: i] objectForKey: GWFileUndoFromKey];
}

- (NSString *)toAtIndex:(NSUInteger)i
{
  return [[items objectAtIndex: i] objectForKey: GWFileUndoToKey];
}

- (NSArray *)namesForKey:(NSString *)key
{
  NSMutableArray *names = [NSMutableArray arrayWithCapacity: [items count]];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    [names addObject: [[[items objectAtIndex: i] objectForKey: key] lastPathComponent]];
  return names;
}

- (NSString *)directoryForKey:(NSString *)key
{
  return [[[items objectAtIndex: 0] objectForKey: key] stringByDeletingLastPathComponent];
}

/* One operation per pair of folders the items went between: an operation
 * takes the items of one folder into one other, and a merged folder puts
 * its items into many.  Taken from fromKey to toKey by the names at
 * nameKey.  An item that changed its name on the way (a copy kept beside
 * an item of the same name) gets its own rename when renames is YES, as
 * an operation would give it the name it has where it is now. */
- (NSArray *)operationsOfType:(NSString *)type
                         from:(NSString *)fromKey
                           to:(NSString *)toKey
                        names:(NSString *)nameKey
                      renames:(BOOL)renames
{
  NSMutableArray *ops = [NSMutableArray array];
  NSMutableArray *pairs = [NSMutableArray array];
  NSMutableDictionary *names = [NSMutableDictionary dictionary];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSDictionary *item = [items objectAtIndex: i];
      NSString *from = [item objectForKey: fromKey];
      NSString *to = [item objectForKey: toKey];
      NSArray *pair;

      if ([self isMergedFolderAtIndex: i])
        {
          continue;
        }
      if (renames && [[from lastPathComponent] isEqual: [to lastPathComponent]] == NO)
        {
          [ops addObject: operationDict(GWFileUndoRenameOperation, from, to,
                                        [NSArray arrayWithObject: @""])];
          continue;
        }
      pair = [NSArray arrayWithObjects: [from stringByDeletingLastPathComponent],
                      [to stringByDeletingLastPathComponent], nil];
      if ([names objectForKey: pair] == nil)
        {
          [pairs addObject: pair];
          [names setObject: [NSMutableArray array] forKey: pair];
        }
      [[names objectForKey: pair] addObject:
        [[item objectForKey: nameKey] lastPathComponent]];
    }
  for (i = 0; i < [pairs count]; i++)
    {
      NSArray *pair = [pairs objectAtIndex: i];

      [ops insertObject: operationDict(type, [pair objectAtIndex: 0], [pair objectAtIndex: 1],
                                       [names objectForKey: pair])
                atIndex: i];
    }
  return ops;
}

- (BOOL)isCreation
{
  return [operation isEqual: NSWorkspaceCopyOperation]
    || [operation isEqual: NSWorkspaceDuplicateOperation]
    || [operation isEqual: FSNWorkspaceCreateAliasOperation]
    || [operation isEqual: GWFileUndoCreateDirOperation];
}

- (NSString *)actionName
{
  NSUInteger n = [items count];
  NSString *name;

  if ([operation isEqual: GWFileUndoCreateDirOperation])
    return NSLocalizedString(@"New Folder", @"");

  name = [[self fromAtIndex: 0] lastPathComponent];

  if ([operation isEqual: NSWorkspaceMoveOperation]
      || [operation isEqual: GWFileUndoRecycleOutOperation])
    return (n == 1)
      ? [NSString stringWithFormat: NSLocalizedString(@"Move of \"%@\"", @""), name]
      : [NSString stringWithFormat: NSLocalizedString(@"Move of %lu Items", @""), (unsigned long)n];
  if ([operation isEqual: NSWorkspaceCopyOperation])
    return (n == 1)
      ? [NSString stringWithFormat: NSLocalizedString(@"Copy of \"%@\"", @""), name]
      : [NSString stringWithFormat: NSLocalizedString(@"Copy of %lu Items", @""), (unsigned long)n];
  if ([operation isEqual: NSWorkspaceDuplicateOperation])
    return (n == 1)
      ? [NSString stringWithFormat: NSLocalizedString(@"Duplicate of \"%@\"", @""), name]
      : [NSString stringWithFormat: NSLocalizedString(@"Duplicate of %lu Items", @""), (unsigned long)n];
  if ([operation isEqual: NSWorkspaceRecycleOperation])
    return (n == 1)
      ? [NSString stringWithFormat: NSLocalizedString(@"Move of \"%@\" to Trash", @""), name]
      : [NSString stringWithFormat: NSLocalizedString(@"Move of %lu Items to Trash", @""), (unsigned long)n];
  if ([operation isEqual: FSNWorkspaceCreateAliasOperation])
    return (n == 1)
      ? [NSString stringWithFormat: NSLocalizedString(@"Make Alias of \"%@\"", @""), name]
      : [NSString stringWithFormat: NSLocalizedString(@"Make Alias of %lu Items", @""), (unsigned long)n];
  /* Rename always concerns one item. */
  return [NSString stringWithFormat: NSLocalizedString(@"Rename of \"%@\"", @""), name];
}

/* Each result must still be the very item the operation produced. */
- (BOOL)checkResultsUnchanged:(NSError **)error
{
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSString *to = [self toAtIndex: i];
      NSDictionary *now = identityAtPath(to);

      if (now == nil)
        {
          if (error) *error = undoError(GWFileUndoErrorItemGone, to);
          return NO;
        }
      if ([now isEqual: [identities objectAtIndex: i]] == NO)
        {
          if (error) *error = undoError(GWFileUndoErrorItemReplaced, to);
          return NO;
        }
    }
  return YES;
}

- (BOOL)isMergedFolderAtIndex:(NSUInteger)i
{
  return [[items objectAtIndex: i] objectForKey: GWFileUndoMergedFolderModeKey] != nil;
}

/* The source folders a merged move removed: undo makes them again. */
- (NSSet *)mergedFolders
{
  NSMutableSet *folders = [NSMutableSet set];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      if ([self isMergedFolderAtIndex: i])
        {
          [folders addObject: [self fromAtIndex: i]];
        }
    }
  return folders;
}

/* A merged folder is no item an operation moves: only the items moved
 * into or out of it must be there. */
- (BOOL)checkPathsExist:(NSString *)key error:(NSError **)error
{
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSString *path = [[items objectAtIndex: i] objectForKey: key];

      if ([self isMergedFolderAtIndex: i])
        {
          continue;
        }
      if (itemExistsAtPath(path) == NO)
        {
          if (error) *error = undoError(GWFileUndoErrorItemGone, path);
          return NO;
        }
    }
  return YES;
}

/* The folder an item goes into must still be there, and the name free. */
- (BOOL)checkPathsFree:(NSString *)key error:(NSError **)error
{
  /* A folder a merged move removed is made again before the items go back
   * into it (-restoreMergedFoldersWithError:). */
  NSSet *remade = [key isEqual: GWFileUndoFromKey] ? [self mergedFolders] : [NSSet set];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSString *path = [[items objectAtIndex: i] objectForKey: key];
      NSString *dir = [path stringByDeletingLastPathComponent];
      BOOL isDir = NO;

      if ([self isMergedFolderAtIndex: i])
        {
          /* Made again unless a folder is there, which is as good. */
          if ([key isEqual: GWFileUndoFromKey] && itemExistsAtPath(path)
              && ([[NSFileManager defaultManager] fileExistsAtPath: path
                                                       isDirectory: &isDir] == NO
                  || isDir == NO))
            {
              if (error) *error = undoError(GWFileUndoErrorNameTaken, path);
              return NO;
            }
          if ([key isEqual: GWFileUndoToKey])
            {
              continue;
            }
        }
      if ([remade containsObject: dir])
        {
          continue;
        }
      if ([[NSFileManager defaultManager] fileExistsAtPath: dir
                                               isDirectory: &isDir] == NO
          || isDir == NO)
        {
          if (error) *error = undoError(GWFileUndoErrorItemGone, dir);
          return NO;
        }
      if ([self isMergedFolderAtIndex: i] == NO && itemExistsAtPath(path))
        {
          if (error) *error = undoError(GWFileUndoErrorNameTaken, path);
          return NO;
        }
    }
  return YES;
}

static NSInteger
byPathLength (id a, id b, void *context)
{
  NSUInteger la = [[a objectForKey: GWFileUndoFromKey] length];
  NSUInteger lb = [[b objectForKey: GWFileUndoFromKey] length];

  return la < lb ? NSOrderedAscending : (la > lb ? NSOrderedDescending : NSOrderedSame);
}

- (BOOL)restoreMergedFoldersWithError:(NSError **)error
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSMutableArray *folders = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      if ([self isMergedFolderAtIndex: i])
        {
          [folders addObject: [items objectAtIndex: i]];
        }
    }
  /* A parent's path is shorter than its children's. */
  [folders sortUsingFunction: byPathLength context: NULL];
  for (i = 0; i < [folders count]; i++)
    {
      NSDictionary *item = [folders objectAtIndex: i];
      NSString *path = [item objectForKey: GWFileUndoFromKey];
      BOOL isDir = NO;

      if ([fm fileExistsAtPath: path isDirectory: &isDir] && isDir)
        {
          continue;
        }
      if ([fm createDirectoryAtPath: path
                         attributes: [NSDictionary dictionaryWithObject:
                                        [item objectForKey: GWFileUndoMergedFolderModeKey]
                                                                 forKey: NSFilePosixPermissions]]
          == NO)
        {
          if (error) *error = undoError(GWFileUndoErrorItemGone,
                                        [path stringByDeletingLastPathComponent]);
          return NO;
        }
    }
  return YES;
}

/* Put back from the Trash: items that kept their name go back in one
 * batch; one that the Trash had to rename (a same-named item was already
 * there) gets its old name back with a rename across folders. */
- (NSArray *)putBackOperations
{
  NSMutableArray *ops = [NSMutableArray array];
  NSMutableArray *sameNames = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSString *from = [self fromAtIndex: i];
      NSString *to = [self toAtIndex: i];

      if ([[from lastPathComponent] isEqual: [to lastPathComponent]])
        [sameNames addObject: [to lastPathComponent]];
      else
        [ops addObject: operationDict(GWFileUndoRenameOperation, to, from,
                                      [NSArray arrayWithObject: @""])];
    }
  if ([sameNames count])
    [ops insertObject: operationDict(GWFileUndoRecycleOutOperation,
                                     [self directoryForKey: GWFileUndoToKey],
                                     [self directoryForKey: GWFileUndoFromKey],
                                     sameNames)
              atIndex: 0];
  return ops;
}

- (NSArray *)undoOperationsWithTrashPath:(NSString *)trashPath
                                   error:(NSError **)error
{
  if ([self checkResultsUnchanged: error] == NO)
    return nil;

  if ([self isCreation])
    {
      NSMutableArray *ops = [NSMutableArray array];
      NSArray *byFolder = [self operationsOfType: NSWorkspaceRecycleOperation
                                            from: GWFileUndoToKey
                                              to: GWFileUndoToKey
                                           names: GWFileUndoToKey
                                         renames: NO];
      NSUInteger i;

      /* Each folder's items go to the Trash. */
      for (i = 0; i < [byFolder count]; i++)
        {
          NSDictionary *op = [byFolder objectAtIndex: i];

          [ops addObject: operationDict(NSWorkspaceRecycleOperation,
                                        [op objectForKey: @"source"], trashPath,
                                        [op objectForKey: @"files"])];
        }
      return ops;
    }

  if ([self checkPathsFree: GWFileUndoFromKey error: error] == NO)
    return nil;

  if ([operation isEqual: GWFileUndoRenameOperation])
    return [NSArray arrayWithObject:
              operationDict(GWFileUndoRenameOperation,
                            [self toAtIndex: 0], [self fromAtIndex: 0],
                            [NSArray arrayWithObject: @""])];

  if ([operation isEqual: NSWorkspaceRecycleOperation])
    return [self putBackOperations];

  /* Move, including a move out of the Trash. */
  return [self operationsOfType: NSWorkspaceMoveOperation
                           from: GWFileUndoToKey
                             to: GWFileUndoFromKey
                          names: GWFileUndoToKey
                        renames: YES];
}

- (NSArray *)redoOperationsWithError:(NSError **)error
{
  NSString *dstDir;

  if ([operation isEqual: GWFileUndoCreateDirOperation])
    {
      if ([self checkPathsFree: GWFileUndoToKey error: error] == NO)
        return nil;
      dstDir = [self directoryForKey: GWFileUndoToKey];
      return [NSArray arrayWithObject:
                operationDict(operation, dstDir, dstDir,
                              [self namesForKey: GWFileUndoToKey])];
    }

  if ([self checkPathsExist: GWFileUndoFromKey error: error] == NO)
    return nil;

  /* A duplicate, an alias and the Trash pick a free name themselves. */
  if ([operation isEqual: NSWorkspaceMoveOperation]
      || [operation isEqual: GWFileUndoRecycleOutOperation]
      || [operation isEqual: NSWorkspaceCopyOperation]
      || [operation isEqual: GWFileUndoRenameOperation])
    {
      if ([self checkPathsFree: GWFileUndoToKey error: error] == NO)
        return nil;
    }

  if ([operation isEqual: GWFileUndoRenameOperation])
    return [NSArray arrayWithObject:
              operationDict(operation, [self fromAtIndex: 0], [self toAtIndex: 0],
                            [NSArray arrayWithObject: @""])];

  /* A copy kept under a new name is copied again by its own name, and asks
   * about the item in its way: no operation copies to another name. */
  return [self operationsOfType: operation
                           from: GWFileUndoFromKey
                             to: GWFileUndoToKey
                          names: GWFileUndoFromKey
                        renames: ([operation isEqual: NSWorkspaceMoveOperation]
                                  || [operation isEqual: GWFileUndoRecycleOutOperation])];
}

@end
