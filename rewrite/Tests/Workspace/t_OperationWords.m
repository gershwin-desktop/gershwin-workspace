/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The words the operations controller puts in menus and refusals: the undo
 * titles (S-OPS-501) and the refusals before an operation starts
 * (S-OPS-004 to S-OPS-007). */

#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>
#import "GWOperations.h"
#import "Testing.h"
#include <unistd.h>

/* The shim's reach into the controller's static helpers. */
extern NSString *ShimRefusalText(NSError *error);
extern NSString *ShimProtocolState(GWOperationState state);
extern NSString *ShimProtocolType(GWOperationKind kind);
extern NSString *ShimRecordTitle(NSString *prefix, GWUndoRecord *record);

extern NSMutableArray *GWStubAsked(void);
extern void GWStubAnswer(NSUInteger index, BOOL checked);

/* Never answers a confirmation, so its operation stays pending; keeps the
 * conflicts it is asked about and ends the operation at the first one. */
@interface Collector : NSObject <GWOperationDelegate>
@property (nonatomic, retain) NSMutableArray *conflicts;
@end

@implementation Collector
@synthesize conflicts;
- (id)init
{
  self = [super init];
  if (self != nil) {
    conflicts = [NSMutableArray new];
  }
  return self;
}
- (void)operation:(GWOperation *)operation confirmWithReply:(void (^)(BOOL))reply
{
}
- (void)operation:(GWOperation *)operation
    resolveConflict:(GWOperationConflict *)conflict
              reply:(void (^)(GWConflictChoice, BOOL))reply
{
  [conflicts addObject:conflict];
  reply(GWConflictChoiceStop, NO);
}
@end

static NSDictionary *LastAsked(void)
{
  return [GWStubAsked() lastObject];
}

static NSString *P(NSString *folder, NSString *name)
{
  return [folder stringByAppendingPathComponent:name];
}

/* Runs one request to its end and answers the record it left. */
static GWUndoRecord *RecordOf(GWOperationQueue *queue, GWOperationRequest *request)
{
  GWOperation *op = [queue addRequest:request delegate:nil error:NULL];
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:15];
  while (op != nil && op.state != GWOperationStateDone && op.state != GWOperationStateFailed &&
         [end timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  return queue.undoStack.undoRecord;
}

#define Q(name) @"\u201c" name @"\u201d"

static NSError *Refusal(GWOperationErrorCode code, NSString *path)
{
  return [NSError errorWithDomain:GWOperationErrorDomain
                             code:code
                         userInfo:@{ GWOperationErrorPathKey : path }];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwwords%d", getpid()]];
  NSFileManager *fm = [NSFileManager defaultManager];
  [fm createDirectoryAtPath:P(root, @"a") withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createDirectoryAtPath:P(root, @"b") withIntermediateDirectories:YES attributes:nil error:NULL];
  GWTrash *trash = [[GWTrash alloc] initWithPath:P(root, @"Trash")];
  GWOperationQueue *queue = [[GWOperationQueue alloc] initWithTrash:trash];
  queue.protectedPaths = @[];
  queue.postsDistributedNotifications = NO;
  NSString *a = P(root, @"a");
  NSString *b = P(root, @"b");
  NSDictionary *asked = nil;
  GWOperations *ops = [[GWOperations alloc] init];
  NSString *src = P(root, @"a");
  NSString *fresh = P(root, @"fresh");
  GWOperation *pending;
  Collector *hold = [[Collector new] autorelease];

  START_SET("S-OPS-004 to S-OPS-007 the refusals")
  PASS_EQUAL(ShimRefusalText(Refusal(GWOperationErrorMissingItem, @"/a/ghost")),
             Q("/a/ghost") @" does not exist.", "S-OPS-004 names the missing path")
  PASS(ShimRefusalText(Refusal(GWOperationErrorProtectedFolder, @"/h/Documents"))
           != nil &&
           [ShimRefusalText(Refusal(GWOperationErrorProtectedFolder, @"/h/Documents"))
               rangeOfString:@"protected"].location != NSNotFound,
       "S-OPS-005 says the folder is protected")
  PASS_EQUAL(ShimRefusalText(Refusal(GWOperationErrorAlreadyInFolder, @"/a/f")),
             @"The items are already in this folder.", "S-OPS-006 already in the folder")
  PASS_EQUAL(ShimRefusalText(Refusal(GWOperationErrorIntoItself, @"/a/box")),
             Q("box") @" cannot be put into itself.", "S-OPS-006 into itself")
  PASS_EQUAL(ShimRefusalText(Refusal(GWOperationErrorReadOnlyVolume, @"/media/RODISK")),
             @"You do not have write permission for " Q("RODISK") @".",
             "S-OPS-012 a read-only volume is refused up front, by name")
  PASS_EQUAL(ShimRefusalText(Refusal(GWOperationErrorInUse, @"/a/f")),
             @"Some files are in use by another operation!", "S-OPS-007 in use")
  END_SET("S-OPS-004 to S-OPS-007 the refusals")

  START_SET("S-OPS-114 the name of a new folder")
  [[NSFileManager defaultManager] createDirectoryAtPath:fresh
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  PASS_EQUAL([GWOperations freeNewFolderNameIn:fresh], @"New Folder", "the first is New Folder")
  [[NSFileManager defaultManager] createDirectoryAtPath:P(fresh, @"New Folder")
                            withIntermediateDirectories:NO
                                             attributes:nil
                                                  error:NULL];
  PASS_EQUAL([GWOperations freeNewFolderNameIn:fresh], @"New Folder 2", "a taken name gives 2")
  [[NSFileManager defaultManager] createDirectoryAtPath:P(fresh, @"New Folder 2")
                            withIntermediateDirectories:NO
                                             attributes:nil
                                                  error:NULL];
  PASS_EQUAL([GWOperations freeNewFolderNameIn:fresh], @"New Folder 3", "then 3")
  [[NSFileManager defaultManager] removeItemAtPath:P(fresh, @"New Folder") error:NULL];
  PASS_EQUAL([GWOperations freeNewFolderNameIn:fresh], @"New Folder", "a freed name is used again")
  END_SET("S-OPS-114 the name of a new folder")

  START_SET("S-CORE-080 the refusals of a new name")
  [@"1" writeToFile:P(fresh, @"x.txt") atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  [@"1" writeToFile:P(fresh, @"y.txt") atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  NSString *told = nil;
  PASS(![ops renamePath:P(fresh, @"x.txt") toName:@"y.txt" error:&told], "a taken name is refused")
  PASS_EQUAL(told, @"The name " Q("y.txt") @" is already taken. Please choose a different name.",
             "with one sentence naming it")
  told = nil;
  PASS(![ops renamePath:P(fresh, @"x.txt") toName:@"a/b.txt" error:&told], "a slash is refused")
  PASS_EQUAL(told,
             @"The name " Q(
                 "a/b.txt") @" can\u2019t be used.\nTry using a name with fewer characters or no "
                            @"punctuation marks.",
             "with the headline and the advice")
  END_SET("S-CORE-080 the refusals of a new name")

  START_SET("S-OPS-501 the undo menu titles")
  for (NSString *name in @[ @"x", @"y", @"z", @"w", @"v" ]) {
    [@"1" writeToFile:P(a, name) atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  }
  PASS_EQUAL(ShimRecordTitle(@"Undo", nil), @"Undo", "with nothing to undo the title is plain")
  PASS_EQUAL(ShimRecordTitle(@"Redo", nil), @"Redo", "and so is Redo")
  GWUndoRecord *record = RecordOf(
      queue, [GWOperationRequest requestWithKind:GWOperationKindMove
                                          source:a
                                     destination:b
                                           names:@[ @"x" ]]);
  PASS_EQUAL(ShimRecordTitle(@"Undo", record), @"Undo Move of " Q("x"), "a move")
  PASS_EQUAL(ShimRecordTitle(@"Redo", record), @"Redo Move of " Q("x"), "Redo likewise")
  record = RecordOf(queue, [GWOperationRequest requestWithKind:GWOperationKindCopy
                                                        source:a
                                                   destination:b
                                                         names:@[ @"y", @"z", @"w" ]]);
  PASS_EQUAL(ShimRecordTitle(@"Undo", record), @"Undo Copy of 3 Items", "a copy of three")
  record = RecordOf(queue, [GWOperationRequest requestWithKind:GWOperationKindDuplicate
                                                        source:a
                                                   destination:a
                                                         names:@[ @"v" ]]);
  PASS_EQUAL(ShimRecordTitle(@"Undo", record), @"Undo Duplicate of " Q("v"), "a duplicate")
  record = RecordOf(queue, [GWOperationRequest requestWithKind:GWOperationKindTrash
                                                        source:b
                                                   destination:nil
                                                         names:@[ @"x" ]]);
  PASS_EQUAL(ShimRecordTitle(@"Undo", record), @"Undo Move of " Q("x") @" to Trash",
             "a move to the Trash")
  record = RecordOf(queue, [GWOperationRequest requestWithKind:GWOperationKindLink
                                                        source:a
                                                   destination:b
                                                         names:@[ @"v" ]]);
  PASS_EQUAL(ShimRecordTitle(@"Undo", record), @"Undo Make Alias of " Q("v"), "a link")
  record = RecordOf(queue, [GWOperationRequest renameRequestFrom:P(a, @"v") to:P(a, @"v2")]);
  PASS_EQUAL(ShimRecordTitle(@"Undo", record), @"Undo Rename of " Q("v"), "a rename")
  record = RecordOf(queue, [GWOperationRequest requestToCreate:GWOperationKindNewFolder
                                                      inFolder:a
                                                          name:@"untitled folder"]);
  PASS_EQUAL(ShimRecordTitle(@"Undo", record), @"Undo New Folder", "a new folder")
  record = RecordOf(queue, [GWOperationRequest requestWithKind:GWOperationKindPutBack
                                                        source:trash.path
                                                   destination:nil
                                                         names:@[ @"x" ]]);
  PASS_EQUAL(ShimRecordTitle(@"Undo", record), @"Undo Move of " Q("x"),
             "a put back reads as a move")
  END_SET("S-OPS-501 the undo menu titles")

  START_SET("S-OPS-009 the questions are whole sentences")
  [@"1" writeToFile:P(src, @"100%s%d") atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  pending = [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindDelete
                                                           source:src
                                                      destination:nil
                                                            names:@[ @"100%s%d" ]]
                     delegate:hold
                        error:NULL];
  __block BOOL proceed = NO;
  GWStubAnswer(0, NO);
  [ops operation:pending confirmWithReply:^(BOOL yes) {
    proceed = yes;
  }];
  asked = LastAsked();
  PASS_EQUAL([asked objectForKey:@"title"], @"Are you sure you want to delete " Q("100%s%d") @"?",
             "delete of one item; a name is never a format string")
  PASS_EQUAL([asked objectForKey:@"text"],
             @"This item will be deleted immediately. You can\u2019t undo this action.",
             "and its explanation")
  PASS_EQUAL([asked objectForKey:@"buttons"], (@[ @"Delete", @"Cancel" ]), "Delete is the default")
  PASS(proceed, "the first button goes on")
  GWStubAnswer(1, NO);
  [ops operation:pending confirmWithReply:^(BOOL yes) {
    proceed = yes;
  }];
  PASS(!proceed, "Cancel does not")
  [@"1" writeToFile:P(src, @"q") atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  GWOperation *several = [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindDelete
                                                                        source:src
                                                                   destination:nil
                                                                         names:@[ @"q", @"y", @"z" ]]
                                  delegate:hold
                                     error:NULL];
  [ops operation:several confirmWithReply:^(BOOL yes) {
  }];
  asked = LastAsked();
  PASS_EQUAL([asked objectForKey:@"title"], @"Are you sure you want to delete these 3 items?",
             "delete of several")
  PASS_EQUAL([asked objectForKey:@"text"],
             @"These items will be deleted immediately. You can\u2019t undo this action.",
             "and its explanation")
  GWOperation *empty = [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindEmptyTrash
                                                                      source:trash.path
                                                                 destination:trash.path
                                                                       names:@[ @"gone" ]]
                                delegate:hold
                                   error:NULL];
  [ops operation:empty confirmWithReply:^(BOOL yes) {
  }];
  asked = LastAsked();
  PASS_EQUAL([asked objectForKey:@"title"],
             @"Are you sure you want to permanently erase the items in the Trash?", "Empty Trash")
  PASS_EQUAL([asked objectForKey:@"text"], @"You can\u2019t undo this action.",
             "and its explanation")
  PASS_EQUAL([asked objectForKey:@"buttons"], (@[ @"Empty Trash", @"Cancel" ]), "its buttons")
  /* The other questions name the item, or the count, and where it goes,
   * with the operation as the button that goes on. */
  /* The questions above hold their items; a Trash would wait for them. */
  for (GWOperation *held in @[ pending, several, empty ]) {
    /* The error question below still talks to one of them. */
    [held retain];
    [queue cancelPendingOperation:held];
  }
  /* Every box ticked, for this process only, so each operation waits for
   * its answer instead of running. */
  [[NSUserDefaults standardUserDefaults] registerDefaults:@{
    @"moveConfirm" : @NO,
    @"copyConfirm" : @NO,
    @"linkConfirm" : @NO,
    @"recycleConfirm" : @NO,
    @"duplicateConfirm" : @NO
  }];
  for (NSString *name in @[ @"m1", @"m2" ]) {
    [@"1" writeToFile:P(src, name) atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  }
  struct {
    GWOperationKind kind;
    NSUInteger count;
    NSString *title;
    NSString *button;
  } rows[] = {
    { GWOperationKindMove, 1, @"Are you sure you want to move " Q("m1") @" to " Q("b") @"?",
      @"Move" },
    { GWOperationKindMove, 2, @"Are you sure you want to move these 2 items to " Q("b") @"?",
      @"Move" },
    { GWOperationKindCopy, 1, @"Are you sure you want to copy " Q("m1") @" to " Q("b") @"?",
      @"Copy" },
    { GWOperationKindCopy, 2, @"Are you sure you want to copy these 2 items to " Q("b") @"?",
      @"Copy" },
    { GWOperationKindLink, 1,
      @"Are you sure you want to make a link to " Q("m1") @" in " Q("b") @"?", @"Make Link" },
    { GWOperationKindLink, 2,
      @"Are you sure you want to make links to these 2 items in " Q("b") @"?", @"Make Links" },
    { GWOperationKindAlias, 1, @"Are you sure you want to make an alias of " Q("m1") @"?",
      @"Make Alias" },
    { GWOperationKindAlias, 2, @"Are you sure you want to make aliases of these 2 items?",
      @"Make Aliases" },
    { GWOperationKindDuplicate, 1, @"Are you sure you want to duplicate " Q("m1") @"?",
      @"Duplicate" },
    { GWOperationKindDuplicate, 2, @"Are you sure you want to duplicate these 2 items?",
      @"Duplicate" },
    { GWOperationKindTrash, 1, @"Are you sure you want to move " Q("m1") @" to the Trash?",
      @"Move to Trash" },
    { GWOperationKindTrash, 2, @"Are you sure you want to move these 2 items to the Trash?",
      @"Move to Trash" },
  };
  NSError *failure = nil;
  for (size_t i = 0; i < sizeof(rows) / sizeof(rows[0]); i++) {
    NSArray *names = rows[i].count == 1 ? @[ @"m1" ] : @[ @"m1", @"m2" ];
    BOOL toFolder = rows[i].kind != GWOperationKindTrash &&
                    rows[i].kind != GWOperationKindDuplicate &&
                    rows[i].kind != GWOperationKindAlias;
    GWOperation *op = [queue addRequest:[GWOperationRequest requestWithKind:rows[i].kind
                                                                     source:src
                                                                destination:toFolder ? b : nil
                                                                      names:names]
                               delegate:hold
                                  error:&failure];
    PASS(op != nil, "the request is taken (%s)", [[failure description] UTF8String])
    [GWStubAsked() removeAllObjects];
    [ops operation:op
        confirmWithReply:^(BOOL yes){
        }];
    asked = LastAsked();
    PASS_EQUAL([asked objectForKey:@"title"], rows[i].title, "%s", [rows[i].title UTF8String])
    PASS_EQUAL([asked objectForKey:@"buttons"], (@[ rows[i].button, @"Cancel" ]),
               "with %s and Cancel", [rows[i].button UTF8String])
    [queue cancelPendingOperation:op];
  }
  [@"1" writeToFile:P(trash.path, @"back") atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  GWOperation *back = [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindPutBack
                                                                     source:trash.path
                                                                destination:nil
                                                                      names:@[ @"back" ]]
                               delegate:hold
                                  error:NULL];
  [GWStubAsked() removeAllObjects];
  [ops operation:back
      confirmWithReply:^(BOOL yes){
      }];
  asked = LastAsked();
  PASS_EQUAL([asked objectForKey:@"title"], @"Are you sure you want to put back " Q("back") @"?",
             "a put back")
  PASS_EQUAL([asked objectForKey:@"buttons"], (@[ @"Put Back", @"Cancel" ]), "with Put Back")
  [queue cancelPendingOperation:back];
  [[NSUserDefaults standardUserDefaults] registerDefaults:@{
    @"moveConfirm" : @YES,
    @"copyConfirm" : @YES,
    @"linkConfirm" : @YES,
    @"recycleConfirm" : @YES,
    @"duplicateConfirm" : @YES
  }];
  END_SET("S-OPS-009 the questions are whole sentences")

  START_SET("S-OPS-102 the conflict question")
  NSString *c1 = P(root, @"c1");
  NSString *c2 = P(root, @"c2");
  [fm createDirectoryAtPath:P(c1, @"dir") withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createDirectoryAtPath:P(c2, @"dir") withIntermediateDirectories:YES attributes:nil error:NULL];
  Collector *asker = [[Collector new] autorelease];
  GWOperation *clash = [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindCopy
                                                                      source:c1
                                                                 destination:c2
                                                                       names:@[ @"dir" ]]
                                delegate:asker
                                   error:NULL];
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:10];
  while ([asker.conflicts count] == 0 && [end timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
  PASS([asker.conflicts count] == 1 && clash != nil, "a folder clash was put to the delegate")
  GWStubAnswer(0, YES);
  __block GWConflictChoice choice = GWConflictChoiceStop;
  __block BOOL all = NO;
  [ops operation:clash
      resolveConflict:[asker.conflicts firstObject]
                reply:^(GWConflictChoice c, BOOL a) {
                  choice = c;
                  all = a;
                }];
  asked = LastAsked();
  PASS_EQUAL([asked objectForKey:@"title"],
             @"A folder named " Q("dir") @" already exists in this location. Do you want to "
                                         @"merge it with the one you\u2019re copying?",
             "two folders")
  PASS_EQUAL([asked objectForKey:@"text"],
             @"Merge keeps the items in the existing folder and adds the new ones. Replace "
             @"deletes the existing folder and everything in it.",
             "with its explanation")
  PASS_EQUAL([[asked objectForKey:@"buttons"] objectAtIndex:0], @"Merge", "Merge is the default for folders")
  PASS_EQUAL([asked objectForKey:@"checkboxes"], (@[ @"Apply to All" ]), "with Apply to All")
  PASS(choice == GWConflictChoiceMerge && all, "the first button and the box are the answer")
  END_SET("S-OPS-102 the conflict question")

  START_SET("S-OPS-109 the item error question")
  NSError *failure = [NSError errorWithDomain:NSPOSIXErrorDomain
                                         code:13
                                     userInfo:@{
                                       GWOperationErrorPathKey : @"/a/secret",
                                       NSLocalizedDescriptionKey : @"permission denied!!"
                                     }];
  __block GWErrorChoice answered = GWErrorChoiceStop;
  GWStubAnswer(1, NO);
  [ops operation:pending
      handleError:failure
            reply:^(GWErrorChoice c) {
              answered = c;
            }];
  asked = LastAsked();
  PASS_EQUAL([asked objectForKey:@"title"],
             @"The operation can\u2019t be completed because of a problem with " Q("secret") @".",
             "the item is named")
  PASS_EQUAL([asked objectForKey:@"text"], @"Permission denied.", "the reason is a sentence")
  PASS_EQUAL([asked objectForKey:@"buttons"], (@[ @"Skip", @"Skip All", @"Stop" ]),
             "Skip is the default")
  PASS(answered == GWErrorChoiceSkipAll, "the second button is Skip All")
  GWStubAnswer(2, NO);
  [ops operation:pending
      handleError:failure
            reply:^(GWErrorChoice c) {
              answered = c;
            }];
  PASS(answered == GWErrorChoiceStop, "the third is Stop")
  END_SET("S-OPS-109 the item error question")

  START_SET("S-OPS-012 the administrator question")
  __block BOOL authenticate = NO;
  GWStubAnswer(0, NO);
  [ops operation:pending
      authenticateForPath:@"/a/locked"
                    reply:^(BOOL yes) {
                      authenticate = yes;
                    }];
  asked = LastAsked();
  PASS_EQUAL([asked objectForKey:@"title"],
             @"You don\u2019t have permission to change " Q("locked") @".", "the item is named")
  PASS_EQUAL([asked objectForKey:@"text"], @"To go on, authenticate as an administrator.",
             "with the way on")
  PASS_EQUAL([asked objectForKey:@"buttons"], (@[ @"Authenticate", @"Cancel" ]), "its buttons")
  PASS(authenticate, "the first button authenticates")
  END_SET("S-OPS-012 the administrator question")

  START_SET("S-OPS-803 the test protocol names")
  PASS_EQUAL(ShimProtocolState(GWOperationStateWaiting), @"waiting",
             "S-OPS-803 a question that is up is waiting")
  PASS_EQUAL(ShimProtocolState(GWOperationStateRunning), @"running", "S-OPS-803 running")
  PASS_EQUAL(ShimProtocolState(GWOperationStateDone), @"done", "S-OPS-803 done")
  PASS_EQUAL(ShimProtocolState(GWOperationStateFailed), @"failed", "S-OPS-803 failed")
  PASS_EQUAL(ShimProtocolType(GWOperationKindTrash), @"trash", "S-OPS-803 kind trash")
  PASS_EQUAL(ShimProtocolType(GWOperationKindCopy), @"copy", "S-OPS-803 kind copy")
  PASS_EQUAL(ShimProtocolType(GWOperationKindDelete), @"delete", "S-OPS-803 kind delete")
  END_SET("S-OPS-803 the test protocol names")

  [fm removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
