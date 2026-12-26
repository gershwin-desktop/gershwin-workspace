/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The thin layer over the GWCore operations engine (Operations.md part 1):
 * every file change the application starts goes through here and on to the
 * shared GWOperationQueue.  It asks the user the questions the engine puts
 * to its delegate (S-OPS-009, S-OPS-101, S-OPS-109), shows refusals and
 * progress, and serves Undo and Redo.  The views never change files
 * themselves; they see the results through their folder models. */

#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

/* Where the application shows items a request from another process names
 * (S-OPS-603); the application delegate implements it. */
@protocol GWOperationsHost <NSObject>
- (void)operationsShowItems:(NSArray *)names inFolder:(NSString *)folder;
@optional
/* A Duplicate, a Paste or an Undo made or brought back names in folder:
 * the windows showing it select them (S-CORE-114). */
- (void)operationsDidMakeItems:(NSArray *)names inFolder:(NSString *)folder;
@required
/* (T-036) A Move to Trash has started, after any question: the icons fly
 * (S-OPS-409, S-OPS-011). */
- (void)operationsDidStartTrashingPaths:(NSArray *)paths;
@end

/* How far the operations that show progress have come: "progress" (0 to 1,
 * their mean), absent when none runs.  The Dock shows it on the Workspace
 * tile. */
extern NSString *const GWOperationsActivityNotification;

@interface GWOperations : NSObject <GWOperationDelegate>

+ (instancetype)sharedOperations;
/* Tells the user when the startup disk has less than 3 percent free, at
 * launch and whenever it falls below that later (S-DESK-049). */
- (void)watchStartupDisk;

@property (nonatomic, readonly, strong) GWOperationQueue *queue;
@property (nonatomic, weak) id<GWOperationsHost> host;

/* A drop or a paste (S-OPS-003): move, copy or link paths into folder as
 * the drag operation says.  Items out of the Trash are moved out of it, a
 * move into the Trash is a Move to Trash.  NO and the reason when the
 * operation itself is refused; what the file system refuses is found off
 * the main thread and shown to the user later. */
- (BOOL)transferPaths:(NSArray *)paths
             toFolder:(NSString *)folder
            operation:(NSDragOperation)operation
                error:(NSString **)error;

- (void)duplicatePaths:(NSArray *)paths;
/* Move to Trash (S-OPS-402); a bundle offers its user data first
 * (S-OPS-408); items already in the Trash are put back instead. */
- (void)trashPaths:(NSArray *)paths;
- (void)putBackPaths:(NSArray *)paths;
- (BOOL)canPutBackPaths:(NSArray *)paths;
- (BOOL)isInTrash:(NSString *)path;
/* The reason the item at path cannot be renamed, or nil (S-CORE-079). */
- (NSString *)renameRefusalForPath:(NSString *)path;
/* Delete Immediately (S-OPS-405), after the question of S-OPS-009. */
- (void)deletePaths:(NSArray *)paths;
- (void)emptyTrash;
- (BOOL)trashHasItems;

/* "New Folder", numbered from 2 when taken ("New Folder 2"); done gets the new path. */
+ (NSString *)freeNewFolderNameIn:(NSString *)folder;
- (void)newFolderIn:(NSString *)folder completion:(void (^)(NSString *path))done;
/* NO and the reason when the name cannot be used (S-CORE-080): a headline, and
 * after a newline the advice, when there is one. */
- (BOOL)renamePath:(NSString *)path toName:(NSString *)name error:(NSString **)error;

/* Edit > Undo and Redo (S-OPS-501). */
- (NSString *)undoTitle;
- (NSString *)redoTitle;
- (BOOL)canUndo;
- (BOOL)canRedo;
- (void)undo;
- (void)redo;

/* A trash request from another process (S-OPS-603). */
- (oneway void)trashExternalPaths:(NSArray *)paths alreadyConfirmed:(BOOL)confirmed;
/* Vends the object that takes those requests under the Distributed
 * Objects name "Workspace", when the name is free. */
- (void)startRequestService;

/* Runs block on the main thread once operation has ended, after the
 * progress row went; an operation that is already over runs nothing. */
- (void)afterOperation:(GWOperation *)operation perform:(void (^)(void))block;

/* The test protocol's operations query (S-OPS-803). */
- (NSArray *)protocolDescriptions;
/* No operation runs (one waiting for an answer does not count). */
- (BOOL)isIdle;

/* Helpers the viewers share. */
+ (BOOL)isPackage:(NSString *)path;
/* Whether something was cut or copied that Paste can put somewhere. */
+ (BOOL)hasPasteContent;
+ (BOOL)setLabel:(GWLabel)label ofPath:(NSString *)path;
/* Compress and Extract run as operations with a progress row, Stop and
 * the operations' alerts (S-OPS-701, S-OPS-702). */
+ (BOOL)compressPaths:(NSArray *)paths;
+ (void)extractPaths:(NSArray *)paths;

@end
