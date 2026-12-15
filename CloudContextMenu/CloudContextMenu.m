/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "CloudContextMenu.h"
#import "AppearanceMetrics.h"
#import "GWToolPath.h"

/* Workspace, the application delegate, opens viewers and web pages and
 * runs file operations with its progress, conflict and error panels. */
@protocol CloudWorkspaceFileOperations
- (void)newViewerAtPath:(NSString *)path;
- (BOOL)openURL:(NSURL *)url;
- (BOOL)performFileOperation:(NSString *)operation
                      source:(NSString *)source
                 destination:(NSString *)destination
                       files:(NSArray *)files
                         tag:(NSInteger *)tag;
@end

/* The daemon takes a moment to listen after it was started; a second start
 * within this time would only find the port taken. */
static const NSTimeInterval CloudDaemonRestartInterval = 30.0;

/* Tags of the rows of the Add Storage dialog that change with the kind. */
enum {
  CloudFieldServerTag = 2,
  CloudFieldUserTag = 3,
  CloudFieldPasswordTag = 4,
  CloudLabelTagOffset = 10,
  CloudSignInNoteTag = 20
};

/* Removes a folder made for a mount, but only while it is empty: with the
 * storage still mounted on it, the files there are the storage's. */
static void CloudRemoveEmptyFolder(NSString *folder)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSArray *contents = [fm contentsOfDirectoryAtPath:folder error:NULL];

  if (contents != nil && [contents count] == 0) {
    [fm removeItemAtPath:folder error:NULL];
  }
}

@implementation CloudContextMenu

- (instancetype)init
{
  return [self initWithSettingsPath:[CloudRCClient defaultSettingsPath]
                        cloudFolder:[NSHomeDirectory() stringByAppendingPathComponent:@"Cloud"]];
}

- (instancetype)initWithSettingsPath:(NSString *)settingsPath cloudFolder:(NSString *)cloudFolder
{
  self = [super init];
  if (self != nil) {
    _settingsPath = [settingsPath copy];
    _cloudFolder = [cloudFolder copy];
    _signIns = [NSMutableArray new];
    /* Workspace loads its extensions once, at login: the moment the daemon
     * has to come back if Cloud Storage was left turned on. */
    [self startDaemonIfNeeded];
  }
  return self;
}

- (void)dealloc
{
  [_settingsPath release];
  [_cloudFolder release];
  [_lastDaemonStart release];
  [_signIns release];
  [super dealloc];
}

- (CloudRCClient *)client
{
  return [CloudRCClient clientWithSettingsAtPath:_settingsPath];
}

- (NSString *)folderForRemote:(NSString *)remote
{
  return [_cloudFolder stringByAppendingPathComponent:remote];
}

#pragma mark - Daemon

- (BOOL)startDaemonIfNeeded
{
  NSDictionary *settings = [NSDictionary dictionaryWithContentsOfFile:_settingsPath];
  CloudRCClient *client = [self client];
  NSURL *url = [client baseURL];
  NSString *rclone;
  NSString *logFolder;
  NSMutableDictionary *environment;
  NSTask *task;

  if (client == nil || [url port] == nil || [client isRunning]) {
    return NO;
  }
  if (_lastDaemonStart != nil &&
      -[_lastDaemonStart timeIntervalSinceNow] < CloudDaemonRestartInterval) {
    return NO;
  }
  rclone = [self rclonePath];
  if (rclone == nil) {
    return NO;
  }

  logFolder = [NSHomeDirectory() stringByAppendingPathComponent:@".cache/rclone"];
  [[NSFileManager defaultManager] createDirectoryAtPath:logFolder
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  /* Through the environment, the password does not show in the process
   * list as an argument would. */
  environment = [[[[NSProcessInfo processInfo] environment] mutableCopy] autorelease];
  [environment setObject:[settings objectForKey:CloudRCSettingsUserKey] forKey:@"RCLONE_RC_USER"];
  [environment setObject:[settings objectForKey:CloudRCSettingsPasswordKey]
                  forKey:@"RCLONE_RC_PASS"];

  task = [[NSTask new] autorelease];
  [task setLaunchPath:rclone];
  [task setArguments:[NSArray
                         arrayWithObjects:@"rcd", @"--rc-addr",
                                          [NSString
                                              stringWithFormat:@"%@:%@", [url host], [url port]],
                                          @"--log-file",
                                          [logFolder
                                              stringByAppendingPathComponent:@"gershwin-rcd.log"],
                                          nil]];
  [task setEnvironment:environment];
  [task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
  [task setStandardOutput:[NSFileHandle fileHandleWithNullDevice]];
  [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
  NS_DURING
  {
    [task launch];
  }
  NS_HANDLER
  {
    NSLog(@"CloudContextMenu: could not start %@: %@", rclone, localException);
    return NO;
  }
  NS_ENDHANDLER

  [_lastDaemonStart release];
  _lastDaemonStart = [NSDate new];
  return YES;
}

#pragma mark - Context menu

- (BOOL)extensionCanHandleNodes:(NSArray *)nodes
{
  return [nodes count] > 0 && [self client] != nil;
}

- (NSMenuItem *)addItem:(NSString *)title action:(SEL)action object:(id)object toMenu:(NSMenu *)menu
{
  NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle:title action:action keyEquivalent:@""];

  [item setTarget:self];
  [item setRepresentedObject:object];
  [item setEnabled:action != NULL];
  return item;
}

- (NSMenu *)addSubmenu:(NSString *)title toMenu:(NSMenu *)menu
{
  NSMenuItem *item = (NSMenuItem *)[menu addItemWithTitle:title action:NULL keyEquivalent:@""];
  NSMenu *submenu = [[[NSMenu alloc] initWithTitle:title] autorelease];

  [item setSubmenu:submenu];
  return submenu;
}

/* The menu asks the daemon on this computer what is set up; it answers in
 * milliseconds, so this is done while the menu is built. */
- (void)extensionAppendToContextMenu:(NSMenu *)menu forNodes:(NSArray *)nodes
{
  CloudRCClient *client = [self client];
  NSMenu *cloudMenu;
  NSArray *remotes = nil;
  NSDictionary *mounts = nil;
  NSError *error = nil;
  NSMutableArray *paths = [NSMutableArray array];
  NSEnumerator *e;
  FSNode *node;
  NSString *remote;

  if (client == nil) {
    return;
  }
  [menu addItem:[NSMenuItem separatorItem]];
  cloudMenu = [self addSubmenu:@"Cloud" toMenu:menu];

  if (![client isRunning]) {
    [self startDaemonIfNeeded];
    [self addItem:@"Cloud Storage Is Not Running" action:NULL object:nil toMenu:cloudMenu];
    return;
  }
  remotes = [client remotes:&error];
  if (remotes != nil) {
    mounts = [client mounts:&error];
  }
  if (remotes == nil || mounts == nil) {
    [self addItem:[error localizedDescription] action:NULL object:nil toMenu:cloudMenu];
    return;
  }

  e = [nodes objectEnumerator];
  while ((node = [e nextObject]) != nil) {
    if ([node path] != nil) {
      [paths addObject:[node path]];
    }
  }

  if ([remotes count] == 0) {
    [self addItem:@"No Cloud Storage Added" action:NULL object:nil toMenu:cloudMenu];
  }
  else {
    NSMenu *uploadMenu = [self addSubmenu:@"Upload To" toMenu:cloudMenu];
    NSMenu *openMenu = [self addSubmenu:@"Open" toMenu:cloudMenu];

    e = [remotes objectEnumerator];
    while ((remote = [e nextObject]) != nil) {
      NSMenuItem *open;

      [self addItem:remote
             action:@selector(upload:)
             object:[NSDictionary
                        dictionaryWithObjectsAndKeys:remote, @"remote", paths, @"paths", nil]
             toMenu:uploadMenu];
      open = [self addItem:remote action:@selector(open:) object:remote toMenu:openMenu];
      [open setState:[mounts objectForKey:remote] != nil ? NSOnState : NSOffState];
    }
    if ([mounts count] > 0) {
      NSMenu *disconnectMenu = [self addSubmenu:@"Disconnect" toMenu:cloudMenu];

      e = [[[mounts allKeys] sortedArrayUsingSelector:@selector(caseInsensitiveCompare:)]
          objectEnumerator];
      while ((remote = [e nextObject]) != nil) {
        [self addItem:remote action:@selector(disconnect:) object:remote toMenu:disconnectMenu];
      }
    }
  }

  [cloudMenu addItem:[NSMenuItem separatorItem]];
  [self addItem:@"Add Storage..." action:@selector(add:) object:nil toMenu:cloudMenu];
  if ([remotes count] > 0) {
    NSMenu *removeMenu = [self addSubmenu:@"Remove Storage" toMenu:cloudMenu];

    e = [remotes objectEnumerator];
    while ((remote = [e nextObject]) != nil) {
      [self addItem:remote action:@selector(remove:) object:remote toMenu:removeMenu];
    }
  }
}

- (void)upload:(id)sender
{
  NSDictionary *what = [sender representedObject];

  [self uploadPaths:[what objectForKey:@"paths"] toRemote:[what objectForKey:@"remote"]];
}

- (void)open:(id)sender
{
  [self openRemote:[sender representedObject]];
}

- (void)disconnect:(id)sender
{
  [self disconnectRemote:[sender representedObject]];
}

/* Dialogs wait for the context menu to finish tracking: a modal session
 * started from inside that loop can hang GNUstep. */
- (void)add:(id)sender
{
  [self performSelector:@selector(runAddDialog) withObject:nil afterDelay:0.0];
}

- (void)remove:(id)sender
{
  [self performSelector:@selector(confirmRemoval:)
             withObject:[sender representedObject]
             afterDelay:0.0];
}

#pragma mark - Reporting

- (void)reportError:(NSString *)message title:(NSString *)title
{
  /* The message may hold a server's text with a "%" in it: never a format. */
  NSRunAlertPanel(title, @"%@", @"OK", nil, nil, message);
}

- (void)reportErrorPair:(NSArray *)messageAndTitle
{
  [self reportError:[messageAndTitle objectAtIndex:0] title:[messageAndTitle objectAtIndex:1]];
}

- (NSString *)rclonePath
{
  return GWPathOfTool(@"rclone");
}

- (void)openLink:(NSURL *)link
{
  [(id<CloudWorkspaceFileOperations>)[NSApp delegate] openURL:link];
}

- (void)openFolder:(NSString *)path
{
  /* NSWorkspace would hand the folder to the file viewer, which is this
   * very process, and nothing would open. */
  [(id<CloudWorkspaceFileOperations>)[NSApp delegate] newViewerAtPath:path];
}

- (void)copyFiles:(NSArray *)names from:(NSString *)source to:(NSString *)folder
{
  NSInteger tag;

  [(id<CloudWorkspaceFileOperations>)[NSApp delegate] performFileOperation:NSWorkspaceCopyOperation
                                                                    source:source
                                                               destination:folder
                                                                     files:names
                                                                       tag:&tag];
}

#pragma mark - Opening, uploading and disconnecting

- (void)openRemote:(NSString *)remote
{
  [self mountRemote:remote thenCopyPaths:nil];
}

- (void)uploadPaths:(NSArray *)paths toRemote:(NSString *)remote
{
  [self mountRemote:remote thenCopyPaths:paths];
}

/* Reaching the server can take a while, so the mount runs in the
 * background and shows in the progress panel that Copy uses as well. */
- (void)mountRemote:(NSString *)remote thenCopyPaths:(NSArray *)paths
{
  GWProgressRow *row = [[GWProgressPanel sharedPanel] addRowWithDelegate:self];
  NSMutableDictionary *job =
      [NSMutableDictionary dictionaryWithObjectsAndKeys:remote, @"remote", row, @"row", nil];

  [row setTitle:[NSString stringWithFormat:@"Connecting to %@", remote]];
  [row setIndeterminate:YES];
  /* rclone cannot be stopped half way through a mount. */
  [row setStopEnabled:NO];
  if (paths != nil) {
    [job setObject:paths forKey:@"paths"];
  }
  [NSThread detachNewThreadSelector:@selector(mountInBackground:) toTarget:self withObject:job];
}

/* Only sign-in rows can be stopped: rclone cannot be stopped half way
 * through a mount. */
- (void)progressRowDidRequestStop:(GWProgressRow *)row
{
  NSEnumerator *jobEnum = [_signIns objectEnumerator];
  NSDictionary *job;

  while ((job = [jobEnum nextObject]) != nil) {
    if ([job objectForKey:@"row"] == row) {
      [(CloudSignIn *)[job objectForKey:@"signIn"] cancel];
    }
  }
}

- (void)mountInBackground:(NSMutableDictionary *)job
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *remote = [job objectForKey:@"remote"];
  CloudRCClient *client = [self client];
  NSString *folder = [self folderForRemote:remote];
  NSDictionary *mounts = [client mounts:NULL];
  NSError *error = nil;
  BOOL mounted = NO;

  if ([mounts objectForKey:remote] != nil) {
    folder = [mounts objectForKey:remote];
    mounted = YES;
  }
  else if (client != nil) {
    /* rclone mounts on an existing, empty folder only. */
    [[NSFileManager defaultManager] createDirectoryAtPath:folder
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    mounted = [client mountRemote:remote at:folder error:&error];
  }

  if (mounted) {
    [job setObject:folder forKey:@"folder"];
  }
  else {
    [job setObject:error != nil ? [error localizedDescription] : @"Cloud Storage is turned off."
            forKey:@"error"];
  }
  [self performSelectorOnMainThread:@selector(mountDidEnd:) withObject:job waitUntilDone:NO];
  [pool release];
}

- (void)mountDidEnd:(NSDictionary *)job
{
  NSString *folder = [job objectForKey:@"folder"];
  NSArray *paths = [job objectForKey:@"paths"];

  /* The row goes before any alert, so the alert is not shown over a row
   * that still looks busy. */
  [[GWProgressPanel sharedPanel] removeRow:[job objectForKey:@"row"]];
  if (folder == nil) {
    [self reportError:[job objectForKey:@"error"]
                title:[NSString stringWithFormat:@"Could not connect to %@",
                                                 [job objectForKey:@"remote"]]];
  }
  else if (paths == nil) {
    [self openFolder:folder];
  }
  else {
    [self copyPaths:paths into:folder];
  }
}

/* A copy has one source folder; the items of a selection made in a search
 * or on the desktop can come from several. */
- (void)copyPaths:(NSArray *)paths into:(NSString *)folder
{
  NSMutableDictionary *bySource = [NSMutableDictionary dictionary];
  NSMutableArray *sources = [NSMutableArray array];
  NSEnumerator *e = [paths objectEnumerator];
  NSString *path;
  NSString *source;

  while ((path = [e nextObject]) != nil) {
    NSMutableArray *names;

    source = [path stringByDeletingLastPathComponent];
    names = [bySource objectForKey:source];
    if (names == nil) {
      names = [NSMutableArray array];
      [bySource setObject:names forKey:source];
      [sources addObject:source];
    }
    [names addObject:[path lastPathComponent]];
  }
  e = [sources objectEnumerator];
  while ((source = [e nextObject]) != nil) {
    [self copyFiles:[bySource objectForKey:source] from:source to:folder];
  }
}

- (void)disconnectRemote:(NSString *)remote
{
  [NSThread detachNewThreadSelector:@selector(disconnectInBackground:)
                           toTarget:self
                         withObject:remote];
}

- (void)disconnectInBackground:(NSString *)remote
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  CloudRCClient *client = [self client];
  NSError *error = nil;
  NSString *folder = [[client mounts:&error] objectForKey:remote];

  if (folder != nil && [client unmountFolder:folder error:&error]) {
    /* The folder was made for the mount; one that holds anything (the
     * user put the mount elsewhere) is left alone. */
    CloudRemoveEmptyFolder(folder);
  }
  else if (folder != nil || error != nil) {
    [self performSelectorOnMainThread:@selector(reportErrorPair:)
                           withObject:[NSArray
                                          arrayWithObjects:
                                              error != nil ? [error localizedDescription]
                                                           : @"Cloud Storage is turned off.",
                                              [NSString stringWithFormat:@"Could not disconnect %@",
                                                                         remote],
                                              nil]
                        waitUntilDone:NO];
  }
  [pool release];
}

#pragma mark - Adding and removing

- (NSString *)addRemote:(NSString *)name
                   kind:(CloudStorageKind)kind
                 server:(NSString *)server
                   user:(NSString *)user
               password:(NSString *)password
{
  CloudRCClient *client = [self client];
  NSError *error = nil;

  if (client == nil) {
    return @"Cloud Storage is turned off.";
  }
  if (![client addRemote:name kind:kind server:server user:user password:password error:&error]) {
    return [error localizedDescription];
  }
  [NSThread detachNewThreadSelector:@selector(checkInBackground:) toTarget:self withObject:name];
  return nil;
}

- (void)checkInBackground:(NSString *)name
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSError *error = nil;

  if (![[self client] checkRemote:name error:&error]) {
    [self performSelectorOnMainThread:@selector(checkFailed:)
                           withObject:[NSArray
                                          arrayWithObjects:name, [error localizedDescription], nil]
                        waitUntilDone:NO];
  }
  [pool release];
}

/* A storage that cannot be reached is kept only when the user says so:
 * the server may just be offline for now. */
- (void)checkFailed:(NSArray *)nameAndReason
{
  NSString *name = [nameAndReason objectAtIndex:0];
  NSInteger choice =
      NSRunAlertPanel([NSString stringWithFormat:@"Could not connect to %@", name], @"%@",
                      @"Remove", @"Keep", nil, [nameAndReason objectAtIndex:1]);

  if (choice == NSAlertDefaultReturn) {
    [[self client] removeRemote:name error:NULL];
  }
}

- (NSString *)signInAndAddRemote:(NSString *)name
                            kind:(CloudStorageKind)kind
                          server:(NSString *)server
{
  CloudRCClient *client = [self client];
  NSString *rclone = [self rclonePath];
  NSError *error = nil;
  GWProgressRow *row;
  NSMutableDictionary *job;

  if (client == nil) {
    return @"Cloud Storage is turned off.";
  }
  if (rclone == nil) {
    return @"rclone is not installed.";
  }
  /* Before the browser opens: a sign-in is not to be wasted on input that
   * cannot be used. */
  if (![client checkNewRemoteName:name error:&error] || ![client checkServer:server
                                                                      ofKind:kind
                                                                       error:&error]) {
    return [error localizedDescription];
  }

  row = [[GWProgressPanel sharedPanel] addRowWithDelegate:self];
  [row setTitle:[NSString stringWithFormat:@"Signing in to %@", name]];
  [row setStatus:@"Sign in on the page in your web browser."];
  [row setIndeterminate:YES];
  [row setStopEnabled:YES];
  job = [NSMutableDictionary
      dictionaryWithObjectsAndKeys:name, @"name", [NSNumber numberWithInt:kind], @"kind", row,
                                   @"row",
                                   [[[CloudSignIn alloc] initWithRclone:rclone] autorelease],
                                   @"signIn", nil];
  if (server != nil) {
    [job setObject:server forKey:@"server"];
  }
  [_signIns addObject:job];
  [NSThread detachNewThreadSelector:@selector(signInInBackground:) toTarget:self withObject:job];
  return nil;
}

/* On the sign-in's thread. */
- (void)linkArrived:(NSURL *)link
{
  [self performSelectorOnMainThread:@selector(openLink:) withObject:link waitUntilDone:NO];
}

/* The job stays as the main thread made it: Stop reads it there while this
 * runs. What came of the sign-in goes back in an outcome of its own. */
- (void)signInInBackground:(NSDictionary *)job
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSMutableDictionary *outcome = [NSMutableDictionary dictionaryWithObject:job forKey:@"job"];
  CloudStorageKind kind = (CloudStorageKind)[[job objectForKey:@"kind"] intValue];
  NSString *server = [job objectForKey:@"server"];
  NSString *type = nil;
  NSError *error = nil;
  NSDictionary *settings;
  BOOL added = NO;

  settings = [[job objectForKey:@"signIn"]
      settingsForBackend:CloudStorageKindInfoFor(kind)->backend
                  preset:CloudRCRemoteParameters(kind, server, nil, nil, &type)
              linkTarget:self
                selector:@selector(linkArrived:)
                   error:&error];
  if (settings != nil) {
    CloudRCClient *client = [self client];

    added = [client addRemote:[job objectForKey:@"name"]
                         kind:kind
                       server:server
                         user:nil
                     password:nil
                     settings:settings
                        error:&error];
    if (client == nil) {
      error = nil;
    }
  }
  if (!added) {
    if (!([[error domain] isEqual:CloudSignInErrorDomain] &&
          [error code] == CloudSignInCancelled)) {
      [outcome setObject:error != nil ? [error localizedDescription]
                                      : @"Cloud Storage is turned off."
                  forKey:@"error"];
    }
    [outcome setObject:[NSNumber numberWithBool:YES] forKey:@"failed"];
  }
  [self performSelectorOnMainThread:@selector(signInDidEnd:) withObject:outcome waitUntilDone:NO];
  [pool release];
}

- (void)signInDidEnd:(NSDictionary *)outcome
{
  NSDictionary *job = [outcome objectForKey:@"job"];
  NSString *name = [job objectForKey:@"name"];

  [[GWProgressPanel sharedPanel] removeRow:[job objectForKey:@"row"]];
  [_signIns removeObjectIdenticalTo:job];
  if ([outcome objectForKey:@"error"] != nil) {
    [self reportError:[outcome objectForKey:@"error"]
                title:[NSString stringWithFormat:@"Could not sign in to %@", name]];
  }
  else if ([outcome objectForKey:@"failed"] == nil) {
    [NSThread detachNewThreadSelector:@selector(checkInBackground:) toTarget:self withObject:name];
  }
}

- (void)confirmRemoval:(NSString *)name
{
  NSError *error = nil;
  CloudRCClient *client = [self client];
  NSString *folder;

  if (NSRunAlertPanel([NSString stringWithFormat:@"Remove %@?", name],
                      @"Workspace forgets how to reach this storage. "
                      @"The files in it are not deleted.",
                      @"Remove", @"Cancel", nil) != NSAlertDefaultReturn) {
    return;
  }
  folder = [[client mounts:NULL] objectForKey:name];
  if (folder != nil) {
    [client unmountFolder:folder error:NULL];
    CloudRemoveEmptyFolder(folder);
  }
  if (![client removeRemote:name error:&error]) {
    [self reportError:[error localizedDescription]
                title:[NSString stringWithFormat:@"Could not remove %@", name]];
  }
}

- (void)stopModalOK:(id)sender
{
  [NSApp stopModalWithCode:NSAlertDefaultReturn];
}

- (void)stopModalCancel:(id)sender
{
  [NSApp stopModalWithCode:NSAlertAlternateReturn];
}

- (NSTextField *)addLabel:(NSString *)title at:(NSRect)frame toView:(NSView *)view
{
  NSTextField *label = [[[NSTextField alloc] initWithFrame:frame] autorelease];

  [label setStringValue:title];
  [label setEditable:NO];
  [label setSelectable:NO];
  [label setBezeled:NO];
  [label setDrawsBackground:NO];
  [label setAlignment:NSRightTextAlignment];
  [label setFont:METRICS_FONT_SYSTEM_REGULAR_13];
  [view addSubview:label];
  return label;
}

- (NSTextField *)addField:(Class)class at:(NSRect)frame toView:(NSView *)view
{
  NSTextField *field = [[[class alloc] initWithFrame:frame] autorelease];

  [field setFont:METRICS_FONT_SYSTEM_REGULAR_13];
  [view addSubview:field];
  return field;
}

/* The rows of the Add Storage dialog, laid out by AppearanceMetrics.h. */
static const CGFloat CloudDialogLabelWidth = 90.0;
static const CGFloat CloudDialogFieldWidth = 260.0;
static const CGFloat CloudDialogRowHeight = METRICS_TEXT_INPUT_FIELD_HEIGHT + 10.0;
static const int CloudDialogRows = 5;

static CGFloat CloudDialogHeight(void)
{
  return METRICS_CONTENT_TOP_MARGIN + CloudDialogRows * CloudDialogRowHeight + 12.0 +
         METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN;
}

static CGFloat CloudDialogRowY(int row)
{
  return CloudDialogHeight() - METRICS_CONTENT_TOP_MARGIN - (row + 1) * CloudDialogRowHeight;
}

/* Shows the fields kind takes, under their labels, one row after the other
 * below the kind, and for a kind signed in to in the browser a note on the
 * row after them. */
static void CloudLayOutKindRows(NSView *view, CloudStorageKind kind)
{
  const CloudStorageKindInfo *info = CloudStorageKindInfoFor(kind);
  NSString *labels[3] = { info->serverLabel, info->userLabel, info->passwordLabel };
  NSView *note = [view viewWithTag:CloudSignInNoteTag];
  int row = CloudFieldServerTag;
  int i;

  for (i = 0; i < 3; i++) {
    int tag = CloudFieldServerTag + i;
    NSTextField *label = [view viewWithTag:CloudLabelTagOffset + tag];
    NSView *field = [view viewWithTag:tag];
    BOOL unused = labels[i] == nil;

    [label setHidden:unused];
    [field setHidden:unused];
    if (!unused) {
      [label setStringValue:labels[i]];
      [label setFrameOrigin:NSMakePoint([label frame].origin.x, CloudDialogRowY(row) - 2.0)];
      [field setFrameOrigin:NSMakePoint([field frame].origin.x, CloudDialogRowY(row))];
      row++;
    }
  }
  [note setHidden:!info->signsIn || row > CloudFieldPasswordTag];
  [note setFrameOrigin:NSMakePoint([note frame].origin.x, CloudDialogRowY(row) +
                                                              METRICS_TEXT_INPUT_FIELD_HEIGHT -
                                                              [note frame].size.height)];
  [view setNeedsDisplay:YES];
}

- (void)kindChanged:(NSPopUpButton *)sender
{
  CloudLayOutKindRows([sender superview], (CloudStorageKind)[[sender selectedItem] tag]);
}

/* Name, kind and the fields of the kind; the kinds are those the installed
 * rclone handles.  The dialog stays up until the storage was added (or its
 * sign-in started) or Cancel was chosen. */
- (void)runAddDialog
{
  const CGFloat side = METRICS_CONTENT_SIDE_MARGIN;
  const CGFloat fieldX = side + CloudDialogLabelWidth + 8.0;
  const CGFloat width = fieldX + CloudDialogFieldWidth + side;
  const CGFloat height = CloudDialogHeight();
  NSError *error = nil;
  NSArray *available = [[self client] availableKinds:&error];
  NSWindow *window;
  NSView *view;
  NSPopUpButton *kinds;
  NSTextField *name;
  NSTextField *note;
  NSButton *add;
  NSButton *cancel;
  NSEnumerator *kindEnum;
  NSNumber *kind;
  int lastGroup = -1;
  int i;

  if (available == nil) {
    [self reportError:error != nil ? [error localizedDescription] : @"Cloud Storage is turned off."
                title:@"Could not add a storage"];
    return;
  }

  window = [[[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, width, height)
                                        styleMask:NSTitledWindowMask
                                          backing:NSBackingStoreBuffered
                                            defer:NO] autorelease];
  view = [window contentView];
  [window setTitle:@"Add Cloud Storage"];

  [self addLabel:@"Name:"
              at:NSMakeRect(side, CloudDialogRowY(0) - 2.0, CloudDialogLabelWidth, 20.0)
          toView:view];
  name = [self addField:[NSTextField class]
                     at:NSMakeRect(fieldX, CloudDialogRowY(0), CloudDialogFieldWidth,
                                   METRICS_TEXT_INPUT_FIELD_HEIGHT)
                 toView:view];

  [self addLabel:@"Kind:"
              at:NSMakeRect(side, CloudDialogRowY(1) - 2.0, CloudDialogLabelWidth, 20.0)
          toView:view];
  kinds = [[[NSPopUpButton alloc]
      initWithFrame:NSMakeRect(fieldX, CloudDialogRowY(1), CloudDialogFieldWidth,
                               METRICS_TEXT_INPUT_FIELD_HEIGHT)
          pullsDown:NO] autorelease];
  kindEnum = [available objectEnumerator];
  while ((kind = [kindEnum nextObject]) != nil) {
    const CloudStorageKindInfo *info = CloudStorageKindInfoFor((CloudStorageKind)[kind intValue]);

    if (lastGroup >= 0 && info->group != lastGroup) {
      [[kinds menu] addItem:(NSMenuItem *)[NSMenuItem separatorItem]];
    }
    lastGroup = info->group;
    [kinds addItemWithTitle:info->title];
    [[kinds lastItem] setTag:info->kind];
  }
  [kinds setTarget:self];
  [kinds setAction:@selector(kindChanged:)];
  [view addSubview:kinds];

  for (i = CloudFieldServerTag; i <= CloudFieldPasswordTag; i++) {
    NSTextField *label =
        [self addLabel:@""
                    at:NSMakeRect(side, CloudDialogRowY(i) - 2.0, CloudDialogLabelWidth, 20.0)
                toView:view];
    NSTextField *field = [self
        addField:(i == CloudFieldPasswordTag ? [NSSecureTextField class] : [NSTextField class])
              at:NSMakeRect(fieldX, CloudDialogRowY(i), CloudDialogFieldWidth,
                            METRICS_TEXT_INPUT_FIELD_HEIGHT)
          toView:view];

    [label setTag:CloudLabelTagOffset + i];
    [field setTag:i];
  }
  note = [self addLabel:@"After Add, sign in on the page that opens in your web browser."
                     at:NSMakeRect(fieldX, 0, CloudDialogFieldWidth,
                                   CloudDialogRowHeight + METRICS_TEXT_INPUT_FIELD_HEIGHT)
                 toView:view];
  [note setAlignment:NSLeftTextAlignment];
  [[note cell] setWraps:YES];
  [note setTag:CloudSignInNoteTag];
  [self kindChanged:kinds];

  add = [[[NSButton alloc]
      initWithFrame:NSMakeRect(width - side - METRICS_BUTTON_MIN_WIDTH,
                               METRICS_CONTENT_BOTTOM_MARGIN, METRICS_BUTTON_MIN_WIDTH,
                               METRICS_BUTTON_HEIGHT)] autorelease];
  [add setTitle:@"Add"];
  [add setKeyEquivalent:@"\r"];
  [add setTarget:self];
  [add setAction:@selector(stopModalOK:)];
  [view addSubview:add];
  cancel = [[[NSButton alloc]
      initWithFrame:NSMakeRect(width - side - 2 * METRICS_BUTTON_MIN_WIDTH -
                                   METRICS_BUTTON_HORIZ_INTERSPACE,
                               METRICS_CONTENT_BOTTOM_MARGIN, METRICS_BUTTON_MIN_WIDTH,
                               METRICS_BUTTON_HEIGHT)] autorelease];
  [cancel setTitle:@"Cancel"];
  [cancel setKeyEquivalent:@"\033"];
  [cancel setTarget:self];
  [cancel setAction:@selector(stopModalCancel:)];
  [view addSubview:cancel];

  [window center];
  [window makeKeyAndOrderFront:nil];
  [window makeFirstResponder:name];
  while ([NSApp runModalForWindow:window] == NSAlertDefaultReturn) {
    CloudStorageKind kind = (CloudStorageKind)[[kinds selectedItem] tag];
    NSString *remote = [[name stringValue]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSString *server = [[view viewWithTag:CloudFieldServerTag] stringValue];
    NSString *problem;

    if (CloudStorageKindInfoFor(kind)->signsIn) {
      problem = [self signInAndAddRemote:remote kind:kind server:server];
    }
    else {
      problem = [self addRemote:remote
                           kind:kind
                         server:server
                           user:[[view viewWithTag:CloudFieldUserTag] stringValue]
                       password:[[view viewWithTag:CloudFieldPasswordTag] stringValue]];
    }
    if (problem == nil) {
      break;
    }
    NSRunAlertPanel(@"Could not add the storage", @"%@", @"OK", nil, nil, problem);
  }
  [window orderOut:nil];
}

@end
