/* FileOpInfo.h
 *  
 * Copyright (C) 2004-2014 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 * Date: March 2004
 *
 * This file is part of the GNUstep Workspace application
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 * 
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 * 
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA.
 */


#import <Foundation/Foundation.h>
#import "GWFileManager.h"
#import "GWMetadataCopier.h"
#import "GWProgressPanel.h"

@class FileOpExecutor;
@class GWProgressEstimate;
@class GWPrivilegedExecutor;

/* Stop requests from the progress window to one operation's executor.
 * The executor thread is busy with the files and does not serve its
 * connection meanwhile, so it reads this flag between items instead;
 * each operation has its own, so stopping one leaves the others running. */
@class FileOpControl;

/* Passes Stop on where the executor does not share the flag: to an
 * executor in another process. */
@protocol FileOpControlObserver
- (void)controlDidChangeStopped:(FileOpControl *)control;
@end

@interface FileOpControl : NSObject
{
  BOOL _stopped;
  id <FileOpControlObserver> _observer;
}

- (BOOL)isStopped;

- (void)setStopped:(BOOL)flag;

/* Told on the thread that sets the flag; not retained. */
- (void)setObserver:(id <FileOpControlObserver>)observer;

@end


/* The user's answer to an error with an item of an operation. */
typedef NS_ENUM(NSInteger, FileOpErrorAnswer) {
  /* Go on without the item that failed. */
  FileOpErrorAnswerSkip,
  /* Go on without it, and without asking about later errors. */
  FileOpErrorAnswerSkipAll,
  /* End the whole operation. */
  FileOpErrorAnswerStop
};

/* The user's answer to an item whose name is taken at the destination. */
typedef NS_ENUM(NSInteger, FileOpConflictChoice) {
  /* Folder onto folder only: the items of the one go into the other, which
   * keeps the items the first one does not have. */
  FileOpConflictMerge,
  /* Both stay; the new item gets a name of its own, as a duplicate does. */
  FileOpConflictKeepBoth,
  /* Go on without the item. */
  FileOpConflictSkip,
  /* The new item takes the place of the one there, which goes entirely. */
  FileOpConflictReplace,
  /* End the whole operation. */
  FileOpConflictStop
};

/* What is in the way of what: it decides what can be offered and what
 * Replace would delete. */
typedef NS_ENUM(NSInteger, FileOpConflictKind) {
  /* Neither is a folder. */
  FileOpConflictItems,
  /* Both are folders, so they can merge. */
  FileOpConflictFolders,
  /* One of them is a folder, the other not. */
  FileOpConflictFolderAndItem
};

/* Added to a choice that is to hold for every later conflict of the same
 * kind in the operation. */
enum {
  FileOpConflictApplyToAll = 1 << 8
};

@protocol FileOpInfoProtocol

- (void)registerExecutor:(id)anObject;

- (FileOpErrorAnswer)askToSkipItem:(NSString *)name afterError:(NSString *)error;

- (NSInteger)showErrorAlertWithMessage:(NSString *)message;

/* Asks what to do about the item called name whose name is taken at its
 * destination.  A FileOpConflictChoice, with FileOpConflictApplyToAll
 * added when the answer holds for the rest of the operation. */
- (NSInteger)answerForConflictWithItem:(NSString *)name kind:(FileOpConflictKind)kind;

/* What there is to do, counted before the work starts: the items (every
 * folder entry) and, where the data is what takes the time, its bytes.
 * No bytes: the operation is measured in items. */
- (void)setProgressItems:(double)items bytes:(double)bytes;

- (void)setProgressItemsDone:(double)items bytesDone:(double)bytes;

/* Replaces the status line with what is going on after the copy itself
 * (writing to the device, deleting the originals); nil restores it. */
- (void)setStatusText:(NSString *)text;

/* Stop was pressed while the copied data is still being written: the
 * row goes, the operation finishes behind it. */
- (void)hideProgress;

- (void)sendDidChangeNotification;

- (void)cacheProcessedFiles:(NSData *)data;

- (void)cacheCompletedItems:(NSData *)data;

- (void)cleanUpExecutor;

- (void)endOperation;

@end


/* What the operation asks of its executor, an executor thread's proxy or
 * the stand-in for one running as root (GWPrivilegedExecutor.h). */
@protocol FileOpExecutorProtocol

- (BOOL)setOperation:(NSData *)opinfo;

- (oneway void)calculateNumFiles;

@end


@interface FileOpInfo: NSObject <GWProgressRowDelegate>
{
  NSString *type;
  NSString *source;
  NSString *destination;
  NSMutableArray *files;
  NSMutableArray *dupfiles;
  NSData *cachedProcessedFilesData;
  NSMutableArray *completedItems;
  NSString *undoRole;
  BOOL undoReported;
  BOOL operationEnded;
  int ref;
  
  NSMutableDictionary *operationDict;
  NSMutableArray *notifNames;

  BOOL confirm;
  BOOL showwin;
  BOOL opdone;
  NSConnection *execconn;
  id <FileOpExecutorProtocol> executor;
  /* The stand-in executor while the operation runs as root. */
  GWPrivilegedExecutor *privilegedExecutor;
  NSNotificationCenter *nc;
  NSNotificationCenter *dnc;
  NSFileManager *fm;
  FileOpControl *control;
    
  id controller;  

  GWProgressRow *row;
  GWProgressEstimate *estimate;
  double itemTotal;
  double byteTotal;
  double bytesDone;
  /* Whether the bar counts bytes rather than items. */
  BOOL measuresBytes;
  /* Set while the status line tells what happens after the copy. */
  BOOL showsStatus;
}

+ (id)operationOfType:(NSString *)tp
                  ref:(int)rf
               source:(NSString *)src
          destination:(NSString *)dst
                files:(NSArray *)fls
         confirmation:(BOOL)conf
            usewindow:(BOOL)uwnd
           controller:(id)cntrl;

- (id)initWithOperationType:(NSString *)tp
                        ref:(int)rf
                     source:(NSString *)src
                destination:(NSString *)dst
                      files:(NSArray *)fls
               confirmation:(BOOL)conf
                  usewindow:(BOOL)uwnd
                 controller:(id)cntrl;

- (void)startOperation;

typedef enum {
  FileOpAuthorizationNotNeeded,
  FileOpAuthorizationGranted,
  FileOpAuthorizationRefused
} FileOpAuthorization;

/* Whether the operation runs as the user, as the administrator after
 * they agreed to give the password, or not at all. */
- (FileOpAuthorization)askForAuthorization;

/* Runs the operation as root: Workspace again, through sudo. */
- (void)launchPrivilegedExecutor;

/* The item or folder of the operation the user may not change, or nil
 * when they may do all of it themselves. */
- (NSString *)pathNeedingAuthorization;

- (void)detachOperationThread;

+ (void)executorDidFinishWithConnection:(NSConnection *)conn;

/* An error as the file system layers word it ("no such file or
 * directory!") as a sentence an alert can show. */
+ (NSString *)sentenceForError:(NSString *)error;

/* Asks what to do about an error with an item: Skip, Skip All or Stop. */
- (FileOpErrorAnswer)askToSkipItem:(NSString *)name afterError:(NSString *)error;

- (NSInteger)showErrorAlertWithMessage:(NSString *)message;

/* Asks about an item in the way, offering conflictChoicesForKind:. */
- (NSInteger)answerForConflictWithItem:(NSString *)name kind:(FileOpConflictKind)kind;

/* The choices offered for an item in the way, as NSNumbers holding a
 * FileOpConflictChoice, the default first: never Replace, which deletes
 * what is there. */
+ (NSArray *)conflictChoicesForKind:(FileOpConflictKind)kind;

/* The question asked about the item called name in the way. */
+ (NSString *)conflictQuestionForOperation:(NSString *)op
                                      name:(NSString *)name
                                      kind:(FileOpConflictKind)kind;

/* What the choices do, below the question. */
+ (NSString *)conflictExplanationForKind:(FileOpConflictKind)kind;

- (void)stop;

- (FileOpControl *)control;

- (void)showProgress;

- (void)setProgressItems:(double)items bytes:(double)bytes;

- (void)setProgressItemsDone:(double)items bytesDone:(double)bytes;

- (void)setStatusText:(NSString *)text;

- (void)hideProgress;

- (void)cacheProcessedFiles:(NSData *)data;

/* Adds what the executor run did, as an archived array of
 * GWFileUndoRecord item dictionaries. */
- (void)cacheCompletedItems:(NSData *)data;

- (NSArray *)completedItems;

/* GWFileUndoRoleKey of the operation dictionary: tells the undo history
 * whether this operation is a user action, an undo or a redo. */
- (void)setUndoRole:(NSString *)role;

- (void)cleanUpExecutor;

- (void)endOperation;

- (void)sendWillChangeNotification;

- (void)sendDidChangeNotification;

- (void)registerExecutor:(id)anObject;

- (void)connectionDidDie:(NSNotification *)notification;

- (NSString *)type;

- (NSString *)source;

- (NSString *)destination;

- (NSArray *)files;

- (NSArray *)dupfiles;

- (int)ref;

/* The title of the progress row for the given amount done: "Copying 12 of
 * 340 items to “Documents”". */
+ (NSString *)progressTitleForOperation:(NSString *)op
                              itemsDone:(NSUInteger)done
                             itemsTotal:(NSUInteger)total
                               itemName:(NSString *)name
                            destination:(NSString *)dst;

/* What deleting immediately or emptying the Trash asks before it starts:
 * the question, the explanation below it and the title of the button that
 * goes ahead. Nil for an operation the Trash can undo. */
+ (NSArray *)eraseConfirmationForOperation:(NSString *)op names:(NSArray *)names;

/* A free name in dir for a copy of name: "name copy.ext", then
 * "name copy 2.ext" and so on. */
+ (NSString *)nameForCopyOfName:(NSString *)name inDirectory:(NSString *)dir;

/* The bundle whose Localizable table holds the operation strings: the
 * application's own (Workspace.app), where every other string of the
 * application lives. Tests point it at the table in the source tree. */
+ (NSBundle *)stringsBundle;
+ (void)setStringsBundle:(NSBundle *)bundle;
+ (NSString *)confirmationTitleForOperation:(NSString *)op;
+ (NSString *)confirmationFormatForOperation:(NSString *)op
                                   itemCount:(NSUInteger)n;
+ (NSString *)confirmationMessageForOperation:(NSString *)op
                                    itemCount:(NSUInteger)n
                                       source:(NSString *)src
                                  destination:(NSString *)dst;

@end 


@class GWFileManager;
@class GWDestination;
@class GWDeferredMove;

@interface FileOpExecutor: NSObject <GWFileCopyObserver, GWMoveSourceGuard>
{
  NSString *operation;
  NSString *source;
  NSString *destination;
  NSMutableArray *files;
  NSMutableArray *procfiles;
  /* The name each entry of procfiles came from, at the same index. */
  NSMutableArray *procorigfiles;
  NSMutableArray *doneitems;
  double fcount;
  NSFileManager *fm;
  GWMetadataCopier *metaCopier;
  id <FileOpInfoProtocol> fileOp;
  /* Shared with the FileOpInfo of this operation, not through the
   * connection: see FileOpControl. */
  FileOpControl *control;
  /* Copies the data the way the destination needs (see GWFileManager). */
  GWFileManager *copyManager;
  GWDestination *target;
  /* A move to a removable device: the sources wait for the final flush. */
  GWDeferredMove *deferredMove;
  /* What was copied to a removable device and still needs its flush. */
  NSMutableArray *unflushedItems;
  /* Whether the data is what takes the time, so the progress counts its
   * bytes as well as the items. */
  BOOL byteProgress;
  double progressDone;
  NSTimeInterval progressReported;
  NSTimeInterval statusReported;
  /* The user chose Skip All: later errors are skipped without asking. */
  BOOL skipsAllErrors;
  /* Errors skipped so far, and how many of them came before the item now
   * worked on: a move keeps the source of an item that lost a file. */
  NSUInteger skippedErrors;
  NSUInteger skippedBeforeItem;
  /* Where the item being replaced waits until its replacement is in
   * place, nil when nothing is replaced. */
  NSString *replacedPath;
  /* The sidecar of the item being replaced, set aside with it, or nil. */
  NSString *replacedSidecarPath;
  /* The answers given with Apply to All, by FileOpConflictKind, or -1: a
   * Replace for files never deletes a folder unasked. */
  NSInteger rememberedConflictChoices[3];
  /* The source folders a move merged into others, each with the folder it
   * went into: they go once empty. */
  NSMutableArray *mergedSources;
}

/* The executor thread's entry point: ports, the operation's connection
 * (not retained) and the thread that made it. */
+ (void)runWithArguments:(NSArray *)args;

+ (void)setPorts:(NSArray *)thePorts control:(FileOpControl *)theControl;

/* An executor that reports to op, which it does not retain (it is the
 * proxy of the connection or outlives the executor), and stops when
 * theControl says so. */
- (id)initWithFileOp:(id <FileOpInfoProtocol>)op control:(FileOpControl *)theControl;

- (void)setFileop:(NSArray *)thePorts;

- (BOOL)setOperation:(NSData *)opinfo;

- (oneway void)calculateNumFiles;

- (oneway void)performOperation;

/* A new item begins: what -metadataCopier:mayRemoveSourceOfPath: answers
 * concerns the errors from here on. */
- (void)beginItem;

- (NSData *)processedFiles;

- (NSData *)completedItemsData;

- (BOOL)moveItem:(NSString *)src to:(NSString *)dst;

- (BOOL)copyItem:(NSString *)src to:(NSString *)dst;

/* Asks about an error with the item at path unless the user chose Skip
 * All or Stop before; YES goes on without the item. */
- (BOOL)proceedAfterError:(NSString *)error withItemAtPath:(NSString *)path;

/* The metadata of an item did not make it: asked like any error. */
- (void)continueAfterMetadataError:(NSError *)error;

- (void)doMove;

- (void)doCopy;

- (void)doLink;
- (void)doAlias;

- (void)doRemove;

- (void)doDuplicate;

- (void)doRename;

- (void)doNewFolder;

- (void)doNewFile;

- (void)doTrash;

/* Moves the item at path out of the way, to go for good with
 * -finishReplacing:at: once its replacement is there; NO when it stays. */
- (BOOL)setAsideItemAtPath:(NSString *)path;

- (void)finishReplacing:(BOOL)done at:(NSString *)dst;

@end 


@protocol FMProtocol

- (BOOL)_copyPath:(NSString *)source
	         toPath:(NSString *)destination
	        handler:(id)handler;

- (BOOL)_copyFile:(NSString *)source
	         toFile:(NSString *)destination
	        handler:(id)handler;

- (void)_sendToHandler:(id)handler
       willProcessPath:(NSString *)path;

- (BOOL)_proceedAccordingToHandler:(id)handler
                          forError:(NSString *)error
                            inPath:(NSString *)path;

- (BOOL)_proceedAccordingToHandler:(id)handler
                          forError:(NSString *)error
                            inPath:(NSString *)path
                          fromPath:(NSString *)fromPath
                            toPath:(NSString *)toPath;

@end

