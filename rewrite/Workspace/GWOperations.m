/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWOperations.h"
#import "GWArchive.h"
#import "GWLowDiskWarning.h"
#import "GWOperationsProgress.h"
#import "GWOperationsQuestion.h"
#import "GWRequestServices.h"

#include <sys/stat.h>
#include <unistd.h>

static NSString *Quoted(NSString *name)
{
  return [NSString stringWithFormat:@"“%@”", name ?: @""];
}

/* Paths grouped by their folder, in the caller's order: a request names
 * items inside one source folder (S-OPS-002). */
static NSArray *GroupsByParent(NSArray *paths)
{
  NSMutableArray *folders = [NSMutableArray array];
  NSMutableDictionary *names = [NSMutableDictionary dictionary];
  for (NSString *path in paths) {
    NSString *standard = [path stringByStandardizingPath];
    NSString *folder = [standard stringByDeletingLastPathComponent];
    NSMutableArray *list = [names objectForKey:folder];
    if (list == nil) {
      list = [NSMutableArray array];
      [names setObject:list forKey:folder];
      [folders addObject:folder];
    }
    if (![list containsObject:[standard lastPathComponent]]) {
      [list addObject:[standard lastPathComponent]];
    }
  }
  NSMutableArray *groups = [NSMutableArray array];
  for (NSString *folder in folders) {
    [groups addObject:@[ folder, [names objectForKey:folder] ]];
  }
  return groups;
}

static BOOL Exists(NSString *path)
{
  struct stat st;
  return lstat([path fileSystemRepresentation], &st) == 0;
}

/* The words of a refusal before anything starts (S-OPS-004 to S-OPS-007). */
static NSString *RefusalText(NSError *error)
{
  NSString *path = [[error userInfo] objectForKey:GWOperationErrorPathKey];
  NSString *name = [path lastPathComponent];
  if (![[error domain] isEqual:GWOperationErrorDomain]) {
    return GWErrorSentence([error localizedDescription]);
  }
  switch ((GWOperationErrorCode)[error code]) {
    case GWOperationErrorMissingItem:
      return [NSString stringWithFormat:@"%@ does not exist.", Quoted(path)];
    case GWOperationErrorProtectedFolder:
      return [NSString
          stringWithFormat:@"%@ is a protected folder and cannot be changed.", Quoted(name)];
    case GWOperationErrorReadOnlyVolume:
      return [NSString stringWithFormat:@"You do not have write permission for %@.", Quoted(name)];
    case GWOperationErrorAlreadyInFolder:
      return @"The items are already in this folder.";
    case GWOperationErrorIntoItself:
      return [NSString stringWithFormat:@"%@ cannot be put into itself.", Quoted(name)];
    case GWOperationErrorInUse:
      return @"Some files are in use by another operation!";
    case GWOperationErrorIsVolume:
      return [NSString
          stringWithFormat:@"%@ is a volume and cannot be moved to the Trash.", Quoted(name)];
    default:
      /* The engine's own reason, as a sentence (undo checks, S-OPS-505). */
      return GWErrorSentence([error localizedDescription]);
  }
}

/* The menu words of an undo record (S-OPS-501). */
static NSString *ActionWord(GWOperationKind kind)
{
  switch (kind) {
    case GWOperationKindCopy:
      return @"Copy";
    case GWOperationKindMove:
    case GWOperationKindPutBack:
      return @"Move";
    case GWOperationKindDuplicate:
      return @"Duplicate";
    case GWOperationKindTrash:
      return @"Move";
    case GWOperationKindLink:
      return @"Make Alias";
    case GWOperationKindRename:
      return @"Rename";
    case GWOperationKindNewFolder:
      return @"New Folder";
    case GWOperationKindNewFile:
      return @"New File";
    case GWOperationKindAlias:
      return @"Make Alias";
    default:
      return @"";
  }
}

static NSString *RecordTitle(NSString *prefix, GWUndoRecord *record)
{
  if (record == nil) {
    return prefix;
  }
  GWOperationKind kind = record.titleKind;
  if (kind == GWOperationKindNewFolder || kind == GWOperationKindNewFile) {
    return [NSString stringWithFormat:@"%@ %@", prefix, ActionWord(kind)];
  }
  NSString *what = record.itemCount == 1
                       ? Quoted(record.firstName)
                       : [NSString stringWithFormat:@"%lu Items", (unsigned long)record.itemCount];
  NSString *title = [NSString stringWithFormat:@"%@ %@ of %@", prefix, ActionWord(kind), what];
  if (kind == GWOperationKindTrash) {
    title = [title stringByAppendingString:@" to Trash"];
  }
  return title;
}

NSString *const GWOperationsActivityNotification = @"GWOperationsActivity";

@implementation GWOperations {
  /* What to do once an operation has ended, by operation. */
  NSMapTable *_completions;
  /* Operations whose item errors are skipped without a question: the user
   * data of a trashed bundle, where one failure must block nothing
   * (S-OPS-408). */
  NSHashTable *_quiet;
  NSConnection *_requests;
  /* When the last operation ended: its changes reach the views through
   * the folder models' change sources a moment later. */
  NSTimeInterval _lastEnd;
}

+ (instancetype)sharedOperations
{
  static GWOperations *shared;
  if (shared == nil) {
    shared = [[self alloc] init];
  }
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _queue = [GWOperationQueue sharedQueue];
    /* (T-036) The application's own binary is the administrator side
     * (S-OPS-012). */
    _queue.administratorCommand = GWAdministratorCommand([[NSBundle mainBundle] executablePath]);
    _completions = [NSMapTable strongToStrongObjectsMapTable];
    _quiet = [NSHashTable weakObjectsHashTable];
  }
  return self;
}

#pragma mark - Starting

/* Starts the requests of one action as one group, so requests for items
 * of several folders do not lock each other out; a refusal is shown.  The
 * queue reads the file system on its own thread, so a hung volume
 * never holds up the application; a refusal is told when it is found. */
- (void)startAll:(NSArray *)requests then:(void (^)(NSArray *operations))then
{
  void (^after)(NSArray *) = [then copy];
  [_queue addRequests:requests
             delegate:self
                 done:^(NSArray *operations, NSError *failure) {
                   if (operations == nil) {
                     [GWOperationsQuestion tellTitle:RefusalText(failure) text:nil];
                   }
                   else if (after != nil) {
                     after(operations);
                   }
                 }];
}

/* One request of kind per folder of paths. */
static NSArray *RequestsByFolder(GWOperationKind kind, NSArray *paths, NSString *destination)
{
  NSMutableArray *requests = [NSMutableArray array];
  for (NSArray *group in GroupsByParent(paths)) {
    NSString *folder = [group firstObject];
    NSString *to = destination;
    if (kind == GWOperationKindDuplicate || kind == GWOperationKindDelete) {
      to = folder;
    }
    [requests addObject:[GWOperationRequest requestWithKind:kind
                                                     source:folder
                                                destination:to
                                                      names:[group lastObject]]];
  }
  return requests;
}

- (BOOL)isInTrash:(NSString *)path
{
  return [_queue.trash containsPath:[path stringByStandardizingPath]];
}

- (NSString *)renameRefusalForPath:(NSString *)path
{
  return [_queue.trash renameRefusalForPath:path];
}

- (BOOL)isTrashFolder:(NSString *)path
{
  return [[path stringByStandardizingPath] isEqual:[_queue.trash.path stringByStandardizingPath]];
}

- (BOOL)transferPaths:(NSArray *)paths
             toFolder:(NSString *)folder
            operation:(NSDragOperation)operation
                error:(NSString **)error
{
  NSString *destination = [folder stringByStandardizingPath];
  GWOperationKind kind = GWOperationKindCopy;
  if (operation & NSDragOperationMove) {
    kind = GWOperationKindMove;
  }
  else if ((operation & NSDragOperationLink) && (operation & NSDragOperationGeneric)) {
    /* The alias drop (S-ALIAS-203) is marked apart from a plain link. */
    kind = GWOperationKindAlias;
  }
  else if (operation & NSDragOperationLink) {
    kind = GWOperationKindLink;
  }
  else if (!(operation & NSDragOperationCopy)) {
    if (error != NULL) {
      *error = @"the destination refuses the drop";
    }
    return NO;
  }
  /* A move onto the Trash is Move to Trash; a move out of the Trash is a
   * plain move, not a Put Back (S-OPS-003, S-OPS-404). */
  if (kind == GWOperationKindMove && [self isTrashFolder:destination]) {
    [self trashPaths:paths];
    return YES;
  }
  NSArray *requests = RequestsByFolder(kind, paths, destination);
  for (GWOperationRequest *request in requests) {
    /* An Option-drag into the items' own folder duplicates them
     * (S-OPS-006). */
    request.duplicatesInPlace = kind == GWOperationKindCopy;
  }
  [self startAll:requests then:nil];
  return YES;
}

- (void)duplicatePaths:(NSArray *)paths
{
  [self startAll:RequestsByFolder(GWOperationKindDuplicate, paths, nil) then:nil];
}

#pragma mark - Trash

- (void)trashPaths:(NSArray *)paths
{
  NSMutableArray *inTrash = [NSMutableArray array];
  NSMutableArray *outside = [NSMutableArray array];
  for (NSString *path in paths) {
    BOOL putBack = [self isInTrash:path] && ![self isTrashFolder:path];
    [(putBack ? inTrash : outside) addObject:path];
  }
  if ([inTrash count] > 0) {
    [self putBackPaths:inTrash];
  }
  if ([outside count] == 0) {
    return;
  }
  /* One bundle asks about its user data first (S-OPS-408). */
  if ([outside count] == 1 && [[self class] isPackage:[outside firstObject]]) {
    NSArray *data = [[self class] userDataOfBundle:[outside firstObject]];
    if ([data count] > 0) {
      [self offerUserData:data ofBundle:[outside firstObject]];
      return;
    }
  }
  [self trashPaths:outside quietPaths:@[] confirmed:NO];
}

/* paths and quietPaths go to the Trash as one action; item errors of the
 * quiet ones are skipped without a question (S-OPS-408). */
- (void)trashPaths:(NSArray *)paths quietPaths:(NSArray *)quietPaths confirmed:(BOOL)confirmed
{
  NSArray *loud = RequestsByFolder(GWOperationKindTrash, paths, nil);
  NSArray *requests =
      [loud arrayByAddingObjectsFromArray:RequestsByFolder(GWOperationKindTrash, quietPaths, nil)];
  for (GWOperationRequest *request in requests) {
    request.confirmed = confirmed;
  }
  NSUInteger first = [loud count];
  [self startAll:requests
            then:^(NSArray *operations) {
              for (NSUInteger i = first; i < [operations count]; i++) {
                [self->_quiet addObject:[operations objectAtIndex:i]];
              }
            }];
}

/* Menus ask on every event, and the Trash's records may lie on a volume
 * that does not answer. */
- (BOOL)canPutBackPaths:(NSArray *)paths
{
  if ([paths count] == 0) {
    return NO;
  }
  NSString *key = [@"putback:" stringByAppendingString:[paths componentsJoinedByString:@":"]];
  return [GWAskWithin(key, GWAskLimit, @NO, ^id {
    for (NSArray *group in GroupsByParent(paths)) {
      if (![self isTrashFolder:[group firstObject]] ||
          ![_queue.trash canPutBackNames:[group lastObject]]) {
        return @NO;
      }
    }
    return @YES;
  }) boolValue];
}

- (void)putBackPaths:(NSArray *)paths
{
  if (![self canPutBackPaths:paths]) {
    return;
  }
  [self startAll:RequestsByFolder(GWOperationKindPutBack, paths, nil) then:nil];
}

- (void)deletePaths:(NSArray *)paths
{
  [self startAll:RequestsByFolder(GWOperationKindDelete, paths, nil) then:nil];
}

- (BOOL)trashHasItems
{
  return ![_queue.trash isEmpty];
}

- (void)emptyTrash
{
  if (![self trashHasItems]) {
    return;
  }
  GWTrash *trash = _queue.trash;
  [self startAll:@[ [GWOperationRequest requestWithKind:GWOperationKindEmptyTrash
                                                 source:trash.path
                                            destination:trash.path
                                                  names:[trash visibleNames]] ]
            then:nil];
}

#pragma mark - User data of a bundle (S-OPS-408)

static NSString *BundleIdentifier(NSString *bundlePath)
{
  NSString *identifier = [GWBundleInfoAtPath(bundlePath) objectForKey:@"CFBundleIdentifier"];
  return [identifier isKindOfClass:[NSString class]] && [identifier length] > 0 ? identifier : nil;
}

+ (NSArray *)userDataOfBundle:(NSString *)bundlePath
{
  NSString *identifier = BundleIdentifier(bundlePath);
  if (identifier == nil) {
    return @[];
  }
  /* Matched on the identifier and on its last dot-separated part, in the
   * user's standard places only; nothing is found by scanning. */
  NSString *shortName = [[identifier componentsSeparatedByString:@"."] lastObject];
  NSMutableArray *libraries = [NSMutableArray
      arrayWithObject:[NSHomeDirectory() stringByAppendingPathComponent:@"Library"]];
  for (NSString *library in NSSearchPathForDirectoriesInDomains(NSLibraryDirectory,
                                                                NSUserDomainMask, YES)) {
    if (![libraries containsObject:library]) {
      [libraries addObject:library];
    }
  }
  NSMutableArray *candidates = [NSMutableArray array];
  for (NSString *library in libraries) {
    for (NSString *place in @[ @"Caches", @"Logs", @"Application Support", @"Preferences" ]) {
      NSString *folder = [library stringByAppendingPathComponent:place];
      for (NSString *name in @[ identifier, shortName ]) {
        [candidates addObject:[folder stringByAppendingPathComponent:name]];
        if ([place isEqual:@"Preferences"]) {
          [candidates addObject:[folder stringByAppendingPathComponent:
                                            [name stringByAppendingPathExtension:@"plist"]]];
        }
      }
    }
  }
  NSString *defaults = [NSHomeDirectory() stringByAppendingPathComponent:@"GNUstep/Defaults"];
  [candidates
      addObject:[defaults
                    stringByAppendingPathComponent:[identifier
                                                       stringByAppendingPathExtension:@"plist"]]];
  NSMutableArray *found = [NSMutableArray array];
  for (NSString *path in candidates) {
    if (Exists(path) && ![found containsObject:path]) {
      [found addObject:path];
    }
  }
  return found;
}

static BOOL IsPreferenceFile(NSString *path)
{
  return [path rangeOfString:@"/Preferences/"].location != NSNotFound ||
         [path rangeOfString:@"/Defaults/"].location != NSNotFound;
}

- (void)offerUserData:(NSArray *)data ofBundle:(NSString *)bundle
{
  /* Preference files start unchecked, everything else checked. */
  NSMutableArray *states = [NSMutableArray array];
  for (NSString *path in data) {
    [states addObject:@(!IsPreferenceFile(path))];
  }
  NSString *name = [[bundle lastPathComponent] stringByDeletingPathExtension];
  NSBeep();
  [GWOperationsQuestion
         askTitle:[NSString
                      stringWithFormat:@"Do you also want to move the data of %@ to the Trash?",
                                       Quoted(name)]
             text:@"These items belong to the application. Keeping or removing them is harmless."
          buttons:@[ @"Move to Trash", @"Cancel" ]
      cancelIndex:1
       checkboxes:data
           states:states
            reply:^(NSUInteger index, NSArray *checked) {
              if (index != 0) {
                return;
              }
              NSMutableArray *chosen = [NSMutableArray array];
              for (NSUInteger i = 0; i < [data count] && i < [checked count]; i++) {
                NSString *path = [data objectAtIndex:i];
                /* An item that cannot be moved is left where it is and
                 * blocks nothing (S-OPS-408). */
                if ([[checked objectAtIndex:i] boolValue] && Exists(path) &&
                    access([[path stringByDeletingLastPathComponent] fileSystemRepresentation],
                           W_OK) == 0) {
                  [chosen addObject:path];
                }
              }
              /* The user was asked once; the Trash moves do not ask again. */
              [self trashPaths:@[ bundle ] quietPaths:chosen confirmed:YES];
            }];
}

#pragma mark - New folder and rename

+ (NSString *)freeNewFolderNameIn:(NSString *)folder
{
  NSString *name = @"New Folder";
  for (NSUInteger n = 2; Exists([folder stringByAppendingPathComponent:name]); n++) {
    name = [NSString stringWithFormat:@"New Folder %lu", (unsigned long)n];
  }
  return name;
}

- (void)newFolderIn:(NSString *)folder completion:(void (^)(NSString *path))done
{
  NSString *name = [GWOperations freeNewFolderNameIn:folder];
  NSString *path = [[folder stringByStandardizingPath] stringByAppendingPathComponent:name];
  void (^finish)(NSString *) = [done copy];
  [self startAll:@[ [GWOperationRequest requestToCreate:GWOperationKindNewFolder
                                               inFolder:[folder stringByStandardizingPath]
                                                   name:name] ]
            then:^(NSArray *operations) {
              if (finish != nil) {
                [self afterOperation:[operations firstObject]
                             perform:^{
                               if (Exists(path)) {
                                 finish(path);
                               }
                             }];
              }
            }];
}

- (BOOL)renamePath:(NSString *)path toName:(NSString *)name error:(NSString **)error
{
  NSString *refusal = [self renameRefusalForPath:path];
  if (refusal != nil) {
    if (error != NULL) {
      *error = refusal;
    }
    return NO;
  }
  if (!GWNameIsUsable(name)) {
    if (error != NULL) {
      *error = [NSString stringWithFormat:@"The name %@ can\u2019t be used.\nTry using a name with "
                                          @"fewer characters or no punctuation marks.",
                                          Quoted(name)];
    }
    return NO;
  }
  NSString *target = [[path stringByDeletingLastPathComponent] stringByAppendingPathComponent:name];
  if ([target isEqualToString:path]) {
    return YES;
  }
  /* A name that differs only in case names the same item on some file
   * systems; only another item makes it taken. */
  if (Exists(target) && [[path lowercaseString] isEqual:[target lowercaseString]] == NO) {
    if (error != NULL) {
      *error = [NSString
          stringWithFormat:@"The name %@ is already taken. Please choose a different name.",
                           Quoted(name)];
    }
    return NO;
  }
  NSError *failure = nil;
  if ([_queue addRequest:[GWOperationRequest renameRequestFrom:path to:target]
                delegate:self
                   error:&failure] == nil) {
    if (error != NULL) {
      *error = RefusalText(failure);
    }
    return NO;
  }
  return YES;
}

#pragma mark - Undo and redo

- (NSString *)undoTitle
{
  return RecordTitle(@"Undo", _queue.undoStack.undoRecord);
}

- (NSString *)redoTitle
{
  return RecordTitle(@"Redo", _queue.undoStack.redoRecord);
}

- (BOOL)canUndo
{
  return _queue.undoStack.undoRecord != nil;
}

- (BOOL)canRedo
{
  return _queue.undoStack.redoRecord != nil;
}

- (void)undo
{
  NSError *failure = nil;
  if ([_queue undoWithDelegate:self error:&failure] == nil && failure != nil) {
    [GWOperationsQuestion tellTitle:@"The operation can\u2019t be undone."
                               text:RefusalText(failure)];
  }
}

- (void)redo
{
  NSError *failure = nil;
  if ([_queue redoWithDelegate:self error:&failure] == nil && failure != nil) {
    [GWOperationsQuestion tellTitle:@"The operation can\u2019t be redone."
                               text:RefusalText(failure)];
  }
}

#pragma mark - Requests from other processes (S-OPS-603)

- (oneway void)trashExternalPaths:(NSArray *)paths alreadyConfirmed:(BOOL)confirmed
{
  /* The caller must never wait on us: the work runs on a later turn. */
  /* What arrives may be proxies of the caller's objects; each entry is
   * copied before it is looked at, and anything odd is skipped without
   * raising. */
  NSMutableArray *valid = [NSMutableArray array];
  @try {
    if (![paths isKindOfClass:[NSArray class]]) {
      return;
    }
    NSUInteger count = [paths count];
    for (NSUInteger i = 0; i < count; i++) {
      id entry = [paths objectAtIndex:i];
      if ([entry isKindOfClass:[NSString class]]) {
        [valid addObject:[NSString stringWithString:entry]];
      }
    }
  }
  @catch (NSException *e) {
    return;
  }
  NSArray *candidates = [valid copy];
  [valid removeAllObjects];
  for (NSString *entry in candidates) {
    if (![entry isAbsolutePath] || !Exists(entry)) {
      continue;
    }
    NSString *path = [entry stringByStandardizingPath];
    struct stat st, up;
    /* Mount points are skipped rather than guessed at (S-OPS-407). */
    if (stat([path fileSystemRepresentation], &st) == 0 &&
        stat([[path stringByDeletingLastPathComponent] fileSystemRepresentation], &up) == 0 &&
        (st.st_dev != up.st_dev || [path isEqual:@"/"])) {
      continue;
    }
    [valid addObject:[NSString stringWithString:path]];
  }
  if ([valid count] == 0) {
    return;
  }
  NSDictionary *job = @{ @"paths" : valid, @"confirmed" : @(confirmed) };
  [[NSRunLoop mainRunLoop] performSelector:@selector(runExternalTrash:)
                                    target:self
                                  argument:job
                                     order:0
                                     modes:@[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
}

- (void)runExternalTrash:(NSDictionary *)job
{
  BOOL confirmed = [[job objectForKey:@"confirmed"] boolValue];
  /* Each group is shown first, so the user sees what goes; then all go as
   * the menu command does. */
  for (NSArray *group in GroupsByParent([job objectForKey:@"paths"])) {
    [_host operationsShowItems:[group lastObject] inFolder:[group firstObject]];
  }
  [self trashPaths:[job objectForKey:@"paths"] quietPaths:@[] confirmed:confirmed];
}

- (void)startRequestService
{
  if (_requests != nil) {
    return;
  }
  NSConnection *connection = [[NSConnection alloc] init];
  [connection setRootObject:self];
  [connection addRequestMode:NSModalPanelRunLoopMode];
  [connection addRequestMode:NSEventTrackingRunLoopMode];
  if ([connection registerName:@"Workspace"]) {
    _requests = connection;
  }
  /* Also when another process holds the name: NSWorkspace would hand this
   * process's own launches to it. */
  GWBecomeWorkspaceApplication();
}

- (void)afterOperation:(GWOperation *)operation perform:(void (^)(void))block
{
  if (operation == nil || block == nil || operation.state == GWOperationStateDone ||
      operation.state == GWOperationStateFailed) {
    return;
  }
  void (^earlier)(void) = [_completions objectForKey:operation];
  void (^later)(void) = [block copy];
  [_completions setObject:^{
    if (earlier != nil) {
      earlier();
    }
    later();
  }
                   forKey:operation];
}

#pragma mark - Test protocol

static NSString *ProtocolType(GWOperationKind kind)
{
  switch (kind) {
    case GWOperationKindCopy:
      return @"copy";
    case GWOperationKindMove:
      return @"move";
    case GWOperationKindLink:
      return @"link";
    case GWOperationKindDuplicate:
      return @"duplicate";
    case GWOperationKindTrash:
      return @"trash";
    case GWOperationKindPutBack:
      return @"putback";
    case GWOperationKindDelete:
      return @"delete";
    case GWOperationKindEmptyTrash:
      return @"emptytrash";
    case GWOperationKindRename:
      return @"rename";
    case GWOperationKindNewFolder:
      return @"newfolder";
    case GWOperationKindNewFile:
      return @"newfile";
    case GWOperationKindAlias:
      return @"alias";
    case GWOperationKindCompress:
      return @"compress";
    case GWOperationKindExtract:
      return @"extract";
  }
  return @"unknown";
}

static NSString *ProtocolState(GWOperationState state)
{
  switch (state) {
    case GWOperationStateWaiting:
      return @"waiting";
    case GWOperationStateDone:
      return @"done";
    case GWOperationStateFailed:
      return @"failed";
    default:
      return @"running";
  }
}

- (NSArray *)protocolDescriptions
{
  NSMutableArray *result = [NSMutableArray array];
  for (GWOperation *operation in _queue.operations) {
    [result addObject:@{
      @"id" : @(operation.identifier),
      @"type" : ProtocolType(operation.kind),
      @"state" : ProtocolState(operation.state),
      @"progress" : [[operation status] objectForKey:GWOperationProgressKey] ?: @0
    }];
  }
  return result;
}

- (void)warnIfStartupDiskIsLow
{
  NSString *text = GWStartupDiskLowText();
  if (text != nil) {
    [GWOperationsQuestion noteTitle:@"Low Disk Space" text:text];
  }
}

- (BOOL)isIdle
{
  /* An operation waiting for an answer is not running: whoever is asked
   * answers the panel next.  A pending one waits either for its
   * confirmation, which is such a question, or for another operation. */
  if (_queue.submissions > 0 || [NSDate timeIntervalSinceReferenceDate] - _lastEnd < 0.5) {
    return NO;
  }
  BOOL asking = [GWOperationsQuestion isAsking];
  for (GWOperation *operation in _queue.operations) {
    GWOperationState state = operation.state;
    if (state == GWOperationStateRunning || (state == GWOperationStatePending && !asking)) {
      return NO;
    }
  }
  return YES;
}

#pragma mark - Engine delegate (main thread)

- (void)operation:(GWOperation *)operation confirmWithReply:(void (^)(BOOL proceed))reply
{
  GWOperationRequest *request = operation.request;
  NSUInteger count = [request.names count];
  NSString *first = [request.names firstObject];
  /* The folder by its name, as its icon shows it, not by its path. */
  NSString *destination = [request.destination lastPathComponent];
  NSString *title = nil;
  NSString *text = nil;
  NSArray *buttons = nil;
  /* Whole sentences, one string each, never assembled from fragments
   * (S-OPS-009). */
  switch (request.kind) {
    case GWOperationKindDelete:
      if (count == 1) {
        title = [NSString stringWithFormat:@"Are you sure you want to delete %@?",
                                           Quoted([request.names firstObject])];
        text = @"This item will be deleted immediately. You can\u2019t undo this action.";
      }
      else {
        title = [NSString stringWithFormat:@"Are you sure you want to delete these %lu items?",
                                           (unsigned long)count];
        text = @"These items will be deleted immediately. You can\u2019t undo this action.";
      }
      buttons = @[ @"Delete", @"Cancel" ];
      break;
    case GWOperationKindEmptyTrash:
      title = @"Are you sure you want to permanently erase the items in the Trash?";
      text = @"You can\u2019t undo this action.";
      buttons = @[ @"Empty Trash", @"Cancel" ];
      break;
    case GWOperationKindTrash:
      title = count == 1
                  ? [NSString stringWithFormat:@"Are you sure you want to move %@ to the Trash?",
                                               Quoted(first)]
                  : [NSString stringWithFormat:@"Are you sure you want to move these %lu "
                                               @"items to the Trash?",
                                               (unsigned long)count];
      buttons = @[ @"Move to Trash", @"Cancel" ];
      break;
    case GWOperationKindMove:
      title = count == 1 ? [NSString stringWithFormat:@"Are you sure you want to move %@ to %@?",
                                                      Quoted(first), Quoted(destination)]
                         : [NSString stringWithFormat:@"Are you sure you want to move these %lu "
                                                      @"items to %@?",
                                                      (unsigned long)count, Quoted(destination)];
      buttons = @[ @"Move", @"Cancel" ];
      break;
    case GWOperationKindCopy:
      title = count == 1 ? [NSString stringWithFormat:@"Are you sure you want to copy %@ to %@?",
                                                      Quoted(first), Quoted(destination)]
                         : [NSString stringWithFormat:@"Are you sure you want to copy these %lu "
                                                      @"items to %@?",
                                                      (unsigned long)count, Quoted(destination)];
      buttons = @[ @"Copy", @"Cancel" ];
      break;
    case GWOperationKindLink:
      title = count == 1
                  ? [NSString stringWithFormat:@"Are you sure you want to make a link to %@ in %@?",
                                               Quoted(first), Quoted(destination)]
                  : [NSString stringWithFormat:@"Are you sure you want to make links to these %lu "
                                               @"items in %@?",
                                               (unsigned long)count, Quoted(destination)];
      buttons = @[ count == 1 ? @"Make Link" : @"Make Links", @"Cancel" ];
      break;
    case GWOperationKindAlias:
      title = count == 1
                  ? [NSString stringWithFormat:@"Are you sure you want to make an alias of %@?",
                                               Quoted(first)]
                  : [NSString stringWithFormat:@"Are you sure you want to make aliases of these "
                                               @"%lu items?",
                                               (unsigned long)count];
      buttons = @[ count == 1 ? @"Make Alias" : @"Make Aliases", @"Cancel" ];
      break;
    case GWOperationKindDuplicate:
      title =
          count == 1
              ? [NSString stringWithFormat:@"Are you sure you want to duplicate %@?", Quoted(first)]
              : [NSString stringWithFormat:@"Are you sure you want to duplicate these %lu items?",
                                           (unsigned long)count];
      buttons = @[ @"Duplicate", @"Cancel" ];
      break;
    case GWOperationKindPutBack:
      title =
          count == 1
              ? [NSString stringWithFormat:@"Are you sure you want to put back %@?", Quoted(first)]
              : [NSString stringWithFormat:@"Are you sure you want to put back these %lu items?",
                                           (unsigned long)count];
      buttons = @[ @"Put Back", @"Cancel" ];
      break;
    default:
      /* No other operation has a Confirmation box (S-PREF-108). */
      reply(YES);
      return;
  }
  void (^answer)(BOOL) = [reply copy];
  [GWOperationsQuestion confirmTitle:title
                                text:text
                             buttons:buttons
                         cancelIndex:1
                               reply:^(NSUInteger index) {
                                 answer(index == 0);
                               }];
}

- (void)operation:(GWOperation *)operation
    resolveConflict:(GWOperationConflict *)conflict
              reply:(void (^)(GWConflictChoice choice, BOOL applyToAll))reply
{
  NSString *name = Quoted([conflict.destinationPath lastPathComponent]);
  NSString *verb = conflict.isCopy ? @"copying" : @"moving";
  NSString *title = nil;
  NSString *text = nil;
  /* S-OPS-102, whole sentences per case. */
  if (conflict.type == GWConflictTypeFolders) {
    title = [NSString stringWithFormat:@"A folder named %@ already exists in this location. Do "
                                       @"you want to merge it with the one you\u2019re %@?",
                                       name, verb];
    text = @"Merge keeps the items in the existing folder and adds the new ones. Replace deletes "
           @"the existing folder and everything in it.";
  }
  else {
    title = [NSString stringWithFormat:@"An item named %@ already exists in this location. Do "
                                       @"you want to replace it with the one you\u2019re %@?",
                                       name, verb];
    text = conflict.type == GWConflictTypeMixed
               ? @"Keep Both keeps the existing item and gives the new one another name. Replace "
                 @"deletes the existing item and, if it is a folder, everything in it."
               : @"Keep Both keeps the existing item and gives the new one another name.";
  }
  NSDictionary *words = @{
    @(GWConflictChoiceMerge) : @"Merge",
    @(GWConflictChoiceKeepBoth) : @"Keep Both",
    @(GWConflictChoiceSkip) : @"Skip",
    @(GWConflictChoiceReplace) : @"Replace",
    @(GWConflictChoiceStop) : @"Stop"
  };
  NSMutableArray *buttons = [NSMutableArray array];
  NSArray *choices = conflict.choices;
  NSInteger stopIndex = -1;
  for (NSNumber *choice in choices) {
    if ([choice integerValue] == GWConflictChoiceStop) {
      stopIndex = (NSInteger)[buttons count];
    }
    [buttons addObject:[words objectForKey:choice] ?: @"?"];
  }
  void (^answer)(GWConflictChoice, BOOL) = [reply copy];
  [GWOperationsQuestion
         askTitle:title
             text:text
          buttons:buttons
      cancelIndex:stopIndex
       checkboxes:@[ @"Apply to All" ]
           states:nil
            reply:^(NSUInteger index, NSArray *checked) {
              GWConflictChoice choice =
                  index < [choices count]
                      ? (GWConflictChoice)[[choices objectAtIndex:index] integerValue]
                      : GWConflictChoiceStop;
              answer(choice, [[checked firstObject] boolValue]);
            }];
}

- (void)operation:(GWOperation *)operation
      handleError:(NSError *)error
            reply:(void (^)(GWErrorChoice choice))reply
{
  if ([_quiet containsObject:operation]) {
    reply(GWErrorChoiceSkipAll);
    return;
  }
  if ([[error domain] isEqual:GWOperationErrorDomain] &&
      ([error code] == GWOperationErrorDeviceFlush ||
       [error code] == GWOperationErrorSourceNotDeleted ||
       [error code] == GWOperationErrorSourceChanged)) {
    /* The end of a copy to a device: the error's words are the alert (S-OPS-210). */
    void (^done)(GWErrorChoice) = [reply copy];
    NSString *text = [[error userInfo] objectForKey:NSLocalizedRecoverySuggestionErrorKey];
    [GWOperationsQuestion askTitle:[error localizedDescription]
                              text:text ?: @""
                           buttons:@[ @"OK" ]
                       cancelIndex:0
                             reply:^(NSUInteger index) {
                               done(GWErrorChoiceSkip);
                             }];
    return;
  }
  NSString *path = [[error userInfo] objectForKey:GWOperationErrorPathKey]
                       ?: [[error userInfo] objectForKey:NSFilePathErrorKey];
  NSString *title = [NSString
      stringWithFormat:@"The operation can\u2019t be completed because of a problem with %@.",
                       Quoted([path lastPathComponent])];
  void (^answer)(GWErrorChoice) = [reply copy];
  [GWOperationsQuestion askTitle:title
                            text:GWErrorSentence([error localizedDescription])
                         buttons:@[ @"Skip", @"Skip All", @"Stop" ]
                     cancelIndex:2
                           reply:^(NSUInteger index) {
                             answer(index == 1   ? GWErrorChoiceSkipAll
                                    : index == 2 ? GWErrorChoiceStop
                                                 : GWErrorChoiceSkip);
                           }];
}

/* (T-036) S-OPS-012: one alert for the whole operation. */
- (void)operation:(GWOperation *)operation
    authenticateForPath:(NSString *)path
                  reply:(void (^)(BOOL authenticate))reply
{
  void (^answer)(BOOL) = [reply copy];
  [GWOperationsQuestion
         askTitle:[NSString stringWithFormat:@"You don\u2019t have permission to change %@.",
                                             Quoted([path lastPathComponent])]
             text:@"To go on, authenticate as an administrator."
          buttons:@[ @"Authenticate", @"Cancel" ]
      cancelIndex:1
            reply:^(NSUInteger index) {
              answer(index == 0);
            }];
}

static BOOL ShowsProgress(GWOperationKind kind)
{
  /* Rename, new folder and new file show no progress (S-OPS-008). */
  return kind != GWOperationKindRename && kind != GWOperationKindNewFolder &&
         kind != GWOperationKindNewFile;
}

- (void)operationDidStart:(GWOperation *)operation
{
  GWOperationRequest *request = operation.request;
  if (operation.kind == GWOperationKindTrash) {
    NSMutableArray *paths = [NSMutableArray array];
    for (NSString *name in request.names) {
      [paths addObject:[request.source stringByAppendingPathComponent:name]];
    }
    [_host operationsDidStartTrashingPaths:paths];
  }
  if (ShowsProgress(operation.kind)) {
    [[GWOperationsProgress sharedProgress] addOperation:operation];
    [self announceActivityWithout:nil];
  }
}

- (void)operationDidUpdateProgress:(GWOperation *)operation
{
  [[GWOperationsProgress sharedProgress] updateOperation:operation];
  [self announceActivityWithout:nil];
}

- (void)announceActivityWithout:(GWOperation *)ended
{
  double sum = 0;
  NSUInteger count = 0;
  for (GWOperation *operation in _queue.operations) {
    if (operation != ended && ShowsProgress(operation.kind)) {
      sum += [[[operation status] objectForKey:GWOperationProgressKey] doubleValue];
      count++;
    }
  }
  [[NSNotificationCenter defaultCenter]
      postNotificationName:GWOperationsActivityNotification
                    object:self
                  userInfo:count > 0 ? @{ @"progress" : @(sum / count) } : @{}];
}

/* What Duplicate, a pasted copy, a put back and an undo or redo made is
 * selected where it shows, as in the old application. */
- (void)announceResultsOf:(GWOperation *)operation
{
  GWOperationKind kind = operation.request.kind;
  BOOL selects = kind == GWOperationKindDuplicate || kind == GWOperationKindCopy ||
                 kind == GWOperationKindPutBack || operation.request.undoRole != GWUndoRoleNone;
  if (!selects || operation.state != GWOperationStateDone ||
      ![_host respondsToSelector:@selector(operationsDidMakeItems:inFolder:)]) {
    return;
  }
  NSMutableArray *folders = [NSMutableArray array];
  NSMutableDictionary *names = [NSMutableDictionary dictionary];
  for (GWOperationItem *item in operation.completedItems) {
    NSString *folder = [item.toPath stringByDeletingLastPathComponent];
    if ([item.toPath length] == 0 || [folder length] == 0) {
      continue;
    }
    if ([names objectForKey:folder] == nil) {
      [names setObject:[NSMutableArray array] forKey:folder];
      [folders addObject:folder];
    }
    [[names objectForKey:folder] addObject:[item.toPath lastPathComponent]];
  }
  for (NSString *folder in folders) {
    [_host operationsDidMakeItems:[names objectForKey:folder] inFolder:folder];
  }
}

- (void)operationDidFinish:(GWOperation *)operation
{
  _lastEnd = [NSDate timeIntervalSinceReferenceDate];
  [[GWOperationsProgress sharedProgress] removeOperation:operation];
  [self announceActivityWithout:operation];
  /* The windows show the result as soon as the operation ends, not when
   * the change service gets round to it. */
  GWOperationRequest *request = operation.request;
  for (NSString *folder in [NSSet setWithObjects:request.source, request.destination, nil]) {
    [GWFolderModel noteChangedNames:[NSSet set] inFolder:folder];
  }
  /* Errors that are not about one item end the operation with one alert
   * (S-OPS-113); a stop by the user is no failure. */
  NSError *error = operation.error;
  /* (T-036) A refused password was reported by the password prompt
   * already (S-OPS-013). */
  BOOL said = [[error domain] isEqual:GWOperationErrorDomain] &&
              ([error code] == GWOperationErrorUserCancelled ||
               [error code] == GWOperationErrorAdministratorRefused);
  if (operation.state == GWOperationStateFailed && error != nil && !said) {
    [GWOperationsQuestion tellTitle:@"The operation can\u2019t be completed."
                               text:GWErrorSentence([error localizedDescription])];
  }
  [self announceResultsOf:operation];
  void (^completion)(void) = [_completions objectForKey:operation];
  if (completion != nil) {
    [_completions removeObjectForKey:operation];
    completion();
  }
}

#pragma mark - Helpers the viewers share

+ (BOOL)isPackage:(NSString *)path
{
  return GWPathIsPackage(path);
}

+ (BOOL)hasPasteContent
{
  return
      [[[GWCutSet sharedCutSet] paths] count] > 0 ||
      [[NSPasteboard generalPasteboard] availableTypeFromArray:@[ NSFilenamesPboardType ]] != nil;
}

+ (BOOL)setLabel:(GWLabel)label ofPath:(NSString *)path
{
  /* The one writer of Core: the attribute, or the sidecar where the system
   * or the file system keeps no attributes, so labels work on the BSDs
   * and on FAT disks too (S-CORE-026). */
  return [GWItemInfo setLabel:label ofPath:path error:NULL];
}

+ (BOOL)compressPaths:(NSArray *)paths
{
  if ([paths count] == 0) {
    return NO;
  }
  NSString *folder = [[paths firstObject] stringByDeletingLastPathComponent];
  NSString *base = [paths count] == 1 ? [[paths firstObject] lastPathComponent] : @"Archive";
  NSString *archive =
      [folder stringByAppendingPathComponent:[base stringByAppendingString:@".zip"]];
  /* An existing output is never replaced nor renamed around (S-OPS-701). */
  if (Exists(archive)) {
    [GWOperationsQuestion
        tellTitle:[NSString stringWithFormat:@"An item named %@ already exists in this location.",
                                             Quoted([archive lastPathComponent])]
             text:nil];
    return NO;
  }
  NSMutableArray *names = [NSMutableArray array];
  for (NSString *path in paths) {
    [names addObject:[path lastPathComponent]];
  }
  NSDictionary *job = @{ @"folder" : folder, @"names" : names, @"archive" : archive };
  /* The work runs on a thread of its own so the command returns at once;
   * never on a libdispatch worker (S-OPS-701). */
  [NSThread detachNewThreadSelector:@selector(writeArchive:) toTarget:self withObject:job];
  return YES;
}

/* The archiving tool: bsdtar writes zip everywhere it exists (the BSDs'
 * own tar is bsdtar); zip is the fallback. */
static NSArray *ArchiveCommand(NSString *output, NSArray *names)
{
  NSArray *folders = @[ @"/usr/bin", @"/usr/local/bin", @"/bin" ];
  NSFileManager *files = [NSFileManager defaultManager];
  for (NSString *folder in folders) {
    NSString *tool = [folder stringByAppendingPathComponent:@"bsdtar"];
    if ([files isExecutableFileAtPath:tool]) {
      return [@[ tool, @"--format", @"zip", @"-cf", output ] arrayByAddingObjectsFromArray:names];
    }
  }
  for (NSString *folder in folders) {
    NSString *tool = [folder stringByAppendingPathComponent:@"zip"];
    if ([files isExecutableFileAtPath:tool]) {
      return [@[ tool, @"-qry", output ] arrayByAddingObjectsFromArray:names];
    }
  }
  return nil;
}

+ (void)writeArchive:(NSDictionary *)job
{
  @autoreleasepool {
    NSString *archive = [job objectForKey:@"archive"];
    /* Written under a temporary name outside the folder and renamed, so
     * the archive appears only when it is complete. */
    NSString *unique = [[NSProcessInfo processInfo] globallyUniqueString];
    NSString *temporary = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-archive-%@.zip", unique]];
    NSArray *command = ArchiveCommand(temporary, [job objectForKey:@"names"]);
    BOOL done = NO;
    if (command != nil) {
      NSTask *task = [[NSTask alloc] init];
      [task setLaunchPath:[command firstObject]];
      [task setArguments:[command subarrayWithRange:NSMakeRange(1, [command count] - 1)]];
      [task setCurrentDirectoryPath:[job objectForKey:@"folder"]];
      [task setStandardOutput:[NSFileHandle fileHandleWithNullDevice]];
      [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
      @try {
        [task launch];
        [task waitUntilExit];
        done = [task terminationStatus] == 0;
      }
      @catch (NSException *e) {
        done = NO;
      }
    }
    if (done && !Exists(archive)) {
      if (rename([temporary fileSystemRepresentation], [archive fileSystemRepresentation]) != 0) {
        done = [[NSFileManager defaultManager] copyItemAtPath:temporary toPath:archive error:NULL];
      }
    }
    else {
      done = NO;
    }
    /* A stopped or failed compression leaves nothing behind. */
    unlink([temporary fileSystemRepresentation]);
    if (!done) {
      [self performSelectorOnMainThread:@selector(reportArchiveFailure:)
                             withObject:archive
                          waitUntilDone:NO
                                  modes:@[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
    }
  }
}

+ (void)reportArchiveFailure:(NSString *)archive
{
  [GWOperationsQuestion
      tellTitle:[NSString stringWithFormat:@"The archive %@ could not be created.",
                                           Quoted([archive lastPathComponent])]
           text:@"An item could not be read, or no archiving tool is installed."];
}

+ (void)expandArchiveAtPath:(NSString *)path
{
  [NSThread detachNewThreadSelector:@selector(expandInBackground:) toTarget:self withObject:path];
}

+ (void)expandInBackground:(NSString *)path
{
  @autoreleasepool {
    if (GWExpandArchive(path) == nil) {
      [self performSelectorOnMainThread:@selector(reportExpandFailure:)
                             withObject:path
                          waitUntilDone:NO
                                  modes:@[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
    }
  }
}

+ (void)reportExpandFailure:(NSString *)path
{
  [GWOperationsQuestion
      tellTitle:[NSString
                    stringWithFormat:@"%@ could not be expanded.", Quoted([path lastPathComponent])]
           text:@"The archive may be damaged, or in a format that cannot be read."];
}

@end
