/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What the queue and the operation tell each other; not installed. */

#import "GWOperation.h"
#import "GWOperationQueue.h"

@class GWTrash;

/* The run loop modes of a hand-over to the main thread. */
NSArray *GWMainModes(void);

@interface GWOperationRequest ()
- (instancetype)copyWithKind:(GWOperationKind)kind;
@end

@interface GWOperationQueue ()
/* Sent on the main thread, once, when an operation has ended. */
- (void)operationDidEnd:(GWOperation *)operation;
/* Sent on the main thread when a pending operation is stopped. */
- (void)cancelPendingOperation:(GWOperation *)operation;
- (void)postChange:(NSString *)name info:(NSDictionary *)info;
@end

@interface GWOperation ()

- (instancetype)initWithRequest:(GWOperationRequest *)request
                     identifier:(NSUInteger)identifier
                          queue:(GWOperationQueue *)queue
                          trash:(GWTrash *)trash;

/* The paths the operation takes away or changes, and those it only reads
 * (S-OPS-007). */
@property (nonatomic, copy) NSArray *exclusivePaths;
@property (nonatomic, copy) NSArray *sharedPaths;
/* What the operation's items are while it runs (S-OPS-007a): the paths it
 * reads, takes away or creates, with everything inside them, and the
 * folder it puts them in, alone. */
@property (nonatomic, copy) NSDictionary *busyNames; /* folder -> names of busy items */
@property (nonatomic, copy) NSArray *busyItems;      /* the busy items elsewhere, as paths */
@property (nonatomic, copy) NSString *busyFolder;
/* Operations of one undo or redo never lock each other out. */
@property (nonatomic) NSUInteger group;
/* Operations with the same key run one after the other. */
@property (nonatomic, copy) NSString *volumeKey;
@property (nonatomic) BOOL treatsMovesAsCrossVolume;
@property (nonatomic) BOOL started;
/* Waiting for the user's answer to the confirmation. */
@property (nonatomic) BOOL confirmationPending;
/* (T-036) Set when the operation runs as the administrator through this
 * command (S-OPS-012). */
@property (nonatomic, copy) NSArray *administratorCommand;
/* The path the user may not change; found before admission. */
@property (nonatomic, copy) NSString *needsAdministrator;

/* Asks the delegate for confirmation on the next turn of the main loop and
 * calls back with the answer. */
- (void)requestConfirmation:(void (^)(BOOL proceed))done;
/* (T-036) The same for the administrator question about path. */
- (void)requestAuthenticationForPath:(NSString *)path done:(void (^)(BOOL authenticate))done;
/* Posts the will-change notice and starts the thread. */
- (void)start;
/* Ends an operation that never started (cancelled confirmation, Stop while
 * pending). */
- (void)endWithoutRunning;

/* For the work of the worker thread, also in other files. */
- (void)setCurrentPath:(NSString *)path;
- (void)setTotalObjects:(unsigned long long)objects bytes:(unsigned long long)bytes;
- (void)addBytes:(unsigned long long)bytes;
- (void)addObjects:(unsigned long long)objects visible:(unsigned long long)visible;
- (void)recordFrom:(NSString *)from to:(NSString *)to;
/* The error the operation ends with (S-OPS-113). */
- (void)setFinalError:(NSError *)error;

@end

/* Compress and Extract, on the worker thread (GWOperationArchive.m). */
@interface GWOperation (Archive)
- (void)runCompress;
- (void)runExtract;
@end
