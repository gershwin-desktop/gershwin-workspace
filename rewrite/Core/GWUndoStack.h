/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The application-wide undo history of file operations (S-OPS-501 to
 * S-OPS-507).  A record remembers what an operation changed and who each
 * produced item is, so undo can check nothing changed since and then reverse
 * it with ordinary operations. */

#import "GWOperation.h"
#import <Foundation/Foundation.h>

@interface GWUndoRecord : NSObject

/* Nil for what cannot be undone (S-OPS-502). */
+ (instancetype)recordForOperation:(GWOperation *)operation;

@property (nonatomic, readonly) GWOperationKind kind;
@property (nonatomic, readonly, copy) NSArray *items; /* GWOperationItem */
@property (nonatomic, readonly, copy) NSArray *removedSourceFolders;
@property (nonatomic, readonly, copy) NSDictionary *removedSourceFolderModes;

/* What the menu title names (S-OPS-501): the action, and either the one
 * item's name or the count.  The action of a put back and of a move out of
 * the Trash is a move. */
@property (nonatomic, readonly) GWOperationKind titleKind;
@property (nonatomic, readonly) NSUInteger itemCount;
@property (nonatomic, readonly, copy) NSString *firstName;

/* The operations that reverse the record, one per pair of folders, after
 * the checks of S-OPS-505; nil and the reason when anything changed. */
- (NSArray *)undoRequests:(NSError **)error;
/* The operations that perform it again, after the same checks on the
 * originals. */
- (NSArray *)redoRequests:(NSError **)error;
/* Makes again the source folders a merged move removed, parents first,
 * with their permissions (S-OPS-506). */
- (BOOL)recreateRemovedFolders:(NSError **)error;

@end

@interface GWUndoStack : NSObject

/* Twenty by default (S-OPS-503). */
@property (nonatomic) NSUInteger limit;

@property (nonatomic, readonly, strong) GWUndoRecord *undoRecord; /* newest, or nil */
@property (nonatomic, readonly, strong) GWUndoRecord *redoRecord;
@property (nonatomic, readonly) NSUInteger undoCount;
@property (nonatomic, readonly) NSUInteger redoCount;

/* A new action: empties the redo list. */
- (void)pushRecord:(GWUndoRecord *)record;
/* The record of a redo: keeps the redo list. */
- (void)pushRecordKeepingRedo:(GWUndoRecord *)record;

/* Moves the newest record to the redo list. */
- (void)commitUndo;
/* Drops the newest redo record: the redo operations push records of their
 * own, since a copy made again is a new item with a new identity. */
- (void)commitRedo;

- (void)removeAllRecords;

@end
