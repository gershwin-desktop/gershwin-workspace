/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The one entry for every file operation (Operations.md part 1).  It refuses
 * what may not start (S-OPS-004 to S-OPS-007), asks for confirmation through
 * the operation's delegate (S-OPS-008), locks the paths an operation works on,
 * runs operations on the same pair of volumes one after the other, and at the
 * end stores the undo record and releases the locks. */

#import "GWOperation.h"
#import <Foundation/Foundation.h>

@class GWTrash, GWUndoStack;

/* How long an operation runs before its progress row shows and its items
 * are drawn dimmed: what ends sooner never flickers on screen (S-OPS-201,
 * S-OPS-007a). */
extern const NSTimeInterval GWOperationNoticeDelay;

/* Posted on the main thread when the items of an operation of any queue
 * become busy or stop being busy (S-OPS-007a). */
extern NSString *const GWOperationBusyItemsDidChangeNotification;

@interface GWOperationQueue : NSObject

/* Whether path takes part in an operation that has run for
 * GWOperationNoticeDelay and not ended, in any queue: it is, or is inside,
 * one of the items the operation reads, takes away or creates, or is the
 * folder it puts them in (S-OPS-007a).  Views draw such an item dimmed
 * and refuse to drag it or to drop on it. */
+ (BOOL)pathIsBusy:(NSString *)path;

/* The same for everything a folder shows, in one question: the names of
 * the busy entries of folder (a standardized path), or nil with allBusy
 * set when the folder itself is, or is inside, a busy item and so
 * everything it holds is busy.  Costs the same however many items are
 * busy elsewhere. */
+ (NSSet *)busyNamesInFolder:(NSString *)folder allBusy:(BOOL *)allBusy;

/* (Tests) Hash lookups made so far by the two questions above: what a
 * question costs must not grow with the number of busy items. */
+ (NSUInteger)busyLookupCount;

/* The application's queue over the user's Trash and standard defaults. */
+ (instancetype)sharedQueue;

/* A queue over another Trash; tests pass one in a temporary folder. */
- (instancetype)initWithTrash:(GWTrash *)trash;

@property (nonatomic, readonly, strong) GWTrash *trash;
@property (nonatomic, readonly, strong) GWUndoStack *undoStack;

/* Folders that may be copied but not moved, trashed, deleted or renamed
 * (S-OPS-005).  By default the user's Applications, Library, Documents and
 * Desktop folders in every domain, and the root folder. */
@property (nonatomic, copy) NSArray *protectedPaths;

/* Where the <operation>Confirm keys are read (S-OPS-008). */
@property (nonatomic, strong) NSUserDefaults *defaults;

/* Also post the change notices as distributed notifications (S-OPS-601).
 * YES for the shared queue. */
@property (nonatomic) BOOL postsDistributedNotifications;

/* (T-036) The command that runs an operation as the administrator, whose
 * side then speaks GWAdministrator.h's protocol; nil when there is no
 * administrator route, so nobody is asked (S-OPS-012). */
@property (nonatomic, copy) NSArray *administratorCommand;

/* Tells a read-only volume; GWPathIsOnReadOnlyVolume unless a test says
 * otherwise (no test can mount one). */
@property (nonatomic, copy) BOOL (^readOnlyVolume)(NSString *path);

/* For tests: handle every move as one across volumes (copy, then remove). */
@property (nonatomic) BOOL treatsMovesAsCrossVolume;

/* Operations accepted and not yet finished, in the order accepted. */
@property (nonatomic, readonly, copy) NSArray *operations;

/* Whether kind asks before it starts with these defaults (S-OPS-008). */
+ (BOOL)kindNeedsConfirmation:(GWOperationKind)kind defaults:(NSUserDefaults *)defaults;

/* Checks the request and starts it, or returns nil and the reason.  Never
 * waits for the operation or its confirmation (S-OPS-011).  A missing item
 * is also announced by a change notice as if deleted (S-OPS-004). */
- (GWOperation *)addRequest:(GWOperationRequest *)request
                   delegate:(id<GWOperationDelegate>)delegate
                      error:(NSError **)error;

/* The requests of one user action on items of several folders, one per
 * folder (S-OPS-002): they share the Trash or the destination and so never
 * lock each other out (S-OPS-007).  All are checked before any starts; nil
 * and the first reason when one is refused, and then none runs. */
- (NSArray *)addRequests:(NSArray *)requests
                delegate:(id<GWOperationDelegate>)delegate
                   error:(NSError **)error;

/* The same, but the file system is read on a thread of its own, so that a
 * hung volume holds up only that; done runs on the main thread, later. */
- (void)addRequests:(NSArray *)requests
           delegate:(id<GWOperationDelegate>)delegate
               done:(void (^)(NSArray *operations, NSError *error))done;

/* Submissions of addRequests:delegate:done: whose file system checks are
 * still being read; their operations are not in operations yet. */
@property (nonatomic, readonly) NSUInteger submissions;

/* The checks of addRequest without starting anything. */
- (BOOL)validateRequest:(GWOperationRequest *)request error:(NSError **)error;

/* Undo and Redo of the newest record through ordinary operations
 * (S-OPS-504, S-OPS-507).  Nil and the reason when nothing can be done; the
 * record then stays. */
- (NSArray *)undoWithDelegate:(id<GWOperationDelegate>)delegate error:(NSError **)error;
- (NSArray *)redoWithDelegate:(id<GWOperationDelegate>)delegate error:(NSError **)error;

@end
