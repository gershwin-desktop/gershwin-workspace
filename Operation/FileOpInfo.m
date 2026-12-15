/* FileOpInfo.m
 *  
 * Copyright (C) 2004-2018 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 *         Riccardo Mottola <rm@gnu.org>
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
#import <AppKit/AppKit.h>
#import <GNUstepBase/GNUstep.h>

#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#if defined(_WIN32)
#include <direct.h>
#endif

#import "FSNAlias.h"

#import "FileOpInfo.h"
#import "Operation.h"
#import "GWMetadataCopier.h"
#import "GWFileUndoRecord.h"
#import "GWFileUndoStack.h"
#import "GWTrashOrigins.h"
#import "GWFileManager.h"
#import "GWDestinationClassifier.h"
#import "GWDeferredMove.h"
#import "GWProgressEstimate.h"
#import "AppearanceMetrics.h"
#import "FSNode.h"
#import "FSNodeRep.h"
#import "FSNAuthorization.h"
#import "FSNFunctions.h"
#import "GWPrivilegedExecutor.h"
#import "GWConflictPanel.h"


/* On a bar that counts bytes every folder entry weighs like a small file,
 * so that a tree of empty files still moves it. */
#define ENTRY_PROGRESS_BYTES (4096.0)
/* How often the executor thread tells the progress row, at most. */
#define PROGRESS_INTERVAL (0.1)

/* Looked up in the application's own table (see +stringsBundle), where the
 * titles and every other string of the application live. */
#define FOString(key) [[FileOpInfo stringsBundle] localizedStringForKey: (key) value: @"" table: nil]

@implementation FileOpControl

- (BOOL)isStopped
{
  return __atomic_load_n(&_stopped, __ATOMIC_ACQUIRE);
}

- (void)setStopped:(BOOL)flag
{
  __atomic_store_n(&_stopped, flag, __ATOMIC_RELEASE);
  [_observer controlDidChangeStopped: self];
}

- (void)setObserver:(id <FileOpControlObserver>)observer
{
  _observer = observer;
}

@end

/* How many entries below an item to look at for one the user may not
 * remove before the operation starts; past them its errors tell. */
static const NSUInteger AuthorizationScanLimit = 20000;

@interface FileOpInfo () <GWPrivilegedExecutorOwner>
@end

@implementation FileOpInfo

- (NSString *)description
{
  return [NSString stringWithFormat: @"%@ from: %@ to: %@", type, source, destination];
}

- (void)dealloc
{
  [nc removeObserver: self];

  RELEASE (operationDict);
  RELEASE (type);
  RELEASE (source);
  RELEASE (destination);
  RELEASE (files);
  RELEASE (cachedProcessedFilesData);
  RELEASE (completedItems);
  RELEASE (undoRole);
  RELEASE (dupfiles);
  RELEASE (notifNames);
  RELEASE (estimate);
  RELEASE (control);
  
  DESTROY (executor);
  DESTROY (execconn);
  [privilegedExecutor close];
  DESTROY (privilegedExecutor);

  [super dealloc];
}

+ (id)operationOfType:(NSString *)tp
                  ref:(int)rf
               source:(NSString *)src
          destination:(NSString *)dst
                files:(NSArray *)fls
         confirmation:(BOOL)conf
            usewindow:(BOOL)uwnd
           controller:(id)cntrl
{
  return AUTORELEASE ([[self alloc] initWithOperationType: tp ref: rf
                                source: src destination: dst files: fls 
                                      confirmation: conf usewindow: uwnd 
                                     controller: cntrl]);
}

- (id)initWithOperationType:(NSString *)tp
                        ref:(int)rf
                     source:(NSString *)src
                destination:(NSString *)dst
                      files:(NSArray *)fls
               confirmation:(BOOL)conf
                  usewindow:(BOOL)uwnd
                 controller:(id)cntrl
{
  self = [super init];

  if (self)
    {
      showwin = uwnd;
 
      ref = rf;
      controller = cntrl;
      control = [FileOpControl new];
      fm = [NSFileManager defaultManager];
      nc = [NSNotificationCenter defaultCenter];
      dnc = [NSDistributedNotificationCenter defaultCenter];
    
      ASSIGN (type, tp);
      ASSIGN (source, src);
      ASSIGN (destination, dst);
      files = [[NSMutableArray arrayWithArray:fls] retain];
      completedItems = [NSMutableArray new];
    
      dupfiles = [NSMutableArray new];
    
      if ([type isEqual: NSWorkspaceDuplicateOperation])
	{
	  unsigned i;

	  for (i = 0; i < [files count]; i++)
	    {
	      NSString *fname = [[files objectAtIndex: i] objectForKey: @"name"];
	      NSString *newname = [FileOpInfo nameForCopyOfName: fname inDirectory: destination];

	      [dupfiles addObject: newname];
	    }
	}
    
      operationDict = [NSMutableDictionary new];
      [operationDict setObject: type forKey: @"operation"];
      [operationDict setObject: [NSNumber numberWithInt: ref] forKey: @"ref"];
      [operationDict setObject: source forKey: @"source"];
      if (destination != nil)
	[operationDict setObject: destination forKey: @"destination"];
      [operationDict setObject: files forKey: @"files"];

      confirm = conf;
      executor = nil;
      opdone = NO;
    }
  
  return self;
}

static NSBundle *stringsBundle = nil;

+ (NSBundle *)stringsBundle
{
  return stringsBundle ? stringsBundle : [NSBundle mainBundle];
}

+ (void)setStringsBundle:(NSBundle *)bundle
{
  [bundle retain];
  [stringsBundle release];
  stringsBundle = bundle;
}

+ (NSString *)nameForCopyOfName:(NSString *)name inDirectory:(NSString *)dir
{
  return FSNNameForCopyOfName(name, dir, [self stringsBundle]);
}

/* Each sentence is one localizable string: the order of the words, and the
 * place of the paths in them, differs between languages, so nothing is
 * glued together from pieces. */
+ (NSString *)confirmationTitleForOperation:(NSString *)op
{
  if ([op isEqual: NSWorkspaceMoveOperation])
    return FOString(@"Move");
  if ([op isEqual: NSWorkspaceCopyOperation])
    return FOString(@"Copy");
  if ([op isEqual: NSWorkspaceLinkOperation])
    return FOString(@"Link");
  if ([op isEqual: NSWorkspaceRecycleOperation]
      || [op isEqual: @"WorkspaceRecycleOutOperation"]
      || [op isEqual: @"WorkspaceemptyTrashOperation"])
    return FOString(@"Recycler");
  if ([op isEqual: NSWorkspaceDestroyOperation])
    return FOString(@"Delete");
  if ([op isEqual: NSWorkspaceDuplicateOperation])
    return FOString(@"Duplicate");
  if ([op isEqual: FSNWorkspaceCreateAliasOperation])
    return FOString(@"Make Alias");
  return nil;
}

+ (NSArray *)eraseConfirmationForOperation:(NSString *)op names:(NSArray *)names
{
  if ([op isEqual: @"WorkspaceemptyTrashOperation"])
    {
      return [NSArray arrayWithObjects:
        FOString(@"Are you sure you want to permanently erase the items in the Trash?"),
        FOString(@"You can’t undo this action."),
        FOString(@"Empty Trash"), nil];
    }
  if ([op isEqual: NSWorkspaceDestroyOperation] == NO)
    {
      return nil;
    }
  if ([names count] == 1)
    {
      return [NSArray arrayWithObjects:
        [NSString stringWithFormat: FOString(@"Are you sure you want to delete “%@”?"),
                  [names objectAtIndex: 0]],
        FOString(@"This item will be deleted immediately. You can’t undo this action."),
        FOString(@"Delete"), nil];
    }
  return [NSArray arrayWithObjects:
    [NSString stringWithFormat: FOString(@"Are you sure you want to delete these %lu items?"),
              (unsigned long)[names count]],
    FOString(@"These items will be deleted immediately. You can’t undo this action."),
    FOString(@"Delete"), nil];
}

/* Merge first for folders: it is what keeps the most of both.  Replace
 * sits away from the default button, as it deletes what is there. */
+ (NSArray *)conflictChoicesForKind:(FileOpConflictKind)kind
{
  NSMutableArray *choices = [NSMutableArray array];

  if (kind == FileOpConflictFolders)
    {
      [choices addObject: [NSNumber numberWithInteger: FileOpConflictMerge]];
    }
  [choices addObject: [NSNumber numberWithInteger: FileOpConflictKeepBoth]];
  [choices addObject: [NSNumber numberWithInteger: FileOpConflictSkip]];
  [choices addObject: [NSNumber numberWithInteger: FileOpConflictReplace]];
  [choices addObject: [NSNumber numberWithInteger: FileOpConflictStop]];
  return choices;
}

+ (NSString *)titleForConflictChoice:(FileOpConflictChoice)choice
{
  switch (choice)
    {
    case FileOpConflictMerge:
      return FOString(@"Merge");
    case FileOpConflictKeepBoth:
      return FOString(@"Keep Both");
    case FileOpConflictSkip:
      return FOString(@"Skip");
    case FileOpConflictReplace:
      return FOString(@"Replace");
    case FileOpConflictStop:
      return FOString(@"Stop");
    }
  [NSException raise: NSInvalidArgumentException
              format: @"No conflict choice %ld", (long)choice];
  return nil;
}

+ (NSString *)conflictQuestionForOperation:(NSString *)op
                                      name:(NSString *)name
                                      kind:(FileOpConflictKind)kind
{
  BOOL moving = [op isEqual: NSWorkspaceMoveOperation]
    || [op isEqual: @"WorkspaceRecycleOutOperation"];

  if (kind == FileOpConflictFolders)
    {
      return [NSString stringWithFormat: moving
        ? FOString(@"A folder named “%@” already exists in this location. Do you want to merge it with the one you’re moving?")
        : FOString(@"A folder named “%@” already exists in this location. Do you want to merge it with the one you’re copying?"),
        name];
    }
  return [NSString stringWithFormat: moving
    ? FOString(@"An item named “%@” already exists in this location. Do you want to replace it with the one you’re moving?")
    : FOString(@"An item named “%@” already exists in this location. Do you want to replace it with the one you’re copying?"),
    name];
}

+ (NSString *)conflictExplanationForKind:(FileOpConflictKind)kind
{
  switch (kind)
    {
    case FileOpConflictFolders:
      return FOString(@"Merge keeps the items in the existing folder and adds the new ones. Replace deletes the existing folder and everything in it.");
    case FileOpConflictFolderAndItem:
      /* One of them is a folder: Replace may delete a whole folder. */
      return FOString(@"Keep Both keeps the existing item and gives the new one another name. Replace deletes the existing item and, if it is a folder, everything in it.");
    case FileOpConflictItems:
      break;
    }
  return FOString(@"Keep Both keeps the existing item and gives the new one another name.");
}

/* The localized sentence with its placeholders: the item count (%lu, only
 * when more than one item) and then the source and the destination, as the
 * operation uses them. Nil for an operation that does not ask. */
+ (NSString *)confirmationFormatForOperation:(NSString *)op
                                   itemCount:(NSUInteger)n
{
  BOOL one = (n == 1);

  if ([op isEqual: NSWorkspaceMoveOperation])
    return one ? FOString(@"Move one item from: %@\nto: %@?")
               : FOString(@"Move %lu items from: %@\nto: %@?");
  if ([op isEqual: NSWorkspaceCopyOperation])
    return one ? FOString(@"Copy one item from: %@\nto: %@?")
               : FOString(@"Copy %lu items from: %@\nto: %@?");
  if ([op isEqual: NSWorkspaceLinkOperation])
    return one ? FOString(@"Link one item from: %@\nto: %@?")
               : FOString(@"Link %lu items from: %@\nto: %@?");
  if ([op isEqual: NSWorkspaceRecycleOperation])
    return one ? FOString(@"Move one item from: %@\nto the Recycler?")
               : FOString(@"Move %lu items from: %@\nto the Recycler?");
  if ([op isEqual: @"WorkspaceRecycleOutOperation"])
    return one ? FOString(@"Move one item from the Recycler\nto: %@?")
               : FOString(@"Move %lu items from the Recycler\nto: %@?");
  if ([op isEqual: NSWorkspaceDuplicateOperation])
    return FOString(@"Duplicate the selected objects?");
  if ([op isEqual: FSNWorkspaceCreateAliasOperation])
    return FOString(@"Create aliases of the selected objects?");
  return nil;
}

+ (NSString *)confirmationMessageForOperation:(NSString *)op
                                    itemCount:(NSUInteger)n
                                       source:(NSString *)src
                                  destination:(NSString *)dst
{
  NSString *fmt = [self confirmationFormatForOperation: op itemCount: n];
  BOOL one = (n == 1);
  unsigned long count = (unsigned long)n;

  if ([op isEqual: NSWorkspaceMoveOperation]
      || [op isEqual: NSWorkspaceCopyOperation]
      || [op isEqual: NSWorkspaceLinkOperation])
    return one ? [NSString stringWithFormat: fmt, src, dst]
               : [NSString stringWithFormat: fmt, count, src, dst];
  if ([op isEqual: NSWorkspaceRecycleOperation])
    return one ? [NSString stringWithFormat: fmt, src]
               : [NSString stringWithFormat: fmt, count, src];
  if ([op isEqual: @"WorkspaceRecycleOutOperation"])
    return one ? [NSString stringWithFormat: fmt, dst]
               : [NSString stringWithFormat: fmt, count, dst];
  return fmt;
}

- (void)startOperation
{
  NSMutableArray *names = [NSMutableArray array];
  NSArray *erase;
  NSUInteger i;

  for (i = 0; i < [files count]; i++)
    {
      [names addObject: [[files objectAtIndex: i] objectForKey: @"name"]];
    }
  erase = [FileOpInfo eraseConfirmationForOperation: type names: names];
  if (confirm && erase != nil)
    {
      /* The default button says what it does; the message is no format. */
      if (NSRunAlertPanel([erase objectAtIndex: 0], @"%@",
                          [erase objectAtIndex: 2], FOString(@"Cancel"), nil,
                          [erase objectAtIndex: 1]) != NSAlertDefaultReturn)
        {
          [self endOperation];
          return;
        }
    }
  else if (confirm)
    {    
      NSString *title = [FileOpInfo confirmationTitleForOperation: type];
      NSString *msg = [FileOpInfo confirmationMessageForOperation: type
                                                        itemCount: [files count]
                                                           source: source
                                                      destination: destination];

      if (NSRunAlertPanel(title, @"%@", 
                          NSLocalizedString(@"OK", @""), 
                          NSLocalizedString(@"Cancel", @""), 
                          nil, msg) != NSAlertDefaultReturn) {
        [self endOperation];
        return;
      }
    }
  switch ([self askForAuthorization])
    {
    case FileOpAuthorizationNotNeeded:
      [self detachOperationThread];
      break;
    case FileOpAuthorizationGranted:
      [self launchPrivilegedExecutor];
      break;
    case FileOpAuthorizationRefused:
      [self endOperation];
      break;
    }
}

- (NSString *)pathNeedingAuthorization
{
  NSString *addedTo = nil;
  NSString *removedFrom = nil;
  BOOL removesTrees = NO;
  NSUInteger i;

  if ([type isEqual: NSWorkspaceMoveOperation]
      || [type isEqual: @"WorkspaceRecycleOutOperation"])
    {
      addedTo = destination;
      removedFrom = source;
      /* From one volume to another the items are copied, and then every
       * file in them is removed. */
      removesTrees = pathsAreOnSameVolume(source, destination) == NO;
    }
  else if ([type isEqual: NSWorkspaceRecycleOperation])
    {
      addedTo = destination;
      removedFrom = source;
    }
  else if ([type isEqual: NSWorkspaceDestroyOperation]
           || [type isEqual: @"WorkspaceemptyTrashOperation"])
    {
      removedFrom = source;
      removesTrees = YES;
    }
  else if ([type isEqual: @"WorkspaceRenameOperation"])
    {
      /* Source and destination are the item's old and new paths. */
      if (FSNUserCanRemoveItem(source) == NO)
        {
          return source;
        }
      addedTo = [destination stringByDeletingLastPathComponent];
    }
  else
    {
      /* Copy, link, alias, duplicate, new folder and new file only add. */
      addedTo = destination;
    }

  if (addedTo != nil && FSNUserCanChangeDirectory(addedTo) == NO)
    {
      return addedTo;
    }
  for (i = 0; removedFrom != nil && i < [files count]; i++)
    {
      NSString *name = [[files objectAtIndex: i] objectForKey: @"name"];
      NSString *path = [removedFrom stringByAppendingPathComponent: name];

      if (removesTrees ? FSNUserCanRemoveTree(path, AuthorizationScanLimit) == NO
                       : FSNUserCanRemoveItem(path) == NO)
        {
          return path;
        }
    }
  return nil;
}

/* Asks to go on as an administrator where the user may not do the
 * operation: YES once they want to. Where nobody may (a read-only volume)
 * or nobody can ask (no sudo), the operation runs as the user and tells
 * item by item what failed. */
- (FileOpAuthorization)askForAuthorization
{
  NSString *path = [self pathNeedingAuthorization];
  NSString *name;

  /* With no way to become the administrator the user's own attempt is
   * all there is, and it reports what it cannot do item by item. */
  if (path == nil || FSNAdministratorCanChangePath(path) == NO)
    {
      return FileOpAuthorizationNotNeeded;
    }
  name = [path isEqual: path_separator()] ? path : [path lastPathComponent];
  if (NSRunAlertPanel([NSString stringWithFormat:
                                  FOString(@"You don’t have permission to change “%@”."),
                                name],
                      @"%@", FOString(@"Authenticate"), FOString(@"Cancel"), nil,
                      FOString(@"To go on, authenticate as an administrator."))
      == NSAlertDefaultReturn)
    {
      return FileOpAuthorizationGranted;
    }
  return FileOpAuthorizationRefused;
}

/* Runs the operation as root: Workspace again, through sudo. */
- (void)launchPrivilegedExecutor
{
  NSMutableDictionary *env = [[[[NSProcessInfo processInfo] environment] mutableCopy]
                               autorelease];
  NSString *executable = [[NSBundle mainBundle] executablePath];

  /* The same password dialog as the Locked checkbox of Get Info. */
  [env setObject: @"/System/Library/Tools/SudoAskPass" forKey: @"SUDO_ASKPASS"];
  [env setObject: @"Workspace" forKey: @"ASKPASS_REQUESTER"];
  privilegedExecutor = [[GWPrivilegedExecutor alloc] initWithOwner: self control: control];
  if (executable == nil
      || [privilegedExecutor launchCommand: [GWPrivilegedExecutor commandForHelperExecutable: executable]
                               environment: env
                                 operation: [NSArchiver archivedDataWithRootObject: operationDict]]
           == NO)
    {
      DESTROY (privilegedExecutor);
      NSRunAlertPanel(FOString(@"The operation can’t be completed."), @"%@",
                      FOString(@"OK"), nil, nil,
                      FOString(@"The administrator password can’t be asked for."));
      [self endOperation];
    }
}

- (void)privilegedExecutor:(GWPrivilegedExecutor *)ex
    didEndUnexpectedlyWhenAuthorized:(BOOL)authorized
                               errorText:(NSString *)errorText
{
  /* Kept until the end of this method: the operation may go with it. */
  [[self retain] autorelease];
  DESTROY (privilegedExecutor);
  if (authorized == NO)
    {
      /* No password, or the wrong one three times: sudo has said so in
       * its dialog, there is nothing more to tell. */
      [self endOperation];
      return;
    }
  NSRunAlertPanel(FOString(@"The operation can’t be completed."), @"%@",
                  FOString(@"OK"), nil, nil,
                  [errorText length] > 0
                    ? errorText
                    : FOString(@"The operation as administrator ended unexpectedly."));
  [self cleanUpExecutor];
  /* Only an operation that announced its change ends it. */
  if (notifNames != nil)
    {
      [self sendDidChangeNotification];
    }
  [self endOperation];
}

+ (void)executorDidFinishWithConnection:(NSConnection *)conn
{
  [conn invalidate];
  RELEASE (conn);
}

-(void)detachOperationThread
{
  NSPort *port[2];
  NSArray *ports;
  NSArray *args;

  port[0] = (NSPort *)[NSPort port];
  port[1] = (NSPort *)[NSPort port];
  
  ports = [NSArray arrayWithObjects: port[1], port[0], nil];

  execconn = [[NSConnection alloc] initWithReceivePort: port[0]
                                              sendPort: port[1]];
  [execconn setRootObject: self];
  [execconn setDelegate: self];
  
  [nc addObserver: self
         selector: @selector(connectionDidDie:)
             name: NSConnectionDidDieNotification
           object: execconn];  

  /* The executor's thread picks up references to this connection. Were
   * the last of them dropped there, the connection would deallocate on
   * that thread and withdraw from this thread's run loop while this thread
   * polls it, and the run loop fails on its changed watcher list. So this
   * thread keeps a reference the executor's thread never owns (hence the
   * non-retained value) and invalidates and drops it itself once the
   * executor is done. */
  args = [NSArray arrayWithObjects: ports,
                  [NSValue valueWithNonretainedObject: RETAIN (execconn)],
                  [NSThread currentThread], control, nil];

  NS_DURING
    {
      /* A thread of its own, not libdispatch: the executor runs its
       * connection's run loop for as long as the operation takes, and
       * GNUstep's libdispatch is not dependable on every system. */
      [NSThread detachNewThreadSelector: @selector(runWithArguments:)
                               toTarget: [FileOpExecutor class]
                             withObject: args];
    }
  NS_HANDLER
    {
      NSRunAlertPanel(nil, 
                      NSLocalizedString(@"A fatal error occurred while dispatching the task!", @""),
                      NSLocalizedString(@"Continue", @""), 
                      nil, 
                      nil);
      [self endOperation];
    }
  NS_ENDHANDLER
}

+ (NSString *)sentenceForError:(NSString *)error
{
  NSMutableString *s = [NSMutableString stringWithString:
    [error stringByTrimmingCharactersInSet:
             [NSCharacterSet whitespaceAndNewlineCharacterSet]]];

  while ([s hasSuffix: @"!"])
    {
      [s deleteCharactersInRange: NSMakeRange([s length] - 1, 1)];
    }
  if ([s length] == 0)
    {
      return s;
    }
  [s replaceCharactersInRange: NSMakeRange(0, 1)
                   withString: [[s substringToIndex: 1] uppercaseString]];
  if ([s hasSuffix: @"."] == NO)
    {
      [s appendString: @"."];
    }
  return s;
}

- (FileOpErrorAnswer)askToSkipItem:(NSString *)name afterError:(NSString *)error
{
  NSString *title = [NSString stringWithFormat:
    FOString(@"The operation can’t be completed because of a problem with “%@”."), name];

  NSInteger result = NSRunAlertPanel(title, @"%@",
                                     FOString(@"Skip"), FOString(@"Skip All"), FOString(@"Stop"),
                                     [FileOpInfo sentenceForError: error]);

  if (result == NSAlertDefaultReturn)
    {
      return FileOpErrorAnswerSkip;
    }
  if (result == NSAlertAlternateReturn)
    {
      return FileOpErrorAnswerSkipAll;
    }
  return FileOpErrorAnswerStop;
}

- (NSInteger)answerForConflictWithItem:(NSString *)name kind:(FileOpConflictKind)kind
{
  NSArray *choices = [FileOpInfo conflictChoicesForKind: kind];
  NSMutableArray *titles = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [choices count]; i++)
    {
      [titles addObject: [FileOpInfo titleForConflictChoice:
                                       [[choices objectAtIndex: i] integerValue]]];
    }
  return [GWConflictPanel runWithQuestion:
                            [FileOpInfo conflictQuestionForOperation: type
                                                                name: name
                                                                kind: kind]
                              explanation: [FileOpInfo conflictExplanationForKind: kind]
                                  choices: choices
                                   titles: titles
                          applyToAllTitle: FOString(@"Apply to All")
                               stopChoice: FileOpConflictStop
                                  allFlag: FileOpConflictApplyToAll];
}

- (NSInteger)showErrorAlertWithMessage:(NSString *)message
{
  /* The message carries paths, which may hold a "%": never a format. */
  return NSRunAlertPanel(FOString(@"The operation can’t be completed."), @"%@",
                         FOString(@"OK"), nil, nil, message);
}

- (void)stop
{
  /* The flush in progress cannot be cut short, and the sources of a move
   * may only go after it; the user need not watch that. */
  if (showsStatus)
    {
      [self hideProgress];
    }
  [control setStopped: YES];
}

- (void)progressRowDidRequestStop:(GWProgressRow *)sender
{
  [row setStopEnabled: NO];
  [self stop];
  [self setStatusText: NSLocalizedString(@"Stopping...", @"")];
}

- (FileOpControl *)control
{
  return control;
}

- (void)cacheProcessedFiles:(NSData *)data
{
  ASSIGN(cachedProcessedFilesData, data);
}

- (void)cacheCompletedItems:(NSData *)data
{
  [completedItems addObjectsFromArray: [NSUnarchiver unarchiveObjectWithData: data]];
}

- (NSArray *)completedItems
{
  return completedItems;
}

- (void)setUndoRole:(NSString *)role
{
  ASSIGN (undoRole, role);
}

/* The icon of what the operation works on: the item itself, or the
 * stack of documents standing for several. */
- (NSImage *)progressIcon
{
  FSNodeRep *rep = [FSNodeRep sharedInstance];
  NSString *name;

  if ([type isEqual: @"WorkspaceemptyTrashOperation"])
    {
      return [rep trashIconOfSize: (int)METRICS_PROGRESS_ICON_SIDE];
    }
  if ([files count] != 1)
    {
      return [rep multipleSelectionIconOfSize: (int)METRICS_PROGRESS_ICON_SIDE];
    }
  name = [[files objectAtIndex: 0] objectForKey: @"name"];
  return [rep iconOfSize: (int)METRICS_PROGRESS_ICON_SIDE
                 forNode: [FSNode nodeWithPath: [source stringByAppendingPathComponent: name]]];
}

/* The name the title gives the item while there is just one. */
- (NSString *)singleItemName
{
  if ([files count] != 1 || itemTotal > 1.0)
    {
      return nil;
    }
  return [[files objectAtIndex: 0] objectForKey: @"name"];
}

- (void)showProgress
{
  if (showwin == NO || row != nil)
    {
      return;
    }
  row = [[GWProgressPanel sharedPanel] addRowWithDelegate: self];
  [row setIcon: [self progressIcon]];
  [row setTitle: [FileOpInfo progressTitleForOperation: type
                                             itemsDone: 0
                                            itemsTotal: 0
                                              itemName: nil
                                           destination: destination]];
}

/* What the bar measures: the bytes and the items together where there are
 * bytes, the items alone otherwise. */
- (double)progressWeightOfItems:(double)items bytes:(double)bytes
{
  return measuresBytes ? bytes + items * ENTRY_PROGRESS_BYTES : items;
}

- (void)setProgressItems:(double)items bytes:(double)bytes
{
  itemTotal = items;
  byteTotal = bytes;
  measuresBytes = (bytes > 0.0);
  DESTROY (estimate);
  estimate = [[GWProgressEstimate alloc] initWithTotal: [self progressWeightOfItems: items
                                                                              bytes: bytes]
                                             startTime: [NSDate timeIntervalSinceReferenceDate]];
  [row setMaxValue: [estimate total]];
  [self setProgressItemsDone: 0.0 bytesDone: 0.0];
}

- (void)setProgressItemsDone:(double)items bytesDone:(double)bytes
{
  NSUInteger total = (NSUInteger)itemTotal;
  /* The executor counts an item as it begins with it, so the count names
   * the item being worked on: "1 of 3" while the first one is copied. */
  NSUInteger current = MAX (MIN ((NSUInteger)items, total), 1);

  [estimate setDone: [self progressWeightOfItems: items bytes: bytes]
             atTime: [NSDate timeIntervalSinceReferenceDate]];
  [row setDoubleValue: [estimate done]];
  bytesDone = bytes;
  [row setTitle: [FileOpInfo progressTitleForOperation: type
                                             itemsDone: current
                                            itemsTotal: total
                                              itemName: [self singleItemName]
                                           destination: destination]];
  if (showsStatus)
    {
      return;
    }
  [row setStatus: [self progressStatus]];
}

/* "1.2 GB of 4.5 GB - About 30 seconds", or just the time where the
 * operation is not measured in bytes. */
- (NSString *)progressStatus
{
  if (measuresBytes)
    {
      return [GWProgressEstimate descriptionOfBytes: bytesDone
                                            ofTotal: byteTotal
                                   secondsRemaining: [estimate secondsRemaining]];
    }
  return [GWProgressEstimate descriptionOfSecondsRemaining: [estimate secondsRemaining]];
}

- (void)setStatusText:(NSString *)text
{
  showsStatus = (text != nil);
  [row setStatus: showsStatus ? text : [self progressStatus]];
}

- (void)hideProgress
{
  if (row != nil)
    {
      [[GWProgressPanel sharedPanel] removeRow: row];
      row = nil;
    }
}

- (void)cleanUpExecutor
{
  if (executor)
    {
      [nc removeObserver: self
                    name: NSConnectionDidDieNotification 
                  object: execconn];
      [execconn setRootObject:nil];
      DESTROY (executor);
      DESTROY (execconn);
    }
  [privilegedExecutor close];
  DESTROY (privilegedExecutor);
}

/* Notes where what went to the Trash came from, for Put Back. */
- (void)recordTrashOrigins
{
  NSMutableDictionary *origins = [NSMutableDictionary dictionary];
  NSDictionary *item;

  for (item in completedItems)
    {
      NSString *from = [item objectForKey: GWFileUndoFromKey];
      NSString *to = [item objectForKey: GWFileUndoToKey];

      if (from != nil && to != nil)
        {
          [origins setObject: from forKey: to];
        }
    }
  if ([origins count] > 0)
    {
      [GWTrashOrigins recordOrigins: origins];
    }
}

- (void)endOperation
{
  /* The executor's error handlers end an operation early, before its run
   * has reported what it did, and the run ends it again afterwards: the
   * history gets the first end that has something to undo, once. */
  if (undoReported == NO && [completedItems count] > 0)
    {
      undoReported = YES;
      [[GWFileUndoStack sharedStack] fileOperation: type
                                didFinishWithItems: completedItems
                                              role: undoRole];
      if ([type isEqual: NSWorkspaceRecycleOperation])
        {
          [self recordTrashOrigins];
        }
    }

  /* After Stop the executor ends the operation for every path its run
   * still passes and again when the run is over: the row goes, and the
   * controller hears of the end, once. */
  if (operationEnded)
    {
      return;
    }
  operationEnded = YES;
  [self hideProgress];
  [controller endOfFileOperation: self];
  [execconn setRootObject:nil];
}

- (void)sendWillChangeNotification
{
  CREATE_AUTORELEASE_POOL(arp);
  NSMutableDictionary *dict = [NSMutableDictionary dictionary];	
  NSUInteger i;

  notifNames = [NSMutableArray new];

  for (i = 0; i < [files count]; i++)
    {
      NSDictionary *fdict = [files objectAtIndex: i];
      NSString *name = [fdict objectForKey: @"name"];
      [notifNames addObject: name];
    }

  [dict setObject: type forKey: @"operation"];	
  [dict setObject: source forKey: @"source"];	
  if (destination != nil)
    [dict setObject: destination forKey: @"destination"];	
  [dict setObject: notifNames forKey: @"files"];	

  [nc postNotificationName: @"GWFileSystemWillChangeNotification" object: dict];

  [dnc postNotificationName: @"GWFileSystemWillChangeNotification" object: nil userInfo: dict];
  RELEASE (arp);
}

- (void)sendDidChangeNotification
{
  CREATE_AUTORELEASE_POOL(arp);
  NSMutableDictionary *notifObj = [NSMutableDictionary dictionary];		

  [notifObj setObject: type forKey: @"operation"];	
  [notifObj setObject: source forKey: @"source"];	
  if (destination != nil)
    [notifObj setObject: destination forKey: @"destination"];	
  
  if (cachedProcessedFilesData) {
    NSDictionary *processed = [NSUnarchiver unarchiveObjectWithData:
                                              cachedProcessedFilesData];

    [notifObj setObject: [processed objectForKey: @"files"] forKey: @"files"];
    [notifObj setObject: [processed objectForKey: @"origfiles"] forKey: @"origfiles"];
  } else {
    [notifObj setObject: notifNames forKey: @"files"];
    [notifObj setObject: notifNames forKey: @"origfiles"];	
  }
  
  opdone = YES;			

  [nc postNotificationName: @"GWFileSystemDidChangeNotification" object: notifObj];

  [dnc postNotificationName: @"GWFileSystemDidChangeNotification" object: nil userInfo: notifObj];  
  RELEASE (arp);
}

- (void)registerExecutor:(id)anObject
{
  NSData *opinfo = [NSArchiver archivedDataWithRootObject: operationDict];

  if ([anObject isProxy])
    {
      [anObject setProtocolForProxy: @protocol(FileOpExecutorProtocol)];
    }
  executor = (id <FileOpExecutorProtocol>)[anObject retain];
  
  [executor setOperation: opinfo];

  [self showProgress];
  [self sendWillChangeNotification]; 
  
  [control setStopped: NO];
  [executor calculateNumFiles];
}

- (BOOL)connection:(NSConnection*)ancestor 
shouldMakeNewConnection:(NSConnection*)newConn
{
  if (ancestor == execconn)
    {
      [newConn setDelegate: self];
      [nc addObserver: self 
	  selector: @selector(connectionDidDie:)
	  name: NSConnectionDidDieNotification 
	  object: newConn];
      return YES;
    }
  
  return NO;
}

- (void)connectionDidDie:(NSNotification *)notification
{
  [nc removeObserver: self
	              name: NSConnectionDidDieNotification 
              object: [notification object]];

  if (opdone == NO)
    {
      NSRunAlertPanel(nil,
		      NSLocalizedString(@"executor connection died!", @""),
		      NSLocalizedString(@"Continue", @""),
		      nil,
		      nil);
      [self sendDidChangeNotification];
      [self endOperation];
    }
}

- (NSString *)type
{
  return type;
}

- (NSString *)source
{
  return source;
}

- (NSString *)destination
{
  return destination;
}

- (NSArray *)files
{
  return files;
}

- (NSArray *)dupfiles
{
  return dupfiles;
}

- (int)ref
{
  return ref;
}

/* The three sentences of each operation's progress title: while the
 * items are counted, for a single item, and for several. */
static void
progressTitleFormats(NSString *op, NSString **preparing, NSString **single, NSString **counted)
{
  if ([op isEqual: NSWorkspaceMoveOperation] || [op isEqual: @"WorkspaceRecycleOutOperation"])
    {
      *preparing = FOString(@"Preparing to move...");
      *single = FOString(@"Moving “%@” to “%@”");
      *counted = FOString(@"Moving %lu of %lu items to “%@”");
    }
  else if ([op isEqual: NSWorkspaceRecycleOperation])
    {
      *preparing = FOString(@"Preparing to move to the Trash...");
      *single = FOString(@"Moving “%@” to the Trash");
      *counted = FOString(@"Moving %lu of %lu items to the Trash");
    }
  else if ([op isEqual: NSWorkspaceDuplicateOperation])
    {
      *preparing = FOString(@"Preparing to duplicate...");
      *single = FOString(@"Duplicating “%@”");
      *counted = FOString(@"Duplicating %lu of %lu items");
    }
  else if ([op isEqual: NSWorkspaceLinkOperation])
    {
      *preparing = FOString(@"Preparing to link...");
      *single = FOString(@"Linking “%@” into “%@”");
      *counted = FOString(@"Linking %lu of %lu items into “%@”");
    }
  else if ([op isEqual: FSNWorkspaceCreateAliasOperation])
    {
      *preparing = FOString(@"Preparing to make aliases...");
      *single = FOString(@"Making an alias of “%@”");
      *counted = FOString(@"Making aliases of %lu of %lu items");
    }
  else if ([op isEqual: NSWorkspaceDestroyOperation])
    {
      *preparing = FOString(@"Preparing to delete...");
      *single = FOString(@"Deleting “%@”");
      *counted = FOString(@"Deleting %lu of %lu items");
    }
  else if ([op isEqual: @"WorkspaceemptyTrashOperation"])
    {
      *preparing = FOString(@"Preparing to empty the Trash...");
      *single = FOString(@"Emptying the Trash");
      *counted = FOString(@"Emptying the Trash: %lu of %lu items");
    }
  else
    {
      *preparing = FOString(@"Preparing to copy...");
      *single = FOString(@"Copying “%@” to “%@”");
      *counted = FOString(@"Copying %lu of %lu items to “%@”");
    }
}

+ (NSString *)progressTitleForOperation:(NSString *)op
                              itemsDone:(NSUInteger)done
                             itemsTotal:(NSUInteger)total
                               itemName:(NSString *)name
                            destination:(NSString *)dst
{
  NSString *preparing;
  NSString *single;
  NSString *counted;
  NSString *dstName = [dst lastPathComponent];

  progressTitleFormats(op, &preparing, &single, &counted);
  if (total == 0)
    {
      return preparing;
    }
  /* A sentence without a destination ignores the argument given for it. */
  if (name != nil)
    {
      return [NSString stringWithFormat: single, name, dstName];
    }
  return [NSString stringWithFormat: counted, (unsigned long)done, (unsigned long)total, dstName];
}

@end


@implementation FileOpExecutor

+ (void)runWithArguments:(NSArray *)args
{
  CREATE_AUTORELEASE_POOL(pool);
  NSConnection *conn = [[args objectAtIndex: 1] nonretainedObjectValue];

  [self setPorts: [args objectAtIndex: 0] control: [args objectAtIndex: 3]];
  [FileOpInfo performSelector: @selector(executorDidFinishWithConnection:)
                     onThread: [args objectAtIndex: 2]
                   withObject: conn
                waitUntilDone: NO];
  RELEASE (pool);
}

+ (void)setPorts:(NSArray *)thePorts control:(FileOpControl *)theControl
{
  CREATE_AUTORELEASE_POOL(pool);
  NSPort *port[2];
  NSConnection *conn;
  FileOpExecutor *executor;

  port[0] = [thePorts objectAtIndex: 0];             
  port[1] = [thePorts objectAtIndex: 1];             

  conn = [NSConnection connectionWithReceivePort: (NSPort *)port[0]
                                        sendPort: (NSPort *)port[1]];
  
  executor = [[self alloc] initWithFileOp: nil control: theControl];
  [executor setFileop: thePorts];
  [(id)[conn rootProxy] registerExecutor: executor];
  RELEASE (executor);
  
  RELEASE (pool);
}

- (void)dealloc
{
  RELEASE (operation);
  RELEASE (source);
  RELEASE (destination);
  RELEASE (files);
  RELEASE (procfiles);
  RELEASE (procorigfiles);
  RELEASE (doneitems);
  RELEASE (metaCopier);
  RELEASE (copyManager);
  RELEASE (target);
  RELEASE (deferredMove);
  RELEASE (unflushedItems);
  RELEASE (control);
  RELEASE (replacedPath);
  RELEASE (replacedSidecarPath);
  RELEASE (mergedSources);
  [super dealloc];
}

- (id)init
{
  return [self initWithFileOp: nil control: nil];
}

- (id)initWithFileOp:(id <FileOpInfoProtocol>)op control:(FileOpControl *)theControl
{
  self = [super init];
  if (self != nil)
    {
      fm = [NSFileManager defaultManager];
      metaCopier = [GWMetadataCopier new];
      fileOp = op;
      ASSIGN (control, theControl);
      rememberedConflictChoices[FileOpConflictItems] = -1;
      rememberedConflictChoices[FileOpConflictFolders] = -1;
      rememberedConflictChoices[FileOpConflictFolderAndItem] = -1;
      mergedSources = [NSMutableArray new];
    }
  return self;
}

- (void)setFileop:(NSArray *)thePorts
{
  NSPort *port[2];
  NSConnection *conn;
  id anObject;
  
  port[0] = [thePorts objectAtIndex: 0];             
  port[1] = [thePorts objectAtIndex: 1];             

  conn = [NSConnection connectionWithReceivePort: (NSPort *)port[0]
                                        sendPort: (NSPort *)port[1]];

  anObject = (id)[conn rootProxy];
  [anObject setProtocolForProxy: @protocol(FileOpInfoProtocol)];
  fileOp = (id <FileOpInfoProtocol>)anObject;
}

- (BOOL)setOperation:(NSData *)opinfo
{
  NSDictionary *opDict = [NSUnarchiver unarchiveObjectWithData: opinfo];
  id dictEntry;

  dictEntry = [opDict objectForKey: @"operation"];
  if (dictEntry) {
    ASSIGN (operation, dictEntry);   
  } 

  dictEntry = [opDict objectForKey: @"source"];
  if (dictEntry) {
    ASSIGN (source, dictEntry);
  }  

  dictEntry = [opDict objectForKey: @"destination"];
  if (dictEntry) {
    ASSIGN (destination, dictEntry);
  }  

  files = [NSMutableArray new];
  dictEntry = [opDict objectForKey: @"files"];
  if (dictEntry) {
    [files addObjectsFromArray: dictEntry];
  }		
  
  procfiles = [NSMutableArray new];
  procorigfiles = [NSMutableArray new];
  doneitems = [NSMutableArray new];

  if (destination != nil
      && ([operation isEqual: NSWorkspaceMoveOperation]
          || [operation isEqual: NSWorkspaceCopyOperation]
          || [operation isEqual: NSWorkspaceDuplicateOperation]
          || [operation isEqual: @"WorkspaceRecycleOutOperation"]))
    {
      ASSIGN (target, [[GWDestinationClassifier sharedClassifier]
                        destinationForDirectory: destination]);
      copyManager = [GWFileManager new];
      [copyManager setDestination: target];
      [copyManager setObserver: self];
      [metaCopier setFileManager: copyManager];
      unflushedItems = [NSMutableArray new];
      /* Where data is written, on a USB stick or a share above all, what
       * the user waits for is the data arriving, so the progress counts
       * bytes as well as items. */
      byteProgress = [target usesWriteWindows] || [self writesData];
      if ([target needsFinalFlush]
          && ([operation isEqual: NSWorkspaceMoveOperation]
              || [operation isEqual: @"WorkspaceRecycleOutOperation"]))
        {
          deferredMove = [GWDeferredMove new];
          [copyManager setJournal: deferredMove];
        }
    }

  return YES;
}

/* Whether the operation writes the data of its items anew: a copy does,
 * a move does only from one filesystem to another (within one it renames). */
- (BOOL)writesData
{
  NSNumber *from;
  NSNumber *to;

  if ([operation isEqual: NSWorkspaceCopyOperation]
      || [operation isEqual: NSWorkspaceDuplicateOperation])
    {
      return YES;
    }
  from = [[fm attributesOfFileSystemForPath: source error: NULL] objectForKey: NSFileSystemNumber];
  to = [[fm attributesOfFileSystemForPath: destination error: NULL] objectForKey: NSFileSystemNumber];
  return from != nil && to != nil && [from isEqual: to] == NO;
}

- (oneway void)calculateNumFiles
{
  NSUInteger i;
  double fnum = 0.0;
  double bytes = 0.0;

  for (i = 0; i < [files count]; i++)
    {
      CREATE_AUTORELEASE_POOL (arp);
      NSDictionary *dict = [files objectAtIndex: i];
      NSString *name = [dict objectForKey: @"name"]; 
      NSString *path = [source stringByAppendingPathComponent: name];       
      BOOL isDir = NO;
      
      [fm fileExistsAtPath: path isDirectory: &isDir];
      
      if (isDir)
        {
          NSDirectoryEnumerator *enumerator = [fm enumeratorAtPath: path];
          
          while (1)
            {
              CREATE_AUTORELEASE_POOL (arp2);
              NSString *dirEntry = [enumerator nextObject];
              
              if (dirEntry)
                {
                  if ([control isStopped])
                    {
                      RELEASE (arp2);
                      break;
                    }
                  fnum++;
                  if (byteProgress
                      && [[[enumerator fileAttributes] fileType]
                           isEqual: NSFileTypeRegular])
                    {
                      bytes += [[enumerator fileAttributes] fileSize];
                    }
                }
              else
                {
                  RELEASE (arp2);
                  break;
                }
              RELEASE (arp2);
            }
        }
      else
        {
          fnum++;
          if (byteProgress)
            {
              bytes += [[fm fileAttributesAtPath: path traverseLink: NO]
                         fileSize];
            }
        }
      
      if ([control isStopped])
        {
          RELEASE (arp);
          break;
        }
      RELEASE (arp);
    }

  if ([control isStopped])
    {
      [fileOp endOperation];
      [fileOp cleanUpExecutor];
      return;
    }

  fcount = 0.0;
  progressDone = 0.0;
  [fileOp setProgressItems: fnum bytes: byteProgress ? bytes : 0.0];
  [self performOperation];
}

/* The executor of each operation. */
- (oneway void)performOperation
{
  static NSDictionary *executors = nil;
  NSString *executor;

  if (executors == nil)
    {
      executors = [[NSDictionary alloc] initWithObjectsAndKeys:
        @"doMove", NSWorkspaceMoveOperation,
        @"doMove", @"WorkspaceRecycleOutOperation",
        @"doCopy", NSWorkspaceCopyOperation,
        @"doLink", NSWorkspaceLinkOperation,
        @"doAlias", FSNWorkspaceCreateAliasOperation,
        @"doRemove", NSWorkspaceDestroyOperation,
        @"doRemove", @"WorkspaceemptyTrashOperation",
        @"doDuplicate", NSWorkspaceDuplicateOperation,
        @"doTrash", NSWorkspaceRecycleOperation,
        @"doRename", @"WorkspaceRenameOperation",
        @"doNewFolder", @"WorkspaceCreateDirOperation",
        @"doNewFile", @"WorkspaceCreateFileOperation",
        nil];
    }
  executor = [executors objectForKey: operation];
  if (executor != nil)
    {
      [self performSelector: NSSelectorFromString(executor)];
    }
}

- (void)beginItem
{
  skippedBeforeItem = skippedErrors;
}

/* The names made, each with the name it came from: an item that failed
 * is in neither list, so the pairs stay right after a failure. */
- (NSData *)processedFiles
{
  return [NSArchiver archivedDataWithRootObject:
                       [NSDictionary dictionaryWithObjectsAndKeys:
                                       procfiles, @"files",
                                       procorigfiles, @"origfiles",
                                       nil]];
}

- (void)noteProcessed:(NSString *)name original:(NSString *)orig
{
  /* A merged folder is one item to the views, however many of its items
   * went into the folder there. */
  if ([procfiles containsObject: name])
    {
      return;
    }
  [procfiles addObject: name];
  [procorigfiles addObject: orig];
}

- (NSData *)completedItemsData
{
  return [NSArchiver archivedDataWithRootObject: doneitems];
}

/* Where each item went is what undo needs; the processed names alone do
 * not say it once the Trash or Duplicate picked another name. */
- (void)noteDone:(NSString *)name from:(NSString *)src to:(NSString *)dst
{
  NSMutableDictionary *item = [NSMutableDictionary dictionaryWithCapacity: 2];

  if (src != nil)
    [item setObject: src forKey: GWFileUndoFromKey];
  [item setObject: dst forKey: GWFileUndoToKey];
  [self noteProcessed: name original: (src ? [src lastPathComponent] : name)];
  [doneitems addObject: item];
}

- (void)reportProgress
{
  [fileOp cacheProcessedFiles: [self processedFiles]];
  [fileOp cacheCompletedItems: [self completedItemsData]];
  [fileOp sendDidChangeNotification];
}

/* Tells the progress row how far the operation got: at most every
 * PROGRESS_INTERVAL, since each report waits for the main thread. */
- (void)reportProgressNow:(BOOL)now
{
  NSTimeInterval t = [NSDate timeIntervalSinceReferenceDate];

  if (now == NO && t - progressReported < PROGRESS_INTERVAL)
    {
      return;
    }
  progressReported = t;
  [fileOp setProgressItemsDone: fcount bytesDone: progressDone];
}

/* End of a run over many files. */
- (void)finishBatch
{
  if ([self hasDeviceWork])
    {
      /* Stopped: the row goes now, the data still has to reach the
       * device before any source of a move may go. */
      if ([control isStopped])
        {
          [fileOp hideProgress];
        }
      [self completeDeviceWork];
    }
  /* Only now: the sources of a move to a device go after its flush. */
  [self removeMergedSources];
  [self reportProgressNow: YES];
  [self reportProgress];
  if (([files count] == 0) || [control isStopped])
    {
      [fileOp endOperation];
    }
  [fileOp cleanUpExecutor];
}

- (void)finishSingle
{
  [self reportProgress];
  [fileOp endOperation];
  [fileOp cleanUpExecutor];
}

/* Runs step on each file in turn until all are done or the operation is
 * stopped.  When placing, step is -(BOOL)step:(NSString *)name
 * as:(NSString *)newName and an item whose name is taken at the destination
 * is asked about first; otherwise it is -(BOOL)step:(NSString *)name. */
- (void)eachFile:(SEL)step placing:(BOOL)placing
{
  BOOL (*perform)(id, SEL, NSString *) =
    (BOOL (*)(id, SEL, NSString *))[self methodForSelector: step];

  while ([files count] > 0 && [control isStopped] == NO)
    {
      NSDictionary *info = RETAIN ([files objectAtIndex: 0]);
      NSString *name = [info objectForKey: @"name"];

      if (placing)
        {
          [self placeItemNamed: name step: step];
        }
      else
        {
          perform(self, step, name);
        }
      [files removeObject: info];
      RELEASE (info);
    }
  [self finishBatch];
}

static BOOL
itemExistsAtPath (NSString *path)
{
  /* lstat: a dangling symbolic link takes the name as well. */
  return [[NSFileManager defaultManager] fileAttributesAtPath: path
                                                 traverseLink: NO] != nil;
}

static BOOL
isFolderAtPath (NSString *path)
{
  /* A link to a folder is not merged into: its items are not the link's. */
  return [[[NSFileManager defaultManager] fileAttributesAtPath: path
                                                  traverseLink: NO] fileType]
    == NSFileTypeDirectory;
}

- (BOOL)isMove
{
  return [operation isEqual: NSWorkspaceMoveOperation]
    || [operation isEqual: @"WorkspaceRecycleOutOperation"];
}

/* Whether two paths name one item, also through a link in a parent
 * folder; merging or replacing an item with itself would lose it. */
static BOOL
isSameItem (NSString *a, NSString *b)
{
#if defined(_WIN32)
  /* No inode numbers to go by. */
  return [[a stringByStandardizingPath]
           caseInsensitiveCompare: [b stringByStandardizingPath]] == NSOrderedSame;
#else
  NSFileManager *fm = [NSFileManager defaultManager];
  NSDictionary *x = [fm fileAttributesAtPath: a traverseLink: NO];
  NSDictionary *y = [fm fileAttributesAtPath: b traverseLink: NO];

  return x != nil && y != nil
    && [[x objectForKey: NSFileSystemNumber] isEqual: [y objectForKey: NSFileSystemNumber]]
    && [[x objectForKey: NSFileSystemFileNumber]
         isEqual: [y objectForKey: NSFileSystemFileNumber]];
#endif
}

/* Only a copy or a move takes the items of a folder into another; a link
 * is one item, whatever it points to. */
- (FileOpConflictKind)conflictKindFrom:(NSString *)src into:(NSString *)dst
{
  BOOL srcFolder = isFolderAtPath (src);
  BOOL dstFolder = isFolderAtPath (dst);

  if (srcFolder && dstFolder
      && ([self isMove] || [operation isEqual: NSWorkspaceCopyOperation]))
    {
      return FileOpConflictFolders;
    }
  return (srcFolder || dstFolder) ? FileOpConflictFolderAndItem : FileOpConflictItems;
}

/* Puts the item name of the source at the destination with step (see
 * -eachFile:placing:), asking first when the name is taken there. */
- (void)placeItemNamed:(NSString *)name step:(SEL)step
{
  BOOL (*perform)(id, SEL, NSString *, NSString *) =
    (BOOL (*)(id, SEL, NSString *, NSString *))[self methodForSelector: step];
  NSString *src = [source stringByAppendingPathComponent: name];
  NSString *dst = [destination stringByAppendingPathComponent: name];

  if (itemExistsAtPath (dst) == NO)
    {
      perform(self, step, name, name);
      return;
    }
  if (isSameItem (src, dst))
    {
      [self proceedAfterError: @"The item is already at its destination"
               withItemAtPath: dst];
      return;
    }
  switch ([self conflictChoiceForItemAtPath: dst
                                       kind: [self conflictKindFrom: src into: dst]])
    {
    case FileOpConflictMerge:
      [self noteProcessed: name original: name];
      [self mergeFolder: src into: dst processedAs: name];
      break;
    case FileOpConflictKeepBoth:
      perform(self, step, name,
              [FileOpInfo nameForCopyOfName: name inDirectory: destination]);
      break;
    case FileOpConflictReplace:
      if ([self setAsideItemAtPath: dst])
        {
          [self finishReplacing: perform(self, step, name, name) at: dst];
        }
      break;
    case FileOpConflictSkip:
    case FileOpConflictStop:
      break;
    }
}

/* The flush comes before any question: the user may pull the stick while
 * the alert is up. */
- (void)flushBeforeAsking
{
  if ([self hasDeviceWork])
    {
      [self flushDevice: NULL];
      [self showStatus: nil force: YES];
    }
}

/* What to do about the item at path in the way: the answer given for all
 * of its kind, or the user's. */
- (FileOpConflictChoice)conflictChoiceForItemAtPath:(NSString *)path
                                              kind:(FileOpConflictKind)kind
{
  NSInteger *remembered = &rememberedConflictChoices[kind];
  NSInteger answer;
  NSInteger choice;

  if ([control isStopped])
    {
      return FileOpConflictStop;
    }
  if (*remembered >= 0)
    {
      return (FileOpConflictChoice)*remembered;
    }
  [self flushBeforeAsking];
  answer = [fileOp answerForConflictWithItem: [path lastPathComponent] kind: kind];
  choice = answer & ~(NSInteger)FileOpConflictApplyToAll;
  /* An answer that was not offered ends the operation: guessing what was
   * meant could delete what is there. */
  if (choice < FileOpConflictMerge || choice > FileOpConflictStop
      || (choice == FileOpConflictMerge && kind != FileOpConflictFolders))
    {
      choice = FileOpConflictStop;
    }
  if (choice == FileOpConflictStop)
    {
      [control setStopped: YES];
      return FileOpConflictStop;
    }
  if (answer & FileOpConflictApplyToAll)
    {
      *remembered = choice;
    }
  return (FileOpConflictChoice)choice;
}

- (BOOL)transferItem:(NSString *)src to:(NSString *)dst processedAs:(NSString *)name
{
  if ([self isMove])
    {
      return [self moveFrom: src to: dst processedAs: name];
    }
  return [self copyFrom: src to: dst processedAs: name];
}

/* Puts the items of the folder src into the folder dst, which keeps the
 * ones src does not have: folders in both merge in turn without asking,
 * as the user chose to merge them, other items in the way are asked about.
 * Each item put there is recorded for undo on its own, so undo takes back
 * what the merge added and never the folder or what it held before. */
- (void)mergeFolder:(NSString *)src into:(NSString *)dst processedAs:(NSString *)name
{
  NSArray *entries = [[fm directoryContentsAtPath: src]
                       sortedArrayUsingSelector: @selector(compare:)];
  NSUInteger i;

  if (entries == nil)
    {
      [self proceedAfterError: @"Cannot read the folder" withItemAtPath: src];
      return;
    }
  for (i = 0; i < [entries count] && [control isStopped] == NO; i++)
    {
      CREATE_AUTORELEASE_POOL (arp);
      NSString *entry = [entries objectAtIndex: i];
      NSString *s = [src stringByAppendingPathComponent: entry];
      NSString *d = [dst stringByAppendingPathComponent: entry];

      if ([entry hasPrefix: @"._"]
          && [entries containsObject: [entry substringFromIndex: 2]])
        {
          /* The sidecar of an item goes with the item itself. */
        }
      else if (itemExistsAtPath (d) == NO)
        {
          [self transferItem: s to: d processedAs: name];
        }
      else if ([self conflictKindFrom: s into: d] == FileOpConflictFolders)
        {
          [self mergeFolder: s into: d processedAs: name];
        }
      else if ([entry isEqual: @".DS_Store"])
        {
          /* The folder there keeps its own window and icon layout; asking
           * about this hidden file would make no sense to the user. */
        }
      else
        {
          switch ([self conflictChoiceForItemAtPath: d
                                               kind: [self conflictKindFrom: s into: d]])
            {
            case FileOpConflictKeepBoth:
              [self transferItem: s
                              to: [dst stringByAppendingPathComponent:
                                   [FileOpInfo nameForCopyOfName: entry inDirectory: dst]]
                     processedAs: name];
              break;
            case FileOpConflictReplace:
              if ([self setAsideItemAtPath: d])
                {
                  [self finishReplacing: [self transferItem: s to: d processedAs: name]
                                     at: d];
                }
              break;
            default:
              break;
            }
        }
      RELEASE (arp);
    }
  if ([self isMove])
    {
      [mergedSources addObject: [NSArray arrayWithObjects: src, dst, nil]];
    }
}

static int
removeFolder (NSString *path)
{
#if defined(_WIN32)
  int r = _wrmdir ([path fileSystemRepresentation]);
#else
  int r = rmdir ([path fileSystemRepresentation]);
#endif

  return (r == 0) ? 0 : errno;
}

/* The source folders of a merged move go once all their items went; one
 * still holding a skipped item stays.  Inner folders were merged first, so
 * they come first in the list and are gone before their parent is tried.
 * Each one removed is recorded, so that undo can make it again. */
- (void)removeMergedSources
{
  NSUInteger i;

  for (i = 0; i < [mergedSources count]; i++)
    {
      NSString *dir = [[mergedSources objectAtIndex: i] objectAtIndex: 0];
      NSString *into = [[mergedSources objectAtIndex: i] objectAtIndex: 1];
      NSArray *left = [fm directoryContentsAtPath: dir];
      NSString *store = [dir stringByAppendingPathComponent: @".DS_Store"];
      NSString *sidecar = [GWMetadataCopier sidecarPathForPath: dir];
      NSNumber *mode = [NSNumber numberWithUnsignedLong:
                                   [[fm fileAttributesAtPath: dir traverseLink: NO]
                                     filePosixPermissions]];
      int code;

      /* Its layout describes a folder that is going away. */
      if ([left count] == 1 && [[left objectAtIndex: 0] isEqual: @".DS_Store"]
          && [fm removeFileAtPath: store handler: nil] == NO)
        {
          [self proceedAfterError: @"Cannot delete the folder's layout"
                   withItemAtPath: store];
          continue;
        }
      code = removeFolder (dir);
      if (code == ENOTEMPTY || code == EEXIST)
        {
          continue;
        }
      if (code != 0)
        {
          [self proceedAfterError: [NSString stringWithFormat:
            @"Cannot delete the merged folder: %s", strerror (code)]
                   withItemAtPath: dir];
          continue;
        }
      [doneitems addObject: [NSDictionary dictionaryWithObjectsAndKeys:
                                            dir, GWFileUndoFromKey,
                                            into, GWFileUndoToKey,
                                            mode, GWFileUndoMergedFolderModeKey, nil]];
      /* The folder there keeps its own metadata; this sidecar would be
       * left describing nothing, and keep the parent from going. */
      if (itemExistsAtPath (sidecar)
          && [fm removeFileAtPath: sidecar handler: self] == NO)
        {
          [self proceedAfterError: @"Cannot delete the merged folder's metadata"
                   withItemAtPath: sidecar];
        }
    }
  [mergedSources removeAllObjects];
}

/* The one file of a rename or a new item, taken off the list. */
- (NSString *)takeOnlyFile
{
  NSString *name = AUTORELEASE (RETAIN ([[files objectAtIndex: 0] objectForKey: @"name"]));

  [files removeObjectAtIndex: 0];
  return name;
}

/* A move, or for a broken symlink, which the move cannot follow, a copy
 * of the link and its removal. */
- (BOOL)moveOrRelinkItem:(NSString *)src to:(NSString *)dst
{
  NSDictionary *attributes;

  if ([self moveItem: src to: dst])
    {
      return YES;
    }
  attributes = [fm fileAttributesAtPath: src traverseLink: NO];
  return (attributes != nil && [attributes fileType] == NSFileTypeSymbolicLink
          && [fm fileExistsAtPath: src] == NO
          && [fm copyPath: src toPath: dst handler: self]
          && [fm removeFileAtPath: src handler: self]);
}

- (void)doMove
{
  [self eachFile: @selector(moveNamed:as:) placing: YES];
}

- (BOOL)moveNamed:(NSString *)name as:(NSString *)newName
{
  return [self moveFrom: [source stringByAppendingPathComponent: name]
                     to: [destination stringByAppendingPathComponent: newName]
            processedAs: newName];
}

/* name: the item at the top of the destination that src goes into. */
- (BOOL)moveFrom:(NSString *)src to:(NSString *)dst processedAs:(NSString *)name
{
  if (deferredMove != nil && [metaCopier isRenameFromPath: src toPath: dst] == NO)
    {
      /* Copied now, deleted once the copy is on the device. */
      if ([self copyItemForMove: src to: dst] == NO)
        {
          return NO;
        }
      [deferredMove addItemFrom: src to: dst name: name];
      [unflushedItems addObject: dst];
      return YES;
    }
  if ([self moveOrRelinkItem: src to: dst] == NO)
    {
      return NO;
    }
  [self noteDone: name from: src to: dst];
  return YES;
}

- (void)doCopy
{
  [self eachFile: @selector(copyNamed:as:) placing: YES];
}

- (BOOL)copyNamed:(NSString *)name as:(NSString *)newName
{
  return [self copyFrom: [source stringByAppendingPathComponent: name]
                     to: [destination stringByAppendingPathComponent: newName]
            processedAs: newName];
}

- (BOOL)copyFrom:(NSString *)src to:(NSString *)dst processedAs:(NSString *)name
{
  if ([self copyItem: src to: dst] == NO)
    {
      return NO;
    }
  [self noteDone: name from: src to: dst];
  [unflushedItems addObject: dst];
  return YES;
}

- (void)doLink
{
  [self eachFile: @selector(linkNamed:as:) placing: YES];
}

- (BOOL)linkNamed:(NSString *)name as:(NSString *)newName
{
  if ([fm createSymbolicLinkAtPath: [destination stringByAppendingPathComponent: newName]
                       pathContent: [source stringByAppendingPathComponent: name]] == NO)
    {
      return NO;
    }
  [self noteProcessed: newName original: name];
  return YES;
}

/* Create Alias records (not symlinks) for each dropped/menu-selected
 * file.  Alias creation writes one small record per file, so unlike the
 * copy/move executors there is no per-byte progress to report. */
- (void)doAlias
{
  /* An alias always gets a name of its own: nothing is in its way. */
  [self eachFile: @selector(aliasNamed:) placing: NO];
}

- (BOOL)aliasNamed:(NSString *)name
{
  NSString *src = [source stringByAppendingPathComponent: name];
  NSString *aliasPath = [FSNAlias writeAliasFileForPath: src inDirectory: destination];

  if (aliasPath == nil)
    {
      return NO;
    }
  [self noteDone: [aliasPath lastPathComponent] from: src to: aliasPath];
  return YES;
}

- (void)doRemove
{
  [self eachFile: @selector(removeNamed:) placing: NO];
}

- (BOOL)removeNamed:(NSString *)name
{
  NSString *srcpath = [source stringByAppendingPathComponent: name];
  NSString *scpath;

  if ([fm removeFileAtPath: srcpath handler: self] == NO)
    {
      return NO;
    }
  /* The AppleDouble sidecar (._name) goes with it. */
  scpath = [GWMetadataCopier sidecarPathForPath: srcpath];
  if ([fm fileExistsAtPath: scpath])
    {
      [fm removeFileAtPath: scpath handler: self];
    }
  [self noteProcessed: name original: name];
  return YES;
}

- (void)doDuplicate
{
  [self eachFile: @selector(duplicateNamed:) placing: NO];
}

- (BOOL)duplicateNamed:(NSString *)name
{
  NSString *src = [destination stringByAppendingPathComponent: name];
  NSString *newname = [FileOpInfo nameForCopyOfName: name inDirectory: destination];
  NSString *dst = [destination stringByAppendingPathComponent: newname];

  if ([self copyItem: src to: dst] == NO)
    {
      return NO;
    }
  [self noteDone: newname from: src to: dst];
  [unflushedItems addObject: dst];
  return YES;
}

- (void)doRename
{
  NSString *name = [self takeOnlyFile];

  /* Through the metadata copier like every other move, so that the "._"
   * sidecar keeps following the item to its new name. */
  if ([self moveOrRelinkItem: source to: destination])
    {
      [self noteDone: name from: source to: destination];
    }
  [self finishSingle];
}

- (void)doNewFolder
{
  NSString *name = [self takeOnlyFile];
  NSString *dirpath = [destination stringByAppendingPathComponent: name];

  if ([fm createDirectoryAtPath: dirpath attributes: nil])
    {
      [self noteDone: name from: nil to: dirpath];
    }
  [self finishSingle];
}

- (void)doNewFile
{
  NSString *name = [self takeOnlyFile];

  if ([fm createFileAtPath: [destination stringByAppendingPathComponent: name]
                  contents: nil
                attributes: nil])
    {
      [self noteProcessed: name original: name];
    }
  [self finishSingle];
}

- (void)doTrash
{
  [self eachFile: @selector(trashNamed:) placing: NO];
}

/* Under a name of its own when the trash already holds one by that name. */
- (BOOL)trashNamed:(NSString *)name
{
  NSString *srcpath = [source stringByAppendingPathComponent: name];
  NSString *newname = name;
  NSString *destpath = [destination stringByAppendingPathComponent: name];

  if ([fm fileExistsAtPath: destpath])
    {
      newname = [FileOpInfo nameForCopyOfName: name inDirectory: destination];
      destpath = [destination stringByAppendingPathComponent: newname];
    }
  if ([self moveOrRelinkItem: srcpath to: destpath] == NO)
    {
      return NO;
    }
  [self noteDone: newname from: srcpath to: destpath];
  return YES;
}

/* Copying and moving go through GWMetadataCopier because NSFileManager
 * leaves behind everything a Mac keeps beside the data: extended attributes
 * (quarantine, resource fork, tags, other programs' own) and the sidecar. */
- (BOOL)moveItem:(NSString *)src to:(NSString *)dst
{
  NSError *error = nil;
  BOOL moved;

  [self beginItem];
  moved = [metaCopier moveItemAtPath: src
                              toPath: dst
                             handler: self
                       metadataError: &error];
  if (error != nil)
    {
      [self continueAfterMetadataError: error];
    }
  return moved;
}

- (BOOL)copyItem:(NSString *)src to:(NSString *)dst
{
  NSError *error = nil;
  BOOL copied = [metaCopier copyItemAtPath: src
                                    toPath: dst
                                   handler: self
                             metadataError: &error];

  if (error != nil)
    {
      [self continueAfterMetadataError: error];
    }
  return copied;
}

/* As -moveItem:to: decides for a move across filesystems: an item whose
 * metadata did not make it, or that lost a file to a skipped error, keeps
 * its source. */
- (BOOL)copyItemForMove:(NSString *)src to:(NSString *)dst
{
  NSError *error = nil;
  BOOL copied;

  [self beginItem];
  copied = [metaCopier copyItemAtPath: src
                               toPath: dst
                              handler: self
                        metadataError: &error];
  if (error != nil)
    {
      [self continueAfterMetadataError: error];
      return NO;
    }
  return copied && [self metadataCopier: metaCopier mayRemoveSourceOfPath: src];
}

- (BOOL)hasDeviceWork
{
  return [target needsFinalFlush]
    && ([unflushedItems count] > 0
        || (deferredMove != nil && [deferredMove isEmpty] == NO));
}

- (void)showStatus:(NSString *)text force:(BOOL)force
{
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];

  if (force || now - statusReported >= PROGRESS_INTERVAL)
    {
      statusReported = now;
      [fileOp setStatusText: text];
    }
}

- (BOOL)flushDevice:(NSError **)error
{
  [self showStatus: NSLocalizedString(@"Writing the copied data to the device...", @"")
             force: YES];
  return [target flushItemsAtPaths: unflushedItems
                       inDirectory: destination
                             error: error];
}

/* Only now may the sources of a move go: each one that is still what was
 * copied, then the folders left empty. */
- (void)deleteMovedSources
{
  NSMutableArray *moved = [NSMutableArray array];
  NSMutableArray *changed = [NSMutableArray array];
  NSError *error = nil;
  NSEnumerator *en;
  NSDictionary *item;
  BOOL ok;

  ok = [deferredMove deleteSourcesReporting: ^(NSString *name) {
    [self showStatus: [NSString stringWithFormat:
                                  NSLocalizedString(@"Deleting %@", @""), name]
               force: NO];
  }
                                      moved: moved
                                    changed: changed
                                      error: &error];
  en = [moved objectEnumerator];
  while ((item = [en nextObject]) != nil)
    {
      NSString *src = [item objectForKey: @"source"];
      NSString *dst = [item objectForKey: @"destination"];

      [metaCopier finishMoveOfItemAtPath: src
                                  toPath: dst
                                 handler: nil
                           metadataError: NULL];
      [self noteDone: [item objectForKey: @"name"] from: src to: dst];
    }
  DESTROY (deferredMove);
  deferredMove = [GWDeferredMove new];
  [copyManager setJournal: deferredMove];
  if (ok == NO)
    {
      [self showStatus: nil force: YES];
      [fileOp showErrorAlertWithMessage:
        [NSString stringWithFormat:
          NSLocalizedString(@"%@ could not be deleted: %@\nThe originals not deleted yet were kept.", @""),
          [[error userInfo] objectForKey: NSFilePathErrorKey],
          [error localizedDescription]]];
    }
  if ([changed count] > 0)
    {
      [self showStatus: nil force: YES];
      [fileOp showErrorAlertWithMessage:
        [NSString stringWithFormat:
          NSLocalizedString(@"These originals changed after they were copied and were kept:\n%@", @""),
          [changed componentsJoinedByString: @"\n"]]];
    }
}

/* The end of every copy to a removable device: one flush for all of it,
 * then, for a move, the sources.  Until the flush succeeded the sources
 * are the only safe copy, so a failed flush keeps them all. */
- (void)completeDeviceWork
{
  NSError *error = nil;

  if ([self hasDeviceWork] == NO)
    {
      return;
    }
  if ([self flushDevice: &error] == NO)
    {
      BOOL keptSources = (deferredMove != nil && [deferredMove isEmpty] == NO);

      [unflushedItems removeAllObjects];
      if (keptSources)
        {
          DESTROY (deferredMove);
          deferredMove = [GWDeferredMove new];
          [copyManager setJournal: deferredMove];
        }
      [self showStatus: nil force: YES];
      [fileOp showErrorAlertWithMessage:
        [NSString stringWithFormat:
          keptSources
          ? NSLocalizedString(@"The copied data could not be written to the device: %@\nThe originals were kept.", @"")
          : NSLocalizedString(@"The copied data could not be written to the device: %@", @""),
          [error localizedDescription]]];
      return;
    }
  [unflushedItems removeAllObjects];
  if (deferredMove != nil && [deferredMove isEmpty] == NO)
    {
      [self deleteMovedSources];
    }
  [self showStatus: nil force: YES];
}

- (BOOL)fileCopyShouldStop
{
  return [control isStopped];
}

- (void)fileCopyDidAdvanceBy:(unsigned long long)bytes
{
  if (byteProgress == NO)
    {
      return;
    }
  progressDone += bytes;
  [self reportProgressNow: NO];
}

/* What the user wants done about an error with the item at path: YES goes
 * on without it. Stop ends the whole operation, so the file manager may
 * not go on with the rest of the item either, and nothing is asked any
 * more. */
- (BOOL)proceedAfterError:(NSString *)error withItemAtPath:(NSString *)path
{
  FileOpErrorAnswer answer;

  if ([control isStopped])
    {
      return NO;
    }
  if (skipsAllErrors == NO)
    {
      [self flushBeforeAsking];
      answer = [fileOp askToSkipItem: [path lastPathComponent] afterError: error];
      if (answer == FileOpErrorAnswerStop)
        {
          [control setStopped: YES];
          return NO;
        }
      skipsAllErrors = (answer == FileOpErrorAnswerSkipAll);
    }
  skippedErrors++;
  return YES;
}

- (void)continueAfterMetadataError:(NSError *)error
{
  [self proceedAfterError: [error localizedDescription]
           withItemAtPath: [[error userInfo] objectForKey: NSFilePathErrorKey]];
}

- (BOOL)metadataCopier:(GWMetadataCopier *)copier mayRemoveSourceOfPath:(NSString *)path
{
  return skippedErrors == skippedBeforeItem;
}

/* rename(2) itself, not a move that may fall back to copying: the item
 * stays on its filesystem and is never half there.  0 or an errno. */
static int
renameItem (NSString *from, NSString *to)
{
#if defined(_WIN32)
  int r = _wrename ([from fileSystemRepresentation], [to fileSystemRepresentation]);
#else
  int r = rename ([from fileSystemRepresentation], [to fileSystemRepresentation]);
#endif

  return (r == 0) ? 0 : errno;
}

/* Makes way for a new item at path: the item there now is renamed to a
 * hidden name beside it, to be deleted by -finishReplacing:at: once the
 * new item is in place, or put back if it never gets there.  NO when it
 * cannot be set aside and so stays as it is. */
- (BOOL)setAsideItemAtPath:(NSString *)path
{
  NSString *aside = [[path stringByDeletingLastPathComponent]
    stringByAppendingPathComponent:
      [NSString stringWithFormat: @".%@.replaced-%@", [path lastPathComponent],
                [[NSProcessInfo processInfo] globallyUniqueString]]];
  NSString *sidecar = [GWMetadataCopier sidecarPathForPath: path];
  NSString *sidecarAside = [GWMetadataCopier sidecarPathForPath: aside];
  int code = renameItem (path, aside);

  if (code != 0)
    {
      [self proceedAfterError: [NSString stringWithFormat:
        @"Cannot replace the item: %s", strerror (code)]
               withItemAtPath: path];
      return NO;
    }
  /* The sidecar belongs to the item: left in place it would describe the
   * new one. */
  if (itemExistsAtPath (sidecar))
    {
      code = renameItem (sidecar, sidecarAside);
      if (code != 0)
        {
          int back = renameItem (aside, path);

          [self proceedAfterError: [NSString stringWithFormat:
            @"Cannot replace the item's metadata: %s%s", strerror (code),
            back != 0 ? ", and the item stays under its hidden name" : ""]
                   withItemAtPath: path];
          return NO;
        }
      ASSIGN (replacedSidecarPath, sidecarAside);
    }
  ASSIGN (replacedPath, aside);
  return YES;
}

/* The item replaced at dst goes for good once its replacement is there
 * (done), or comes back in place of whatever of the replacement got
 * there. */
- (void)finishReplacing:(BOOL)done at:(NSString *)dst
{
  NSString *aside = replacedPath;
  NSString *sidecarAside = replacedSidecarPath;
  NSString *sidecar = [GWMetadataCopier sidecarPathForPath: dst];
  int code;

  if (aside == nil)
    {
      return;
    }
  AUTORELEASE (replacedPath);
  replacedPath = nil;
  AUTORELEASE (replacedSidecarPath);
  replacedSidecarPath = nil;
  if (done)
    {
      if ([fm removeFileAtPath: aside handler: self] == NO)
	{
	  [self proceedAfterError: @"Cannot delete the replaced item"
		   withItemAtPath: dst];
	}
      if (sidecarAside != nil && [fm removeFileAtPath: sidecarAside handler: self] == NO)
	{
	  [self proceedAfterError: @"Cannot delete the replaced item's metadata"
		   withItemAtPath: dst];
	}
      return;
    }
  if ([fm fileAttributesAtPath: dst traverseLink: NO] != nil)
    {
      [fm removeFileAtPath: dst handler: self];
    }
  code = renameItem (aside, dst);
  if (code != 0)
    {
      [self proceedAfterError: [NSString stringWithFormat:
	@"Cannot put the replaced item back from %@: %s",
	[aside lastPathComponent], strerror (code)]
	       withItemAtPath: dst];
      return;
    }
  if (sidecarAside == nil)
    {
      return;
    }
  /* What of the new item's metadata got there goes with it. */
  if ([fm fileAttributesAtPath: sidecar traverseLink: NO] != nil)
    {
      [fm removeFileAtPath: sidecar handler: self];
    }
  code = renameItem (sidecarAside, sidecar);
  if (code != 0)
    {
      [self proceedAfterError: [NSString stringWithFormat:
	@"Cannot put the replaced item's metadata back from %@: %s",
	[sidecarAside lastPathComponent], strerror (code)]
	       withItemAtPath: dst];
    }
}

- (BOOL)fileManager:(NSFileManager *)manager
    shouldProceedAfterError:(NSDictionary *)errorDict
{
  NSString *error = [errorDict objectForKey: @"Error"];

  if ([error hasPrefix: @"Unable to change NSFileOwnerAccountID to to"]
        || [error hasPrefix: @"Unable to change NSFileOwnerAccountName to"]
        || [error hasPrefix: @"Unable to change NSFileGroupOwnerAccountID to"]
        || [error hasPrefix: @"Unable to change NSFileGroupOwnerAccountName to"]
        || [error hasPrefix: @"Unable to change NSFilePosixPermissions to"]
        || [error hasPrefix: @"Unable to change NSFileModificationDate to"]) {
    return YES;
  }

  return [self proceedAfterError: error
                  withItemAtPath: [errorDict objectForKey: @"NSFilePath"]];
}

- (void)fileManager:(NSFileManager *)manager willProcessPath:(NSString *)path
{
  fcount++;
  [self reportProgressNow: NO];
  
  /* With copied data still to be flushed the batch's end handles the
   * stop: the sources of a move may only go after the flush. */
  if ([control isStopped] && [self hasDeviceWork] == NO)
    {
      [fileOp endOperation];
      [fileOp cleanUpExecutor];
    }                                             
}

@end

