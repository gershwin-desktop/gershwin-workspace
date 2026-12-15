/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_CloudContextMenu.m - the Cloud submenu appears once Cloud Storage is
 * turned on and offers what is set up.  Opening and uploading mount the
 * storage (showing in the progress panel meanwhile); an upload is then
 * Workspace's own Copy into it.  Disconnecting, adding and removing go
 * through the daemon, a mock here. */

#include "../../CloudContextMenu/CloudContextMenu.m"
#import "CloudFakeRclone.h"
#import "CloudMockRC.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

@interface TCloudMenu : CloudContextMenu {
@public
  NSMutableArray *copies;
  NSMutableArray *errors;
  NSMutableArray *opened;
  NSMutableArray *failedChecks;
  NSMutableArray *links;
  NSString *rclone;
}
@end

@implementation TCloudMenu
- (void)copyFiles:(NSArray *)names from:(NSString *)source to:(NSString *)folder
{
  [copies addObject:[NSArray arrayWithObjects:names, source, folder, nil]];
}
- (void)reportError:(NSString *)message title:(NSString *)title
{
  [errors addObject:[NSString stringWithFormat:@"%@: %@", title, message]];
}
- (void)openFolder:(NSString *)path
{
  [opened addObject:path];
}
- (void)checkFailed:(NSArray *)nameAndReason
{
  [failedChecks addObject:nameAndReason];
}
- (void)openLink:(NSURL *)link
{
  [links addObject:link];
}
- (NSString *)rclonePath
{
  return rclone;
}
@end

static NSDictionary *Obj(id firstValue, ...)
{
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  va_list ap;
  id value = firstValue;

  va_start(ap, firstValue);
  while (value != nil) {
    [d setObject:value forKey:va_arg(ap, id)];
    value = va_arg(ap, id);
  }
  va_end(ap);
  return d;
}

/* Runs the run loop until the array has count entries, for at most 5 s. */
static BOOL WaitForCount(NSArray *array, NSUInteger count)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5.0];

  while ([array count] < count && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
  return [array count] >= count;
}

/* Runs the run loop until the mock got count calls to path, for at most 5 s. */
static BOOL WaitForCalls(CloudMockRC *rc, NSString *path, NSUInteger count)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5.0];

  while ([[rc callsTo:path] count] < count && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
  return [[rc callsTo:path] count] >= count;
}

/* Runs the run loop until the progress panel has no rows, for at most 5 s. */
static BOOL WaitForNoRows(void)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5.0];

  while ([[[GWProgressPanel sharedPanel] rows] count] > 0 && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
  return [[[GWProgressPanel sharedPanel] rows] count] == 0;
}

static NSArray *Titles(NSMenu *menu)
{
  NSMutableArray *titles = [NSMutableArray array];
  NSInteger i;

  for (i = 0; i < [menu numberOfItems]; i++) {
    NSMenuItem *item = (NSMenuItem *)[menu itemAtIndex:i];

    [titles addObject:[item isSeparatorItem] ? @"-" : [item title]];
  }
  return titles;
}

static NSMenu *Submenu(NSMenu *menu, NSString *title)
{
  NSInteger index = [menu indexOfItemWithTitle:title];

  return index < 0 ? nil : [(NSMenuItem *)[menu itemAtIndex:index] submenu];
}

static NSMenu *CloudMenu(TCloudMenu *cloud, NSArray *nodes)
{
  NSMenu *menu = [[[NSMenu alloc] initWithTitle:@"Context"] autorelease];

  [cloud extensionAppendToContextMenu:menu forNodes:nodes];
  return Submenu(menu, @"Cloud");
}

static NSArray *A(id first, ...)
{
  NSMutableArray *a = [NSMutableArray array];
  va_list ap;
  id value;

  va_start(ap, first);
  for (value = first; value != nil; value = va_arg(ap, id)) {
    [a addObject:value];
  }
  va_end(ap);
  return a;
}

/* A view with the rows of the Add Storage dialog that change with the
 * kind, as the dialog tags them. */
static NSView *KindRowsView(void)
{
  NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)] autorelease];
  int tag;

  for (tag = CloudFieldServerTag; tag <= CloudFieldPasswordTag; tag++) {
    NSTextField *label = [[[NSTextField alloc] initWithFrame:NSZeroRect] autorelease];
    NSTextField *field = [[[NSTextField alloc] initWithFrame:NSZeroRect] autorelease];

    [label setTag:CloudLabelTagOffset + tag];
    [field setTag:tag];
    [view addSubview:label];
    [view addSubview:field];
  }
  {
    NSTextField *note = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 10, 40)] autorelease];

    [note setTag:CloudSignInNoteTag];
    [view addSubview:note];
  }
  return view;
}

/* Whether the row of tag is shown, on row of the dialog. */
static BOOL ShownOnRow(NSView *view, int tag, int row)
{
  NSView *field = [view viewWithTag:tag];
  NSView *label = [view viewWithTag:CloudLabelTagOffset + tag];

  return ![field isHidden] && ![label isHidden] && [field frame].origin.y == CloudDialogRowY(row) &&
         [label frame].origin.y == CloudDialogRowY(row) - 2.0;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_CloudContextMenu-%d", getpid()]];
  NSString *settingsPath = [dir stringByAppendingPathComponent:@"gershwin-rc.plist"];
  NSString *cloudFolder = [dir stringByAppendingPathComponent:@"Cloud"];
  NSString *file = [dir stringByAppendingPathComponent:@"report.txt"];
  CloudMockRC *rc = [[CloudMockRC alloc] initWithUser:@"gershwin" password:@"pw"];
  NSArray *nodes;
  TCloudMenu *cloud;
  NSMenu *menu;
  NSMenuItem *item;

  [NSApplication sharedApplication];
  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  [@"x" writeToFile:file atomically:NO];
  nodes = [NSArray arrayWithObject:[FSNode nodeWithPath:file]];

  cloud = [[TCloudMenu alloc] initWithSettingsPath:settingsPath cloudFolder:cloudFolder];
  cloud->copies = [NSMutableArray new];
  cloud->errors = [NSMutableArray new];
  cloud->opened = [NSMutableArray new];
  cloud->failedChecks = [NSMutableArray new];
  cloud->links = [NSMutableArray new];

  /* The rows of the Add Storage dialog. */
  {
    NSView *view = KindRowsView();
    NSView *note = [view viewWithTag:CloudSignInNoteTag];

    CloudLayOutKindRows(view, CloudStorageMega);
    PASS([[view viewWithTag:CloudFieldServerTag] isHidden] &&
             ShownOnRow(view, CloudFieldUserTag, 2) && ShownOnRow(view, CloudFieldPasswordTag, 3) &&
             [[[view viewWithTag:CloudLabelTagOffset + CloudFieldUserTag] stringValue]
                 isEqual:@"Email:"] &&
             [note isHidden],
         "a kind without a server field shows its fields right under the kind, with no gap");
    CloudLayOutKindRows(view, CloudStorageWebDAV);
    PASS(ShownOnRow(view, CloudFieldServerTag, 2) && ShownOnRow(view, CloudFieldUserTag, 3) &&
             ShownOnRow(view, CloudFieldPasswordTag, 4) && [note isHidden],
         "a kind with all fields shows each on its own row");
    CloudLayOutKindRows(view, CloudStorageZoho);
    PASS(ShownOnRow(view, CloudFieldServerTag, 2) &&
             [[view viewWithTag:CloudFieldUserTag] isHidden] &&
             [[view viewWithTag:CloudFieldPasswordTag] isHidden] && ![note isHidden] &&
             NSMaxY([note frame]) == CloudDialogRowY(3) + METRICS_TEXT_INPUT_FIELD_HEIGHT,
         "a kind signed in to shows the sign-in note on the row after its fields");
    CloudLayOutKindRows(view, CloudStorageGoogleDrive);
    PASS([[view viewWithTag:CloudFieldServerTag] isHidden] && ![note isHidden] &&
             NSMaxY([note frame]) == CloudDialogRowY(2) + METRICS_TEXT_INPUT_FIELD_HEIGHT,
         "a kind without fields shows the note right under the kind");
  }

  /* Off. */
  PASS(![cloud extensionCanHandleNodes:nodes], "with Cloud Storage turned off there is no menu");
  PASS(CloudMenu(cloud, nodes) == nil, "and nothing is added to the context menu");

  /* On, but the daemon is not there. */
  [Obj([[rc url] absoluteString], @"URL", @"gershwin", @"User", @"pw", @"Password", nil)
      writeToFile:settingsPath
       atomically:YES];
  PASS([cloud extensionCanHandleNodes:nodes], "turned on, the context menu gets a Cloud submenu");
  menu = CloudMenu(cloud, nodes);
  PASS([Titles(menu) isEqual:A(@"Cloud Storage Is Not Running", nil)],
       "which says so when the daemon does not answer");

  /* Nothing set up yet. */
  [rc replyTo:@"rc/noop" status:200 json:[NSDictionary dictionary]];
  [rc replyTo:@"config/listremotes" status:200 json:Obj([NSArray array], @"remotes", nil)];
  [rc replyTo:@"mount/listmounts" status:200 json:Obj([NSArray array], @"mountPoints", nil)];
  [rc replyTo:@"config/get" status:200 json:Obj(@"webdav", @"type", nil)];
  menu = CloudMenu(cloud, nodes);
  PASS([Titles(menu) isEqual:A(@"No Cloud Storage Added", @"-", @"Add Storage...", nil)],
       "with nothing set up it offers to add a storage");
  PASS(![(NSMenuItem *)[menu itemAtIndex:0] isEnabled] &&
           [(NSMenuItem *)[menu itemAtIndex:2] isEnabled],
       "the explanation cannot be chosen, the command can");

  /* Two storages, one mounted. */
  [rc replyTo:@"config/listremotes"
       status:200
         json:Obj(A(@"Work", @"Backup", nil), @"remotes", nil)];
  [rc replyTo:@"mount/listmounts"
       status:200
         json:Obj(A(Obj(@"Work:", @"Fs", @"/m/Work", @"MountPoint", nil), nil), @"mountPoints",
                  nil)];
  menu = CloudMenu(cloud, nodes);
  PASS([Titles(menu) isEqual:A(@"Upload To", @"Open", @"Disconnect", @"-", @"Add Storage...",
                               @"Remove Storage", nil)],
       "with storages it uploads, opens, disconnects, adds and removes");
  PASS([Titles(Submenu(menu, @"Upload To")) isEqual:A(@"Backup", @"Work", nil)] &&
           [Titles(Submenu(menu, @"Open")) isEqual:A(@"Backup", @"Work", nil)] &&
           [Titles(Submenu(menu, @"Remove Storage")) isEqual:A(@"Backup", @"Work", nil)],
       "each storage by name, in order");
  PASS([(NSMenuItem *)[Submenu(menu, @"Open") itemAtIndex:1] state] == NSOnState &&
           [(NSMenuItem *)[Submenu(menu, @"Open") itemAtIndex:0] state] == NSOffState,
       "a storage that is open is checked");
  PASS([Titles(Submenu(menu, @"Disconnect")) isEqual:A(@"Work", nil)],
       "only an open storage can be disconnected");

  /* Upload. */
  [rc replyTo:@"mount/mount" status:200 json:[NSDictionary dictionary]];
  item = (NSMenuItem *)[Submenu(menu, @"Upload To") itemAtIndex:0];
  [cloud performSelector:[item action] withObject:item];
  PASS([[[GWProgressPanel sharedPanel] rows] count] == 1 &&
           [[(GWProgressRow *)[[[GWProgressPanel sharedPanel] rows] lastObject] title]
               isEqual:@"Connecting to Backup"],
       "choosing a storage under Upload To shows the connection in the progress panel");
  PASS(WaitForCount(cloud->copies, 1) &&
           ([[cloud->copies lastObject]
               isEqual:A(A(@"report.txt", nil), dir,
                         [cloudFolder stringByAppendingPathComponent:@"Backup"], nil)]),
       "and then copies the selection into the storage, mounted under the Cloud folder");
  PASS([[[GWProgressPanel sharedPanel] rows] count] == 0, "the connection row is gone then");
  PASS([[[[[rc callsTo:@"mount/mount"] lastObject] objectForKey:@"params"] objectForKey:@"fs"]
           isEqual:@"Backup:"] &&
           [fm fileExistsAtPath:[cloudFolder stringByAppendingPathComponent:@"Backup"]],
       "on a folder made for it");

  [rc forgetCalls];
  [fm createDirectoryAtPath:[dir stringByAppendingPathComponent:@"Other"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  [cloud uploadPaths:A(file, [dir stringByAppendingPathComponent:@"Other/a"],
                       [dir stringByAppendingPathComponent:@"Other/b"], nil)
            toRemote:@"Work"];
  PASS(WaitForCount(cloud->copies, 3) && [[rc callsTo:@"mount/mount"] count] == 0,
       "a storage that is open already is copied to where it is mounted");
  PASS(([[cloud->copies objectAtIndex:1] isEqual:A(A(@"report.txt", nil), dir, @"/m/Work", nil)]) &&
           ([[cloud->copies objectAtIndex:2]
               isEqual:A(A(@"a", @"b", nil), [dir stringByAppendingPathComponent:@"Other"],
                         @"/m/Work", nil)]),
       "one copy for each folder the items come from");

  /* Open. */
  [cloud openRemote:@"Work"];
  PASS(WaitForCount(cloud->opened, 1) && [[cloud->opened lastObject] isEqual:@"/m/Work"],
       "opening an open storage shows its folder");
  [cloud openRemote:@"Backup"];
  PASS(WaitForCount(cloud->opened, 2) &&
           [[cloud->opened lastObject]
               isEqual:[cloudFolder stringByAppendingPathComponent:@"Backup"]],
       "opening one that is not open mounts it and shows it");
  [rc replyTo:@"mount/mount" status:500 json:Obj(@"fusermount: not found", @"error", nil)];
  [cloud uploadPaths:A(file, nil) toRemote:@"Backup"];
  PASS(WaitForCount(cloud->errors, 1) &&
           [[cloud->errors lastObject]
               isEqual:@"Could not connect to Backup: fusermount: not found"] &&
           [cloud->copies count] == 3 && [[[GWProgressPanel sharedPanel] rows] count] == 0,
       "a mount that fails says why, copies nothing and leaves no row behind");

  /* Disconnect. */
  [rc replyTo:@"mount/listmounts"
       status:200
         json:Obj(A(Obj(@"Backup:", @"Fs", [cloudFolder stringByAppendingPathComponent:@"Backup"],
                        @"MountPoint", nil),
                    nil),
                  @"mountPoints", nil)];
  [rc replyTo:@"mount/unmount" status:200 json:[NSDictionary dictionary]];
  [rc forgetCalls];
  [cloud disconnectRemote:@"Backup"];
  {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5.0];

    while ([fm fileExistsAtPath:[cloudFolder stringByAppendingPathComponent:@"Backup"]] &&
           [limit timeIntervalSinceNow] > 0) {
      [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
  }
  PASS([[rc callsTo:@"mount/unmount"] count] == 1 &&
           ![fm fileExistsAtPath:[cloudFolder stringByAppendingPathComponent:@"Backup"]],
       "disconnecting unmounts the storage and removes the folder made for it");

  /* Add. */
  [rc replyTo:@"config/create" status:200 json:[NSDictionary dictionary]];
  [rc replyTo:@"operations/list" status:200 json:Obj([NSArray array], @"list", nil)];
  PASS([cloud addRemote:@"Home"
                   kind:CloudStorageWebDAV
                 server:@"dav.example.org"
                   user:@"u"
               password:@"p"] == nil,
       "a new storage is added");
  {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:1.0];

    while ([[rc callsTo:@"operations/list"] count] == 0 && [limit timeIntervalSinceNow] > 0) {
      [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
  }
  PASS([[rc callsTo:@"operations/list"] count] == 1 && [cloud->failedChecks count] == 0,
       "it is checked, and a reachable one needs no word");
  [rc replyTo:@"operations/list" status:500 json:Obj(@"connection refused", @"error", nil)];
  PASS([cloud addRemote:@"Office" kind:CloudStorageSFTP server:@"office" user:@"u"
               password:@"p"] == nil,
       "a storage that cannot be reached is added at first");
  PASS(WaitForCount(cloud->failedChecks, 1) &&
           [[cloud->failedChecks lastObject] isEqual:A(@"Office", @"connection refused", nil)],
       "and then the user is asked about it, with the reason");
  PASS([[cloud addRemote:@"Work" kind:CloudStorageSFTP server:@"x" user:nil
                password:nil] rangeOfString:@"already"]
               .location != NSNotFound,
       "adding one whose name is taken says so");

  /* Signing in. */
  [rc replyTo:@"config/create" status:200 json:[NSDictionary dictionary]];
  [rc replyTo:@"operations/list" status:200 json:Obj([NSArray array], @"list", nil)];
  [rc forgetCalls];
  cloud->rclone = [CloudFakeRclone(dir, Obj(@"tok", @"token", nil)) retain];
  PASS([cloud signInAndAddRemote:@"Drive" kind:CloudStorageGoogleDrive server:nil] == nil,
       "signing in to a new storage starts");
  PASS([[[GWProgressPanel sharedPanel] rows] count] == 1 &&
           [[(GWProgressRow *)[[[GWProgressPanel sharedPanel] rows] lastObject] title]
               isEqual:@"Signing in to Drive"],
       "and shows in the progress panel");
  PASS(WaitForCount(cloud->links, 1) &&
           [[cloud->links lastObject] isEqual:[NSURL URLWithString:CloudFakeRcloneLink]],
       "the sign-in page is opened in the web browser");
  PASS(WaitForCalls(rc, @"config/create", 1) &&
           [[[[[[rc callsTo:@"config/create"] lastObject] objectForKey:@"params"]
               objectForKey:@"parameters"] objectForKey:@"token"] isEqual:@"tok"],
       "the storage is set up with what the sign-in gave");
  PASS(WaitForNoRows() && WaitForCalls(rc, @"operations/list", 1) && [cloud->errors count] == 1,
       "then the row goes and the storage is checked");
  PASS([[cloud signInAndAddRemote:@"Work" kind:CloudStorageGoogleDrive
                           server:nil] rangeOfString:@"already"]
                   .location != NSNotFound &&
           [[[GWProgressPanel sharedPanel] rows] count] == 0,
       "a name that is taken is refused before the browser opens");
  PASS([[cloud signInAndAddRemote:@"Zoho" kind:CloudStorageZoho
                           server:@" "] isEqual:@"Fill in the region field."] &&
           [[[GWProgressPanel sharedPanel] rows] count] == 0 && [cloud->links count] == 1,
       "a missing field is reported before the browser opens");

  [rc forgetCalls];
  [@"" writeToFile:[dir stringByAppendingPathComponent:@"hang"] atomically:NO];
  [cloud signInAndAddRemote:@"Mine" kind:CloudStorageGoogleDrive server:nil];
  WaitForCount(cloud->links, 2);
  [cloud
      progressRowDidRequestStop:(GWProgressRow *)[[[GWProgressPanel sharedPanel] rows] lastObject]];
  PASS(WaitForNoRows() && [cloud->errors count] == 1 && [[rc callsTo:@"config/create"] count] == 0,
       "Stop ends a sign-in quietly, and nothing is set up");
  [fm removeItemAtPath:[dir stringByAppendingPathComponent:@"hang"] error:NULL];

  [@"" writeToFile:[dir stringByAppendingPathComponent:@"fail"] atomically:NO];
  [cloud signInAndAddRemote:@"Mine" kind:CloudStorageGoogleDrive server:nil];
  PASS(WaitForCount(cloud->errors, 2) &&
           [[cloud->errors lastObject]
               isEqual:@"Could not sign in to Mine: Failed to authorize: access denied"] &&
           WaitForNoRows(),
       "a failed sign-in says why");
  [fm removeItemAtPath:[dir stringByAppendingPathComponent:@"fail"] error:NULL];

  /* Off again. */
  [fm removeItemAtPath:settingsPath error:NULL];
  PASS(![cloud extensionCanHandleNodes:nodes] && CloudMenu(cloud, nodes) == nil,
       "turned off again, the menu is gone at once");

  [rc stop];
  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
