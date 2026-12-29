/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* One file operation of the engine (Operations.md part 1).  It runs on a
 * thread of its own and has no user interface: confirmation, conflicts and
 * item errors are put to a delegate on the main thread, and progress is a
 * status dictionary any reader may poll.  Requests are handed to a
 * GWOperationQueue, which checks them, locks their paths and starts them. */

#import <Foundation/Foundation.h>

@class GWItemIdentity, GWOperation;

typedef NS_ENUM(NSInteger, GWOperationKind) {
  GWOperationKindCopy = 0,
  GWOperationKindMove,
  GWOperationKindLink,
  GWOperationKindDuplicate,
  GWOperationKindTrash,
  GWOperationKindPutBack,
  GWOperationKindDelete,
  GWOperationKindEmptyTrash,
  GWOperationKindRename,
  GWOperationKindNewFolder,
  GWOperationKindNewFile,
  GWOperationKindAlias, /* Make Alias and the alias drop (S-ALIAS-201, S-ALIAS-203) */
  /* Compress: the items of source go into one zip archive in destination,
   * named by GWArchiveNameForItems (S-OPS-701). */
  GWOperationKindCompress,
  /* Extract: the one archive named in source is extracted into
   * destination (S-OPS-702). */
  GWOperationKindExtract
};

/* What the test protocol's operations query reports (S-OPS-803).  Pending
 * covers both a confirmation not yet answered and a wait for another
 * operation on the same volumes. */
typedef NS_ENUM(NSInteger, GWOperationState) {
  GWOperationStatePending = 0,
  GWOperationStateRunning,
  GWOperationStateWaiting, /* a question is up */
  GWOperationStateDone,
  GWOperationStateFailed
};

/* The stages of the documented status callback (S-OPS-904). */
typedef NS_ENUM(NSInteger, GWOperationStage) {
  GWOperationStageUndefined = 0,
  GWOperationStagePreflighting,
  GWOperationStageRunning,
  GWOperationStageComplete
};

/* The documented option flags (S-OPS-906). */
typedef NS_OPTIONS(NSUInteger, GWOperationOptions) {
  GWOperationOptionNone = 0,
  GWOperationOptionOverwrite = 1 << 0,            /* Replace with Apply to All, files only */
  GWOperationOptionSkipPermissionErrors = 1 << 1, /* Skip All for permission errors */
  GWOperationOptionDoNotMoveAcrossVolumes = 1 << 2,
  GWOperationOptionSkipPreflight = 1 << 3 /* no totals */
};

/* The kinds of name clash, remembered apart for Apply to All (S-OPS-104). */
typedef NS_ENUM(NSInteger, GWConflictType) {
  GWConflictTypeFiles = 0, /* two non-folders */
  GWConflictTypeFolders,   /* two folders */
  GWConflictTypeMixed      /* a folder and a non-folder */
};

typedef NS_ENUM(NSInteger, GWConflictChoice) {
  GWConflictChoiceMerge = 0,
  GWConflictChoiceKeepBoth,
  GWConflictChoiceSkip,
  GWConflictChoiceReplace,
  GWConflictChoiceStop
};

typedef NS_ENUM(NSInteger, GWErrorChoice) {
  GWErrorChoiceSkip = 0,
  GWErrorChoiceSkipAll,
  GWErrorChoiceStop
};

/* Undo and Redo run as ordinary operations that know their role, so an
 * undo pushes no record and a redo keeps the redo list (S-OPS-507). */
typedef NS_ENUM(NSInteger, GWUndoRole) { GWUndoRoleNone = 0, GWUndoRoleUndo, GWUndoRoleRedo };

extern NSString *const GWOperationErrorDomain;

typedef NS_ENUM(NSInteger, GWOperationErrorCode) {
  GWOperationErrorMissingItem = 1, /* S-OPS-004 */
  GWOperationErrorProtectedFolder, /* S-OPS-005 */
  GWOperationErrorAlreadyInFolder, /* S-OPS-006 */
  GWOperationErrorIntoItself,      /* S-OPS-006 */
  GWOperationErrorInUse,           /* S-OPS-007 */
  GWOperationErrorIsVolume,        /* S-OPS-407: volumes are ejected, not trashed */
  GWOperationErrorSameItem,        /* S-OPS-107 */
  GWOperationErrorExists,          /* S-OPS-906 */
  GWOperationErrorCrossVolume,     /* S-OPS-906 */
  GWOperationErrorUserCancelled,   /* S-OPS-903 */
  GWOperationErrorNoOrigin,        /* S-OPS-404 */
  GWOperationErrorItemGone,        /* S-OPS-505 */
  GWOperationErrorNameTaken,       /* S-OPS-505 */
  GWOperationErrorItemReplaced,    /* S-OPS-505 */
  GWOperationErrorNothingToUndo,
  GWOperationErrorSourceChanged, /* S-OPS-309: written to while it was copied, so it stays */
  /* (T-036) The administrator run was refused: the password prompt has
   * said so already (S-OPS-013). */
  GWOperationErrorAdministratorRefused,
  /* (T-036) The administrator side ended early; the description is what
   * it wrote (S-OPS-013). */
  GWOperationErrorAdministratorEnded,
  /* (S-OPS-210) After the copy to a device: its flush failed, a source
   * could not be deleted.  The description is the alert's title, the
   * recovery suggestion its text.  SourceChanged is the list of those
   * kept because they changed. */
  GWOperationErrorDeviceFlush,
  GWOperationErrorSourceNotDeleted,
  GWOperationErrorReadOnlyVolume, /* S-OPS-012 */
  GWOperationErrorInTrash,        /* S-CORE-079: nothing inside the Trash is renamed */
  /* (S-OPS-705) Compress or Extract failed: the description is the
   * alert's title, the recovery suggestion its text.  Nothing of the
   * failed output is left. */
  GWOperationErrorArchiveToolMissing,
  GWOperationErrorArchiveFailed,
  GWOperationErrorArchiveUnsafeMember /* S-OPS-704 */
};

/* The path an error is about, in the error's info. */
extern NSString *const GWOperationErrorPathKey;

/* The status dictionary (S-OPS-905).  The names follow the documented
 * FSFileOperation keys; the GWCoreServices shape maps them one to one.
 * Values are NSNumbers. */
extern NSString *const GWOperationTotalBytesKey;
extern NSString *const GWOperationBytesCompleteKey;
extern NSString *const GWOperationBytesRemainingKey;
extern NSString *const GWOperationTotalObjectsKey;
extern NSString *const GWOperationObjectsCompleteKey;
extern NSString *const GWOperationObjectsRemainingKey;
extern NSString *const GWOperationTotalUserVisibleObjectsKey;
extern NSString *const GWOperationUserVisibleObjectsCompleteKey;
extern NSString *const GWOperationUserVisibleObjectsRemainingKey;
extern NSString *const GWOperationThroughputKey; /* bytes per second, smoothed */
extern NSString *const GWOperationProgressKey;   /* 0 to 1, never decreasing */

/* The change notices (S-OPS-601), posted on the main thread before and after
 * the changes, in the process and, when the queue says so, as distributed
 * notifications.  The info holds the keys below. */
extern NSString *const GWFileSystemWillChangeNotification;
extern NSString *const GWFileSystemDidChangeNotification;
extern NSString *const GWFileSystemOperationKey;   /* "operation" */
extern NSString *const GWFileSystemSourceKey;      /* "source" */
extern NSString *const GWFileSystemDestinationKey; /* "destination" */
extern NSString *const GWFileSystemFilesKey;       /* "files": names after */
extern NSString *const GWFileSystemOrigFilesKey;   /* "origfiles": names before */

/* The operation names of the change notices: the public NSWorkspace values
 * where one exists. */
NSString *GWOperationNameForKind(GWOperationKind kind);

/* The name Keep Both and Duplicate give (S-OPS-103): " copy" before the
 * extension, then " copy 2", " copy 3" and so on; the first that isTaken
 * rejects.  A name starting with a dot has no extension. */
NSString *GWCopyName(NSString *name, BOOL (^isTaken)(NSString *candidate));
/* The same with other words: suffix for the first candidate, then
 * numberedSuffix (holding one %lu) from 2 on; Rewind uses " (restored)"
 * (S-VIEW-341). */
NSString *GWNumberedName(NSString *name, NSString *suffix, NSString *numberedSuffix,
                         BOOL (^isTaken)(NSString *candidate));

/* An error reason as a sentence (S-OPS-109): first letter capitalized,
 * trailing exclamation marks dropped, a full stop added. */
NSString *GWErrorSentence(NSString *reason);

/* What the user asked for (S-OPS-002).  Items are named inside one source
 * folder; a rename names the old and new full paths, and a new folder or
 * file names its folder and its name. */
@interface GWOperationRequest : NSObject <NSCopying>

+ (instancetype)requestWithKind:(GWOperationKind)kind
                         source:(NSString *)source
                    destination:(NSString *)destination
                          names:(NSArray *)names;
+ (instancetype)renameRequestFrom:(NSString *)oldPath to:(NSString *)newPath;
+ (instancetype)requestToCreate:(GWOperationKind)kind
                       inFolder:(NSString *)folder
                           name:(NSString *)name;

/* The public NSWorkspace call (S-OPS-602): operation is one of "move",
 * "copy", "link", "destroy", "duplicate", "recycle"; nil for others. */
+ (instancetype)requestWithWorkspaceOperation:(NSString *)operation
                                       source:(NSString *)source
                                  destination:(NSString *)destination
                                        files:(NSArray *)files;

@property (nonatomic, readonly) GWOperationKind kind;
@property (nonatomic, readonly, copy) NSString *source;
@property (nonatomic, readonly, copy) NSString *destination;
@property (nonatomic, readonly, copy) NSArray *names;

/* The names the items get, one per name, where they differ (an undo of a
 * Keep Both, a put back of an item renamed in the Trash). */
@property (nonatomic, copy) NSArray *targetNames;

/* The caller already asked the user (S-OPS-010). */
@property (nonatomic) BOOL confirmed;
@property (nonatomic) GWOperationOptions options;
@property (nonatomic) GWUndoRole undoRole;

/* An Option-drag into the folder the items are in: duplicates instead of
 * the refusal (S-OPS-006). */
@property (nonatomic) BOOL duplicatesInPlace;

/* (T-036) Runs as the administrator through the queue's
 * administratorCommand without the question of S-OPS-012: the caller has
 * already asked. */
@property (nonatomic) BOOL asAdministrator;

@end

/* A name clash put to the delegate (S-OPS-101). */
@interface GWOperationConflict : NSObject
@property (nonatomic, readonly) GWConflictType type;
@property (nonatomic, readonly, copy) NSString *sourcePath;
@property (nonatomic, readonly, copy) NSString *destinationPath;
/* In the order shown, the default first.  Merge only for two folders of a
 * copy or move; Replace is never first. */
@property (nonatomic, readonly, copy) NSArray *choices; /* NSNumber GWConflictChoice */
@property (nonatomic, readonly) GWConflictChoice defaultChoice;
@property (nonatomic, readonly) BOOL isCopy; /* "copying" rather than "moving" */
@end

/* One item the operation changed: where it was and where it is now (nil for
 * a delete).  The one list feeds the undo record, the Trash origins and the
 * change notices (design note 1). */
@interface GWOperationItem : NSObject
@property (nonatomic, readonly, copy) NSString *fromPath;
@property (nonatomic, readonly, copy) NSString *toPath;
/* The file system identity of the item at toPath after the operation. */
@property (nonatomic, readonly, strong) GWItemIdentity *identity;
- (instancetype)initWithFrom:(NSString *)from to:(NSString *)to identity:(GWItemIdentity *)identity;
@end

/* All callbacks arrive on the main thread.  Every method is optional; a
 * missing answer takes the headless policy (S-OPS-907): proceed without a
 * confirmation, Skip errors, Stop at conflicts.  A reply may come at any
 * later time, but exactly once. */
@protocol GWOperationDelegate <NSObject>
@optional
- (void)operation:(GWOperation *)operation confirmWithReply:(void (^)(BOOL proceed))reply;
- (void)operation:(GWOperation *)operation
    resolveConflict:(GWOperationConflict *)conflict
              reply:(void (^)(GWConflictChoice choice, BOOL applyToAll))reply;
- (void)operation:(GWOperation *)operation
      handleError:(NSError *)error
            reply:(void (^)(GWErrorChoice choice))reply;
/* (T-036) The user may not change path; YES runs the whole operation as
 * the administrator, NO ends it with nothing done (S-OPS-012).  Without
 * this method the operation runs as the user. */
- (void)operation:(GWOperation *)operation
    authenticateForPath:(NSString *)path
                  reply:(void (^)(BOOL authenticate))reply;
- (void)operationDidStart:(GWOperation *)operation;
/* At most every 0.1 s (S-OPS-208); read -status and -currentPath. */
- (void)operationDidUpdateProgress:(GWOperation *)operation;
/* Exactly once (S-OPS-802). */
- (void)operationDidFinish:(GWOperation *)operation;
@end

/* Posted on the main thread after the delegate heard of the end. */
extern NSString *const GWOperationDidFinishNotification;

@interface GWOperation : NSObject

@property (nonatomic, readonly, copy) GWOperationRequest *request;
@property (nonatomic, readonly) GWOperationKind kind;
@property (nonatomic, readonly) NSUInteger identifier;
@property (nonatomic, weak) id<GWOperationDelegate> delegate;

@property (readonly) GWOperationState state;
@property (readonly) GWOperationStage stage;
@property (readonly, getter=isStopped) BOOL stopped;
@property (readonly) BOOL needsConfirmation;

/* A thread-safe snapshot of the counters (S-OPS-905). */
- (NSDictionary *)status;
@property (readonly, copy) NSString *currentPath;
/* What the status line says instead of the byte count, or nil: "Writing
 * the copied data to the device..." and "Deleting name" (S-OPS-210). */
@property (readonly, copy) NSString *statusNote;

/* Valid once finished. */
@property (readonly, copy) NSArray *completedItems; /* GWOperationItem */
@property (readonly, copy) NSArray *skippedPaths;
/* Source folders a merged move removed: path -> NSNumber permissions,
 * parents first (S-OPS-506). */
@property (readonly, copy) NSArray *removedSourceFolders;
@property (readonly, copy) NSDictionary *removedSourceFolderModes;
/* Why a failed operation failed (S-OPS-113, S-OPS-903). */
@property (readonly, strong) NSError *error;

/* Ends this operation and no other (S-OPS-209): the file being written is
 * removed and what is done stays done.  A question that is up is answered
 * Stop (S-OPS-108). */
- (void)stop;

/* (Tests) How often a copy asked the file system for the sidecar, the
 * classic helpers or the comment of one item.  Plain items in a folder
 * that has none of these cost no such question (S-OPS-321). */
+ (NSUInteger)companionProbeCount;

@end
