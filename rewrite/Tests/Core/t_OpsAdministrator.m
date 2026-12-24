/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Operations on items the user may not change (S-OPS-012 to S-OPS-014).
 * The administrator side is this test tool itself, started without any
 * elevation on files in a temporary folder: it never runs as root on
 * system files.  Run as root, the tool first becomes nobody, since root may
 * change everything and the scan would find nothing, and the other side
 * is a copy that nobody can reach. */

/* dladdr is an extension of the C library. */
#define _GNU_SOURCE 1

#import "GWAdministrator.h"
#import "GWPrivilegedChannel.h"
#import "OpsTestSupport.h"
#import "Testing.h"
#include <dlfcn.h>
#include <pwd.h>
#include <unistd.h>

@interface AuthDelegate : ScriptedDelegate
@property (nonatomic) BOOL authenticate;
@property (nonatomic, copy) NSString *askedPath;
@end

@implementation AuthDelegate
@synthesize authenticate, askedPath;
- (void)operation:(GWOperation *)operation
    authenticateForPath:(NSString *)path
                  reply:(void (^)(BOOL))reply
{
  self.askedPath = path;
  reply(authenticate);
}
@end

/* The other side for the S-OPS-013 checks: ready, then gone. */
static int ReadyThenGone(BOOL says)
{
  GWPrivilegedWriteAll(STDOUT_FILENO, GWPrivilegedEncodeMessage(@[ GWPrivilegedReady ]));
  if (says) {
    fprintf(stderr, "the disk caught fire\n");
  }
  return 2;
}

/* The other side for Q-A-0339: ready, then a question about a kind of
 * conflict that does not exist; it reports on standard error what the
 * answer was, and ends. */
static int AskAboutUnknownKind(void)
{
  GWPrivilegedWriteAll(STDOUT_FILENO, GWPrivilegedEncodeMessage(@[ GWPrivilegedReady ]));
  GWPrivilegedWriteAll(STDOUT_FILENO,
                       GWPrivilegedEncodeMessage(@[ GWPrivilegedAskConflict, @99, @"/a", @"/b" ]));
  NSMutableData *buffer = [NSMutableData data];
  for (;;) {
    char bytes[4096];
    ssize_t count = read(STDIN_FILENO, bytes, sizeof(bytes));
    if (count <= 0) {
      fprintf(stderr, "no answer\n");
      return 2;
    }
    [buffer appendBytes:bytes length:(NSUInteger)count];
    BOOL malformed = NO;
    for (NSArray *message in GWPrivilegedTakeMessages(buffer, &malformed)) {
      if ([[message objectAtIndex:0] isEqual:GWPrivilegedAnswer]) {
        fprintf(stderr, "answer %ld\n", (long)[[message objectAtIndex:1] integerValue]);
        return 2;
      }
    }
    if (malformed) {
      fprintf(stderr, "malformed\n");
      return 2;
    }
  }
}

static GWOperation *RunAs(GWOperationQueue *queue, GWOperationRequest *request,
                          id<GWOperationDelegate> delegate)
{
  request.asAdministrator = YES;
  return RunRequest(queue, request, delegate, NULL);
}

static GWOperationRequest *Req(GWOperationKind kind, NSString *s, NSString *d, NSArray *names)
{
  return [GWOperationRequest requestWithKind:kind source:s destination:d names:names];
}

/* The command that starts tool.  The other side gets a fixed environment,
 * so the command itself names where the libraries are: those the tool
 * found by LD_LIBRARY_PATH, such as GNUstep's where no loader
 * configuration names them, after any in libraries. */
static NSArray *ToolCommand(NSString *tool, NSString *libraries)
{
  NSMutableArray *folders = [NSMutableArray array];
  const char *inherited = getenv("LD_LIBRARY_PATH");
  if (libraries != nil) {
    [folders addObject:libraries];
  }
  if (inherited != NULL && *inherited != '\0') {
    [folders addObject:[NSString stringWithUTF8String:inherited]];
  }
  return @[
    @"/usr/bin/env",
    [@"LD_LIBRARY_PATH=" stringByAppendingString:[folders componentsJoinedByString:@":"]], tool
  ];
}

/* The tool, copied into folder for owner with the tree's libraries it was
 * loaded with: nobody may not reach a checkout under a private home. */
static NSString *CopyToolInto(NSString *tool, NSString *folder, struct passwd *owner)
{
  NSFileManager *manager = [NSFileManager defaultManager];
  /* One function of GWCore and one of the GWCoreServices it needs. */
  const char *symbols[] = { "GWAdministratorMain", "FSEventStreamCreate" };
  NSMutableArray *copies = [NSMutableArray arrayWithObject:P(folder, [tool lastPathComponent])];

  [manager copyItemAtPath:tool toPath:[copies lastObject] error:NULL];
  for (size_t i = 0; i < sizeof(symbols) / sizeof(symbols[0]); i++) {
    Dl_info info;
    void *address = dlsym(RTLD_DEFAULT, symbols[i]);
    if (address != NULL && dladdr(address, &info) != 0 && info.dli_fname != NULL) {
      /* Under the name the loader looks for, but the file, not its link. */
      NSString *library = [manager stringWithFileSystemRepresentation:info.dli_fname
                                                               length:strlen(info.dli_fname)];
      [copies addObject:P(folder, [library lastPathComponent])];
      [manager copyItemAtPath:[library stringByResolvingSymlinksInPath]
                       toPath:[copies lastObject]
                        error:NULL];
    }
  }
  [copies addObject:folder];
  for (NSString *copy in copies) {
    chown([copy fileSystemRepresentation], owner -> pw_uid, owner -> pw_gid);
  }
  return [copies firstObject];
}

int main(int argc, char **argv)
{
  if (argc == 2 && strcmp(argv[1], GWFileOperationHelperFlag) == 0) {
    return GWAdministratorMain();
  }
  if (argc == 2 && strcmp(argv[1], "--ready-then-ask-unknown-kind") == 0) {
    return AskAboutUnknownKind();
  }
  if (argc == 2 && strcmp(argv[1], "--ready-then-name-requester") == 0) {
    GWPrivilegedWriteAll(STDOUT_FILENO, GWPrivilegedEncodeMessage(@[ GWPrivilegedReady ]));
    const char *requester = getenv("ASKPASS_REQUESTER");
    fprintf(stderr, "asked by %s\n", requester != NULL ? requester : "nobody");
    return 2;
  }
  if (argc == 2 && strncmp(argv[1], "--ready-then-", 13) == 0) {
    return ReadyThenGone(strcmp(argv[1], "--ready-then-fail") == 0);
  }
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  char self[PATH_MAX];
  realpath(argv[0], self);
  NSString *tool = [NSString stringWithUTF8String:self];
  NSString *libraries = nil;
  /* Not the temporary folder of the user, which may be closed to others. */
  char pattern[] = "/tmp/gwadmin-XXXXXX";
  NSString *root = [NSString stringWithUTF8String:mkdtemp(pattern)];
  if (geteuid() == 0) {
    struct passwd *nobody = getpwnam("nobody");
    chown([root fileSystemRepresentation], nobody -> pw_uid, nobody -> pw_gid);
    NSString *bin = P(root, @"bin");
    MakeFolder(root, @"bin");
    tool = CopyToolInto(tool, bin, nobody);
    libraries = bin;
    if (setgid(nobody->pw_gid) != 0 || setuid(nobody->pw_uid) != 0) {
      return 1;
    }
  }
  NSArray *command = ToolCommand(tool, libraries);
  NSString *src = P(root, @"src");
  NSString *dst = P(root, @"dst");
  NSString *locked = P(root, @"locked");
  MakeFolder(root, @"src");
  MakeFolder(root, @"dst");
  MakeFolder(root, @"locked");
  WriteText(P(src, @"a.txt"), @"a");
  WriteText(P(src, @"b.txt"), @"b");
  MakeFolder(src, @"f");
  WriteText(P(P(src, @"f"), @"inner.txt"), @"inner");
  MakeFolder(src, @"tree");
  MakeFolder(P(src, @"tree"), @"fixed");
  WriteText(P(P(P(src, @"tree"), @"fixed"), @"x.txt"), @"x");
  chmod([P(P(src, @"tree"), @"fixed") fileSystemRepresentation], 0555);
  WriteText(P(locked, @"c.txt"), @"c");
  chmod([locked fileSystemRepresentation], 0555);
  GWOperationQueue *queue = MakeQueue(root);
  queue.administratorCommand =
      [command arrayByAddingObject:[NSString stringWithUTF8String:GWFileOperationHelperFlag]];
  ScriptedDelegate *delegate = [[ScriptedDelegate new] autorelease];
  GWOperation *op = nil;

  START_SET("the channel (S-OPS-014)")
  NSMutableData *buffer = [NSMutableData dataWithData:GWPrivilegedEncodeMessage(@[ @"a" ])];
  NSData *second = GWPrivilegedEncodeMessage(@[ @"b", @"line\nwith\x01 control" ]);
  [buffer appendData:[second subdataWithRange:NSMakeRange(0, 6)]];
  BOOL malformed = YES;
  NSArray *taken = GWPrivilegedTakeMessages(buffer, &malformed);
  PASS([taken count] == 1 && !malformed && [buffer length] == 6,
       "a message cut short waits for the rest")
  [buffer appendData:[second subdataWithRange:NSMakeRange(6, [second length] - 6)]];
  taken = GWPrivilegedTakeMessages(buffer, &malformed);
  PASS([[[taken firstObject] lastObject] isEqual:@"line\nwith\x01 control"],
       "names with control characters arrive whole")
  NSData *framed = GWPrivilegedEncodeMessage(@[ @"a" ]);
  PASS([framed length] > 12 &&
           memcmp((const char *)[framed bytes] + 4, "bplist00", 8) == 0,
       "Q-A-0336 messages are binary property lists")
  unsigned char junk[] = { 0, 0, 0, 3, 'a', 'b', 'c' };
  [buffer appendBytes:junk length:sizeof(junk)];
  taken = GWPrivilegedTakeMessages(buffer, &malformed);
  PASS([taken count] == 0 && malformed, "a malformed message stops the reading")
  END_SET("the channel (S-OPS-014)")

  START_SET("the permission scan (S-OPS-012)")
  PASS(GWPathNeedingAdministrator(Req(GWOperationKindCopy, src, dst, @[ @"a.txt" ]), queue.trash) ==
           nil,
       "nothing to ask when the user may do it all")
  PASS([GWPathNeedingAdministrator(Req(GWOperationKindCopy, src, locked, @[ @"a.txt" ]),
                                   queue.trash) isEqual:locked],
       "a destination the user may not add to")
  PASS([GWPathNeedingAdministrator(Req(GWOperationKindTrash, locked, nil, @[ @"c.txt" ]),
                                   queue.trash) isEqual:P(locked, @"c.txt")],
       "what may not be taken out of its folder is named, not the folder")
  PASS([GWPathNeedingAdministrator(Req(GWOperationKindRename, locked, locked, @[ @"c.txt" ]),
                                   queue.trash) isEqual:P(locked, @"c.txt")],
       "a rename names the item")
  PASS([GWPathNeedingAdministrator(Req(GWOperationKindMove, src, locked, @[ @"a.txt" ]),
                                   queue.trash) isEqual:locked],
       "a move into a locked folder names the folder")
  PASS([GWPathNeedingAdministrator(Req(GWOperationKindDelete, src, src, @[ @"tree" ]), queue.trash)
           isEqual:P(P(src, @"tree"), @"fixed")],
       "a delete looks through the whole tree")
  PASS(GWPathNeedingAdministrator(Req(GWOperationKindTrash, src, nil, @[ @"tree" ]), queue.trash) ==
           nil,
       "a move on one volume does not need the tree")
  END_SET("the permission scan (S-OPS-012)")

  START_SET("the question (S-OPS-012)")
  AuthDelegate *refuser = [[AuthDelegate new] autorelease];
  op = RunRequest(queue, Req(GWOperationKindTrash, locked, nil, @[ @"c.txt" ]), refuser, NULL);
  PASS([refuser.askedPath isEqual:P(locked, @"c.txt")], "the user is asked, naming the item")
  PASS(op.state == GWOperationStateDone && refuser.startCount == 0 && Exists(P(locked, @"c.txt")),
       "Cancel ends the operation with nothing done")
  AuthDelegate *granter = [[AuthDelegate new] autorelease];
  granter.authenticate = YES;
  op = RunRequest(queue, Req(GWOperationKindTrash, locked, nil, @[ @"c.txt" ]), granter, NULL);
  PASS(granter.askedPath != nil && [granter.errors count] == 1,
       "Authenticate runs it on the other side, whose item errors come back")
  PASS([op.skippedPaths isEqual:@[ P(locked, @"c.txt") ]] && Exists(P(locked, @"c.txt")),
       "and what it skipped")
  ScriptedDelegate *headless = [[ScriptedDelegate new] autorelease];
  op = RunRequest(queue, Req(GWOperationKindTrash, locked, nil, @[ @"c.txt" ]), headless, NULL);
  PASS(op.state == GWOperationStateDone && [op.skippedPaths count] == 1,
       "a caller that cannot ask runs it as the user")
  END_SET("the question (S-OPS-012)")

  START_SET("a read-only volume (S-OPS-012)")
  BOOL (^kept)(NSString *) = [[queue.readOnlyVolume copy] autorelease];
  queue.readOnlyVolume = ^(NSString *path) {
    return [path isEqual:src];
  };
  NSError *refused = nil;
  PASS([queue addRequest:Req(GWOperationKindTrash, src, nil, @[ @"a.txt", @"b.txt" ])
                delegate:delegate
                   error:&refused] == nil &&
           [refused code] == GWOperationErrorReadOnlyVolume &&
           [[[refused userInfo] objectForKey:GWOperationErrorPathKey] isEqual:src],
       "Move to Trash is refused once, up front, naming the volume")
  queue.readOnlyVolume = kept;
  END_SET("a read-only volume (S-OPS-012)")

  START_SET("the command (S-OPS-012)")
  /* The elevation tool clears LD_LIBRARY_PATH: the command names the
   * folders of the libraries this process runs with, its GWCore first. */
  NSArray *side = GWAdministratorSideCommand(tool);
  Dl_info core;
  NSString *coreFolder = nil;
  if (dladdr(dlsym(RTLD_DEFAULT, "GWAdministratorMain"), &core) != 0 && core.dli_fname != NULL) {
    coreFolder = [[NSString stringWithUTF8String:core.dli_fname] stringByDeletingLastPathComponent];
  }
  NSString *libraryArgument = [side count] == 4 ? [side objectAtIndex:1] : @"";
  NSArray *folders =
      [libraryArgument hasPrefix:@"LD_LIBRARY_PATH="]
          ? [[libraryArgument substringFromIndex:16] componentsSeparatedByString:@":"]
          : @[];
  PASS([side count] == 4 && [[side firstObject] isEqual:@"/usr/bin/env"] &&
           [[side objectAtIndex:2] isEqual:tool] &&
           [[side lastObject] isEqual:[NSString stringWithUTF8String:GWFileOperationHelperFlag]],
       "the side starts through env(1) with the executable and the helper flag")
  PASS(coreFolder != nil && [[folders firstObject] isEqual:coreFolder],
       "it names the folder GWCore was loaded from first (%s)", [libraryArgument UTF8String])
  NSArray *elevated = GWAdministratorCommand(tool);
  PASS(geteuid() == 0 || GWElevationToolPath() == nil ||
           ([[elevated objectAtIndex:1] isEqual:@"-A"] &&
            [[elevated subarrayWithRange:NSMakeRange(2, [elevated count] - 2)] isEqual:side]),
       "the elevation tool with its password prompt runs that command")
  PASS_EQUAL(GWAdministratorSideCommandWithArguments(tool, @[ @"--x", @"1" ]),
             ([[side subarrayWithRange:NSMakeRange(0, 3)]
                 arrayByAddingObjectsFromArray:@[ @"--x", @"1" ]]),
             "another helper of the application starts the same way, with its own arguments")
  PASS(GWElevatedEndForExitStatus(0) == GWElevatedEndDone &&
           GWElevatedEndForExitStatus(1) == GWElevatedEndRefused &&
           GWElevatedEndForExitStatus(GWElevatedHelperFailedStatus) == GWElevatedEndFailed &&
           GWElevatedEndForExitStatus(127) == GWElevatedEndFailed,
       "status 1 is the refusal of the elevation tool, any other but 0 a failure")
  END_SET("the command (S-OPS-012)")

  START_SET("who the password window names")
  NSArray *named = [command arrayByAddingObject:@"--ready-then-name-requester"];
  NSError *failure = nil;
  setenv("ASKPASS_REQUESTER", "Workspace", 1);
  GWRunAsAdministrator(named, Req(GWOperationKindCopy, src, dst, @[ @"a.txt" ]), queue.trash.path,
                       nil, &failure);
  unsetenv("ASKPASS_REQUESTER");
  PASS([[failure localizedDescription] rangeOfString:@"asked by Workspace"].length > 0,
       "the elevation is told who asks (%s)", [[failure localizedDescription] UTF8String])
  END_SET("who the password window names")

  START_SET("the run on the other side")
  op = RunAs(queue, Req(GWOperationKindCopy, src, dst, @[ @"a.txt", @"f" ]), delegate);
  if (op.error != nil) {
    /* What the other side said is the only trace of why it failed. */
    NSLog(@"the other side failed: %@", op.error);
  }
  PASS(op.state == GWOperationStateDone && delegate.finishCount == 1 &&
           [ReadText(P(P(dst, @"f"), @"inner.txt")) isEqual:@"inner"],
       "a copy runs there to its end")
  PASS([op.completedItems count] == 2 &&
           [[[op.completedItems lastObject] toPath] isEqual:P(dst, @"f")] &&
           [[op.completedItems lastObject] identity] != nil,
       "its items come back with their identities")
  PASS([[op.status objectForKey:GWOperationProgressKey] doubleValue] == 1,
       "the progress ends complete")
  [delegate.conflictAnswers addObject:Answer(GWConflictChoiceKeepBoth, NO)];
  op = RunAs(queue, Req(GWOperationKindCopy, src, dst, @[ @"a.txt" ]), delegate);
  PASS([delegate.conflicts count] == 1 &&
           [(GWOperationConflict *)[delegate.conflicts firstObject] type] == GWConflictTypeFiles &&
           Exists(P(dst, @"a copy.txt")),
       "a name clash is asked here and answered there")
  op = RunAs(queue, Req(GWOperationKindTrash, src, nil, @[ @"b.txt" ]), delegate);
  PASS(Exists(P(queue.trash.path, @"b.txt")) &&
           [[queue.trash originalPathForName:@"b.txt"] isEqual:P(src, @"b.txt")],
       "a trash records its origins on this side")
  NSString *link = P(root, @"link");
  symlink([src fileSystemRepresentation], [link fileSystemRepresentation]);
  MakeFolder(root, @"dst2");
  op = RunAs(queue, Req(GWOperationKindCopy, link, P(root, @"dst2"), @[ @"f" ]), delegate);
  PASS([[[op.completedItems firstObject] fromPath] isEqual:P(link, @"f")],
       "paths come back as the request named them")
  END_SET("the run on the other side")

  START_SET("an administrator run that ends early (S-OPS-013)")
  queue.administratorCommand = @[ @"/bin/sh", @"-c", @"echo 'no password' >&2; exit 1" ];
  op = RunAs(queue, Req(GWOperationKindCopy, src, dst, @[ @"a.txt" ]), delegate);
  PASS(op.state == GWOperationStateFailed &&
           [op.error code] == GWOperationErrorAdministratorRefused,
       "a refused password ends it as refused")
  PASS([[op.error localizedDescription] isEqual:@"no password"],
       "Q-A-0338 the elevation tool's own error text is kept for the user")
  queue.administratorCommand =
      @[ @"/bin/sh", @"-c", @"echo 'side: error while loading shared libraries' >&2; exit 127" ];
  op = RunAs(queue, Req(GWOperationKindCopy, src, dst, @[ @"a.txt" ]), delegate);
  PASS([op.error code] == GWOperationErrorAdministratorEnded &&
           [[op.error localizedDescription] isEqual:@"side: error while loading shared libraries"],
       "a side that could not start after the password was given is no refusal: the user "
       "hears why")
  queue.administratorCommand = [command arrayByAddingObject:@"--ready-then-fail"];
  op = RunAs(queue, Req(GWOperationKindCopy, src, dst, @[ @"a.txt" ]), delegate);
  PASS([op.error code] == GWOperationErrorAdministratorEnded &&
           [[op.error localizedDescription] isEqual:@"the disk caught fire"],
       "a side that ended early reports what it wrote")
  queue.administratorCommand = [command arrayByAddingObject:@"--ready-then-ask-unknown-kind"];
  NSUInteger askedBefore = [delegate.conflicts count];
  op = RunAs(queue, Req(GWOperationKindCopy, src, dst, @[ @"a.txt" ]), delegate);
  PASS([delegate.conflicts count] == askedBefore,
       "Q-A-0339 a conflict kind outside the known range is not put to the user")
  NSString *stopAnswer = [NSString stringWithFormat:@"answer %ld", (long)GWConflictChoiceStop];
  PASS([[op.error localizedDescription] isEqual:stopAnswer], "and is answered with Stop")
  queue.administratorCommand = [command arrayByAddingObject:@"--ready-then-quit"];
  op = RunAs(queue, Req(GWOperationKindCopy, src, dst, @[ @"a.txt" ]), delegate);
  PASS([[op.error localizedDescription]
           isEqual:@"The operation as administrator ended unexpectedly."],
       "or says that it ended unexpectedly")
  END_SET("an administrator run that ends early (S-OPS-013)")

  chmod([locked fileSystemRepresentation], 0755);
  chmod([P(P(src, @"tree"), @"fixed") fileSystemRepresentation], 0755);
  RemoveFolder(root);
  [pool release];
  return 0;
}
