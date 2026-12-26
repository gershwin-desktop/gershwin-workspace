/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWCloudExtension.h"
#import "CloudRCClient.h"
#import "CloudSignIn.h"
#import "GWAlert.h"
#import "GWCloudRules.h"
#import "GWLocalization.h"
#import <GWCoreServices/GWCoreServices.h>

/* The daemon is started at most this often (S-EXT-204). */
static const NSTimeInterval DaemonRetry = 30;
/* Turned on, the storages are read again after this, when the daemon the
 * Sharing preferences start after writing the settings answers
 * (S-EXT-209). */
static const NSTimeInterval DaemonStartup = 2;

#pragma mark - Background work

/* Work that waits for the daemon runs on a thread of its own; what it
 * found comes back to the main thread, also while a modal panel runs. */
@interface GWCloudJob : NSObject
@property (nonatomic, copy) id (^work)(void);
@property (nonatomic, copy) void (^done)(id result);
@property (nonatomic, strong) id result;
+ (void)run:(id (^)(void))work then:(void (^)(id result))done;
@end

@implementation GWCloudJob

+ (void)run:(id (^)(void))work then:(void (^)(id result))done
{
  GWCloudJob *job = [[GWCloudJob alloc] init];
  job.work = work;
  job.done = done;
  [NSThread detachNewThreadSelector:@selector(main) toTarget:job withObject:nil];
}

- (void)main
{
  @autoreleasepool {
    @try {
      _result = _work();
    }
    @catch (NSException *exception) {
      _result = [exception reason];
    }
    [self performSelectorOnMainThread:@selector(finish)
                           withObject:nil
                        waitUntilDone:NO
                                modes:@[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
  }
}

- (void)finish
{
  if (_done != nil) {
    _done(_result);
  }
}

@end

#pragma mark - Add Storage

/* The Add Storage dialog: a name, a kind among those the installed rclone
 * has, and the fields that kind takes, labelled as it names them
 * (S-EXT-206). */
@interface GWCloudAddPanel : NSObject
- (instancetype)initWithKinds:(NSArray *)kinds
                      remotes:(NSArray *)remotes
                       client:(CloudRCClient *)client;
/* name, kind, server, user, password; nil when cancelled. */
- (NSDictionary *)runModal;
@end

@implementation GWCloudAddPanel {
  NSArray *_kinds;
  NSArray *_remotes;
  CloudRCClient *_client;
  NSPanel *_panel;
  NSTextField *_name;
  NSPopUpButton *_kind;
  NSTextField *_labels[3];
  NSTextField *_fields[3];
  NSTextField *_problem;
}

- (instancetype)initWithKinds:(NSArray *)kinds
                      remotes:(NSArray *)remotes
                       client:(CloudRCClient *)client
{
  self = [super init];
  if (self != nil) {
    _kinds = [kinds copy];
    _remotes = [remotes copy];
    _client = client;
  }
  return self;
}

- (NSTextField *)labelAt:(CGFloat)y text:(NSString *)text in:(NSView *)content
{
  NSTextField *label = [[NSTextField alloc] initWithFrame:NSMakeRect(16, y + 3, 110, 18)];
  [label setStringValue:text];
  [label setAlignment:NSRightTextAlignment];
  [label setEditable:NO];
  [label setBordered:NO];
  [label setDrawsBackground:NO];
  [content addSubview:label];
  return label;
}

- (void)build
{
  _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 400, 250)
                                      styleMask:NSTitledWindowMask
                                        backing:NSBackingStoreBuffered
                                          defer:NO];
  [_panel setTitle:GWLocalized(@"Add Storage", @"window and alert title")];
  NSView *content = [_panel contentView];
  [self labelAt:208 text:GWLocalized(@"Name:", @"label") in:content];
  _name = [[NSTextField alloc] initWithFrame:NSMakeRect(132, 208, 248, 22)];
  [content addSubview:_name];
  [self labelAt:176 text:GWLocalized(@"Kind:", @"label") in:content];
  _kind = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(130, 174, 252, 26) pullsDown:NO];
  for (NSNumber *kind in _kinds) {
    [_kind addItemWithTitle:GWLocalizedKey(CloudStorageKindInfoFor([kind intValue])->title)];
  }
  [_kind setTarget:self];
  [_kind setAction:@selector(kindChanged:)];
  [content addSubview:_kind];
  for (int i = 0; i < 3; i++) {
    CGFloat y = 144 - 32 * i;
    _labels[i] = [self labelAt:y text:@"" in:content];
    _fields[i] = i == 2 ? [[NSSecureTextField alloc] initWithFrame:NSMakeRect(132, y, 248, 22)]
                        : [[NSTextField alloc] initWithFrame:NSMakeRect(132, y, 248, 22)];
    [content addSubview:_fields[i]];
  }
  _problem = [self labelAt:46 text:@"" in:content];
  [_problem setFrame:NSMakeRect(16, 44, 368, 34)];
  [_problem setAlignment:NSLeftTextAlignment];
  [_problem setTextColor:[NSColor redColor]];
  NSButton *add = [[NSButton alloc] initWithFrame:NSMakeRect(284, 12, 100, 26)];
  [add setTitle:GWLocalized(@"Add", @"button")];
  [add setKeyEquivalent:@"\r"];
  [add setTarget:self];
  [add setAction:@selector(add:)];
  [content addSubview:add];
  NSButton *cancel = [[NSButton alloc] initWithFrame:NSMakeRect(176, 12, 100, 26)];
  [cancel setTitle:GWLocalized(@"Cancel", @"button")];
  [cancel setKeyEquivalent:@"\e"];
  [cancel setTarget:NSApp];
  [cancel setAction:@selector(abortModal)];
  [content addSubview:cancel];
  [self kindChanged:nil];
  [_panel center];
  [_panel makeFirstResponder:_name];
}

- (CloudStorageKind)selectedKind
{
  return [[_kinds objectAtIndex:MAX(0, [_kind indexOfSelectedItem])] intValue];
}

/* Only the fields the kind takes are shown; a kind the user signs in to
 * in the web browser takes at most a region. */
- (void)kindChanged:(id)sender
{
  const CloudStorageKindInfo *info = CloudStorageKindInfoFor([self selectedKind]);
  NSString *labels[3] = { info->serverLabel, info->userLabel, info->passwordLabel };
  for (int i = 0; i < 3; i++) {
    [_labels[i] setStringValue:labels[i] != nil ? GWLocalizedKey(labels[i]) : @""];
    [_labels[i] setHidden:labels[i] == nil];
    [_fields[i] setHidden:labels[i] == nil];
  }
  [_problem setStringValue:info->signsIn ? GWLocalized(@"You sign in to it in the web browser.",
                                                       @"Add Storage panel note")
                                         : @""];
  [_problem setTextColor:[NSColor textColor]];
}

- (void)add:(id)sender
{
  NSString *name = [[_name stringValue]
      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  CloudStorageKind kind = [self selectedKind];
  const CloudStorageKindInfo *info = CloudStorageKindInfoFor(kind);
  NSString *problem = nil;
  NSError *error = nil;
  if (!CloudRCIsValidRemoteName(name)) {
    problem =
        GWLocalized(@"A name has letters, digits, spaces and _ . + @ -, and does not start with a "
                    @"space or a hyphen.",
                    @"Add Storage refusal");
  }
  else if ([_remotes containsObject:name]) {
    problem = [NSString stringWithFormat:GWLocalized(@"There already is a storage named %@.",
                                                     @"Add Storage refusal"),
                                         name];
  }
  else if (info->serverLabel != nil && ![_client checkServer:[_fields[0] stringValue]
                                                      ofKind:kind
                                                       error:&error]) {
    problem = [error localizedDescription];
  }
  if (problem != nil) {
    [_problem setTextColor:[NSColor redColor]];
    [_problem setStringValue:problem];
    return;
  }
  [NSApp stopModal];
}

- (NSDictionary *)runModal
{
  if ([_kinds count] == 0) {
    return nil;
  }
  [self build];
  NSInteger answer = [NSApp runModalForWindow:_panel];
  [_panel orderOut:nil];
  if (answer != NSRunStoppedResponse) {
    return nil;
  }
  return @{
    @"name" : [[_name stringValue]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]],
    @"kind" : @([self selectedKind]),
    @"server" : [_fields[0] stringValue],
    @"user" : [_fields[1] stringValue],
    @"password" : [_fields[2] stringValue]
  };
}

@end

#pragma mark - The extension

@interface GWCloudExtension ()
- (void)settingsFolderChanged;
@end

static void SettingsFolderChanged(ConstFSEventStreamRef stream, void *info, size_t count,
                                  void *paths, const FSEventStreamEventFlags flags[],
                                  const FSEventStreamEventId ids[])
{
  [(__bridge GWCloudExtension *)info settingsFolderChanged];
}

@implementation GWCloudExtension {
  __weak id<GWExtensionHost> _host;
  NSString *_settingsPath;
  NSString *_cloudFolder;
  NSString *_rclone;
  /* What the daemon said last (S-EXT-203). */
  NSArray *_remotes;
  NSDictionary *_mounts;
  BOOL _refreshing;
  NSDate *_lastDaemonStart;
  NSTask *_daemon;
  /* The selection the menu was made for. */
  NSArray *_selection;
  /* A sign-in in the web browser, and its panel with Stop. */
  CloudSignIn *_signIn;
  NSPanel *_signInPanel;
  /* The folder watched for the settings file, and whether the file was
   * there when last looked (S-EXT-209). */
  FSEventStreamRef _watch;
  NSString *_watchedFolder;
  BOOL _on;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _settingsPath = [CloudRCClient defaultSettingsPath];
    _cloudFolder =
        [NSHomeDirectory() stringByAppendingPathComponent:GWLocalized(@"Cloud", @"menu title")];
    NSString *search = [[[NSProcessInfo processInfo] environment] objectForKey:@"PATH"];
    _rclone = GWCloudFindExecutable(@"rclone", search ?: @"/usr/local/bin:/usr/bin:/bin");
    _remotes = @[];
    _mounts = @{};
    /* The first URL connection makes the shared cookie store, which
     * subscribes to distributed notifications and waits for the answer
     * in the run loop of its thread.  On a worker thread that wait takes
     * in the application's other Distributed Objects requests, which then
     * fail as received in the wrong thread; so the store is made here. */
    [NSHTTPCookieStorage sharedHTTPCookieStorage];
  }
  return self;
}

- (void)dealloc
{
  [self stopWatchingSettings];
}

- (void)extensionDidLoadWithHost:(id<GWExtensionHost>)host
{
  _host = host;
  _on = [self client] != nil;
  [self watchSettings];
  /* Ready before the first menu is asked for. */
  [self refresh];
}

#pragma mark Following the Sharing preferences

/* The system's Sharing preferences turn Cloud Storage on by writing the
 * settings file and off by removing it, while Workspace runs; a file
 * event on the folder says when, so nothing is asked on a timer
 * (S-EXT-209).  The folder may not exist yet: then its nearest ancestor is
 * watched, one level only, and the watch moves down as folders appear. */
- (void)watchSettings
{
  NSString *folder = GWCloudWatchedFolder(_settingsPath);
  if (_watch != NULL && [folder isEqualToString:_watchedFolder]) {
    return;
  }
  [self stopWatchingSettings];
  FSEventStreamContext context = { 0, (__bridge void *)self, NULL, NULL, NULL };
  _watch = FSEventStreamCreate(GW_ALLOCATOR_DEFAULT, SettingsFolderChanged, &context,
                               GW_CF_ARRAY(@[ folder ]), kFSEventStreamEventIdSinceNow, 0.1,
                               kFSEventStreamCreateFlagWatchRoot);
  if (_watch == NULL) {
    return;
  }
  GWEventStreamSetRecursive(_watch, false);
  FSEventStreamScheduleWithRunLoop(_watch, GW_CF_RUNLOOP([NSRunLoop mainRunLoop]),
                                   GW_RUNLOOP_DEFAULT_MODE);
  if (!FSEventStreamStart(_watch)) {
    [self stopWatchingSettings];
    return;
  }
  _watchedFolder = folder;
}

- (void)stopWatchingSettings
{
  if (_watch != NULL) {
    FSEventStreamStop(_watch);
    FSEventStreamInvalidate(_watch);
    FSEventStreamRelease(_watch);
    _watch = NULL;
  }
  _watchedFolder = nil;
}

- (void)settingsFolderChanged
{
  /* A folder on the way was made or removed. */
  [self watchSettings];
  BOOL on = [self client] != nil;
  if (!on) {
    if (_on) {
      _on = NO;
      _remotes = @[];
      _mounts = @{};
      [NSObject cancelPreviousPerformRequestsWithTarget:self
                                               selector:@selector(readStoragesQuietly)
                                                 object:nil];
    }
    return;
  }
  /* On, or new settings (turned off and on again has a new password): the
   * storages of before may not be those of now. */
  if (!_on) {
    _remotes = @[];
    _mounts = @{};
  }
  _on = YES;
  [self readStoragesQuietly];
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(readStoragesQuietly)
                                             object:nil];
  [self performSelector:@selector(readStoragesQuietly) withObject:nil afterDelay:DaemonStartup];
}

/* The Sharing preferences start the daemon right after writing the
 * settings; a second one started here would only fail to listen. */
- (void)readStoragesQuietly
{
  [self readStoragesStartingDaemon:NO];
}

/* nil while Cloud Storage is turned off (S-EXT-201). */
- (CloudRCClient *)client
{
  return [CloudRCClient clientWithSettingsAtPath:_settingsPath];
}

- (void)showError:(NSString *)message title:(NSString *)title
{
  [_host extensionShowError:message ?: GWLocalized(@"Cloud Storage did not answer.", @"alert")
                      title:title];
}

#pragma mark Menu

- (BOOL)extensionCanHandlePaths:(NSArray *)paths
{
  return [paths count] > 0 && [[NSFileManager defaultManager] fileExistsAtPath:_settingsPath] &&
         [self client] != nil;
}

- (void)extensionAppendToContextMenu:(NSMenu *)menu forPaths:(NSArray *)paths
{
  _selection = [paths copy];
  NSMenuItem *top = [[NSMenuItem alloc] initWithTitle:GWLocalized(@"Cloud", @"menu title")
                                               action:NULL
                                        keyEquivalent:@""];
  [menu addItem:top];
  [menu setSubmenu:GWCloudSubmenu(_remotes, _mounts, self) forItem:top];
  /* The menu shows what was known; the next one what is known now. */
  [self refresh];
}

- (void)refresh
{
  [self readStoragesStartingDaemon:YES];
}

/* Reads the storages in the background; when the daemon does not answer
 * and startDaemon is set, starts it. */
- (void)readStoragesStartingDaemon:(BOOL)startDaemon
{
  CloudRCClient *client = [self client];
  if (client == nil || _refreshing) {
    return;
  }
  _refreshing = YES;
  __weak GWCloudExtension *weakSelf = self;
  [GWCloudJob
      run:^id {
        NSArray *remotes = [client remotes:NULL];
        NSDictionary *mounts = remotes != nil ? [client mounts:NULL] : nil;
        return remotes != nil ? @[ remotes, mounts ?: @{} ] : nil;
      }
      then:^(id result) {
        [weakSelf refreshed:result startDaemon:startDaemon];
      }];
}

- (void)refreshed:(id)result startDaemon:(BOOL)startDaemon
{
  _refreshing = NO;
  /* Turned off while the daemon was asked. */
  if ([self client] == nil) {
    return;
  }
  if ([result isKindOfClass:[NSArray class]]) {
    _remotes = [result objectAtIndex:0];
    _mounts = [result objectAtIndex:1];
    return;
  }
  /* No answer: nothing started the daemon since the last login. */
  if (startDaemon) {
    [self startDaemonIfNeeded];
  }
}

/* The Sharing preferences start the daemon when Cloud Storage is turned
 * on; after the next login nothing does but this (S-EXT-204). */
- (void)startDaemonIfNeeded
{
  if (_rclone == nil || [_daemon isRunning] ||
      (_lastDaemonStart != nil && -[_lastDaemonStart timeIntervalSinceNow] < DaemonRetry)) {
    return;
  }
  NSArray *arguments = nil;
  NSDictionary *additions = nil;
  if (!GWCloudDaemonLaunch([NSDictionary dictionaryWithContentsOfFile:_settingsPath], &arguments,
                           &additions)) {
    return;
  }
  _lastDaemonStart = [NSDate date];
  [[NSFileManager defaultManager]
            createDirectoryAtPath:[GWCloudDaemonLog() stringByDeletingLastPathComponent]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  NSMutableDictionary *environment =
      [NSMutableDictionary dictionaryWithDictionary:[[NSProcessInfo processInfo] environment]];
  [environment addEntriesFromDictionary:additions];
  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath:_rclone];
  [task setArguments:arguments];
  [task setEnvironment:environment];
  [task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
  [task setStandardOutput:[NSFileHandle fileHandleWithNullDevice]];
  [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
  @try {
    [task launch];
    _daemon = task;
    /* Asked again once it had a moment to listen. */
    [self performSelector:@selector(refresh) withObject:nil afterDelay:2];
  }
  @catch (NSException *exception) {
    NSLog(@"Cloud extension: rclone did not start: %@", [exception reason]);
  }
}

/* On a worker thread: the folder the storage is open on, mounting it
 * first when it is not; an error message otherwise (S-EXT-205). */
static id MountedFolder(CloudRCClient *client, NSString *remote, NSString *cloudFolder)
{
  NSError *error = nil;
  NSDictionary *mounts = [client mounts:&error];
  if (mounts == nil) {
    return [error localizedDescription];
  }
  NSString *folder = [mounts objectForKey:remote];
  if (folder != nil) {
    return @{ @"folder" : folder };
  }
  folder = GWCloudMountFolder(cloudFolder, remote);
  [[NSFileManager defaultManager] createDirectoryAtPath:folder
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  if (![client mountRemote:remote at:folder error:&error]) {
    return [error localizedDescription];
  }
  return @{ @"folder" : folder };
}

/* On a worker thread: whether the new storage can be reached, which
 * tells whether server, user and password are right. */
static NSDictionary *CheckedRemote(CloudRCClient *client, NSString *name)
{
  NSError *error = nil;
  if ([client checkRemote:name error:&error]) {
    return @{@"added" : @YES};
  }
  return @{@"added" : @YES, @"message" : [error localizedDescription] ?: @""};
}

- (void)openRemote:(NSMenuItem *)sender
{
  CloudRCClient *client = [self client];
  NSString *remote = [sender representedObject];
  NSString *cloudFolder = _cloudFolder;
  __weak GWCloudExtension *weakSelf = self;
  [GWCloudJob
      run:^id {
        return MountedFolder(client, remote, cloudFolder);
      }
      then:^(id result) {
        GWCloudExtension *strongSelf = weakSelf;
        if ([result isKindOfClass:[NSDictionary class]]) {
          [strongSelf->_host extensionOpenFolder:[result objectForKey:@"folder"]];
        }
        else {
          [strongSelf showError:result
                          title:GWLocalized(@"The storage cannot be opened.", @"alert title")];
        }
        [strongSelf refresh];
      }];
}

/* Workspace's own Copy into the open storage shows the progress,
 * conflicts and errors of the upload (S-EXT-205). */
- (void)copyToRemote:(NSMenuItem *)sender
{
  CloudRCClient *client = [self client];
  NSString *remote = [sender representedObject];
  NSString *cloudFolder = _cloudFolder;
  NSArray *paths = _selection;
  __weak GWCloudExtension *weakSelf = self;
  [GWCloudJob
      run:^id {
        return MountedFolder(client, remote, cloudFolder);
      }
      then:^(id result) {
        GWCloudExtension *strongSelf = weakSelf;
        if ([result isKindOfClass:[NSDictionary class]]) {
          [strongSelf->_host extensionCopyPaths:paths toFolder:[result objectForKey:@"folder"]];
        }
        else {
          [strongSelf
              showError:result
                  title:GWLocalized(@"The items cannot be copied to the storage.", @"alert title")];
        }
        [strongSelf refresh];
      }];
}

- (void)disconnectRemote:(NSMenuItem *)sender
{
  CloudRCClient *client = [self client];
  NSString *folder = [_mounts objectForKey:[sender representedObject]];
  if (folder == nil) {
    return;
  }
  [self
      runAndReport:^id {
        NSError *error = nil;
        return [client unmountFolder:folder error:&error] ? nil : [error localizedDescription];
      }
             title:GWLocalized(@"The storage cannot be disconnected.", @"alert title")];
}

/* Removing a storage forgets its settings; the user says so first
 * (S-EXT-207). */
- (void)removeRemote:(NSMenuItem *)sender
{
  NSString *remote = [sender representedObject];
  if (GWRunAlert(GWLocalized(@"Remove Storage", @"alert title"),
                 [NSString stringWithFormat:GWLocalized(@"Remove the storage %@? Its files stay in "
                                                        @"the cloud; only this computer's "
                                                        @"connection to it is removed.",
                                                        @"question"),
                                            remote],
                 @[ GWLocalized(@"Cancel", @"button"), GWLocalized(@"Remove", @"button") ],
                 0) != 1) {
    return;
  }
  CloudRCClient *client = [self client];
  NSString *folder = [_mounts objectForKey:remote];
  [self
      runAndReport:^id {
        NSError *error = nil;
        if (folder != nil && ![client unmountFolder:folder error:&error]) {
          return [error localizedDescription];
        }
        return [client removeRemote:remote error:&error] ? nil : [error localizedDescription];
      }
             title:GWLocalized(@"The storage cannot be removed.", @"alert title")];
}

/* Runs work, which answers nil or an error message, then shows the
 * error and reads the storages again. */
- (void)runAndReport:(id (^)(void))work title:(NSString *)title
{
  __weak GWCloudExtension *weakSelf = self;
  [GWCloudJob run:work
             then:^(id message) {
               if ([message isKindOfClass:[NSString class]]) {
                 [weakSelf showError:message title:title];
               }
               [weakSelf refresh];
             }];
}

#pragma mark Adding a storage

- (void)addStorage:(NSMenuItem *)sender
{
  CloudRCClient *client = [self client];
  if (client == nil) {
    return;
  }
  /* The kinds come from the daemon, so the dialog opens once they are
   * known. */
  __weak GWCloudExtension *weakSelf = self;
  [GWCloudJob
      run:^id {
        NSError *error = nil;
        NSArray *kinds = [client availableKinds:&error];
        NSArray *remotes = kinds != nil ? [client remotes:&error] : nil;
        return remotes != nil ? @[ kinds, remotes ] : [error localizedDescription];
      }
      then:^(id result) {
        [weakSelf askNewStorage:result client:client];
      }];
}

- (void)askNewStorage:(id)found client:(CloudRCClient *)client
{
  if (![found isKindOfClass:[NSArray class]]) {
    [self showError:found title:GWLocalized(@"Cloud Storage is not running.", @"alert title")];
    [self startDaemonIfNeeded];
    return;
  }
  GWCloudAddPanel *panel = [[GWCloudAddPanel alloc] initWithKinds:[found objectAtIndex:0]
                                                          remotes:[found objectAtIndex:1]
                                                           client:client];
  NSDictionary *input = [panel runModal];
  if (input == nil) {
    return;
  }
  CloudStorageKind kind = [[input objectForKey:@"kind"] intValue];
  if (CloudStorageKindInfoFor(kind)->signsIn) {
    [self signInAndAdd:input client:client];
    return;
  }
  __weak GWCloudExtension *weakSelf = self;
  [GWCloudJob
      run:^id {
        NSError *error = nil;
        if (![client addRemote:[input objectForKey:@"name"]
                          kind:kind
                        server:[input objectForKey:@"server"]
                          user:[input objectForKey:@"user"]
                      password:[input objectForKey:@"password"]
                         error:&error]) {
          return @{@"added" : @NO, @"message" : [error localizedDescription] ?: @""};
        }
        return CheckedRemote(client, [input objectForKey:@"name"]);
      }
      then:^(id result) {
        [weakSelf storageAdded:result name:[input objectForKey:@"name"] client:client];
      }];
}

/* A storage that cannot be reached is kept only when the user wants it,
 * as one that is offline now may come back (S-EXT-206). */
- (void)storageAdded:(NSDictionary *)result name:(NSString *)name client:(CloudRCClient *)client
{
  NSString *message = [result objectForKey:@"message"];
  if (![[result objectForKey:@"added"] boolValue]) {
    [self showError:message title:GWLocalized(@"The storage cannot be added.", @"alert title")];
    return;
  }
  if (message != nil &&
      GWRunAlert(GWLocalized(@"Add Storage", @"window and alert title"),
                 [NSString stringWithFormat:GWLocalized(@"The storage %@ cannot be reached: "
                                                        @"%@\nKeep it anyway?",
                                                        @"question: name, reason"),
                                            name, message],
                 @[ GWLocalized(@"Remove", @"button"), GWLocalized(@"Keep", @"button") ], 0) != 1) {
    [self
        runAndReport:^id {
          NSError *error = nil;
          return [client removeRemote:name error:&error] ? nil : [error localizedDescription];
        }
               title:GWLocalized(@"The storage cannot be removed.", @"alert title")];
    return;
  }
  [self refresh];
}

/* A kind without a password: the user signs in on the service's page in
 * the web browser, with a panel whose Stop ends the wait (S-EXT-206). */
- (void)signInAndAdd:(NSDictionary *)input client:(CloudRCClient *)client
{
  if (_rclone == nil || _signIn != nil) {
    [self showError:_rclone == nil ? GWLocalized(@"rclone is not installed.", @"alert")
                                   : GWLocalized(@"A sign-in is under way.", @"alert")
              title:GWLocalized(@"The storage cannot be added.", @"alert title")];
    return;
  }
  CloudStorageKind kind = [[input objectForKey:@"kind"] intValue];
  const CloudStorageKindInfo *info = CloudStorageKindInfoFor(kind);
  NSString *type = nil;
  NSDictionary *preset =
      CloudRCRemoteParameters(kind, [input objectForKey:@"server"], nil, nil, &type) ?: @{};
  NSString *backend = info->backend;
  CloudSignIn *signIn = [[CloudSignIn alloc] initWithRclone:_rclone];
  _signIn = signIn;
  [self showSignInPanelFor:GWLocalizedKey(info->title)];
  __weak GWCloudExtension *weakSelf = self;
  [GWCloudJob
      run:^id {
        NSError *error = nil;
        NSDictionary *settings = [signIn settingsForBackend:backend
                                                     preset:preset
                                                 linkTarget:weakSelf
                                                   selector:@selector(signInLink:)
                                                      error:&error];
        if (settings == nil) {
          return @{@"added" : @NO, @"message" : [error localizedDescription] ?: @""};
        }
        if (![client addRemote:[input objectForKey:@"name"]
                          kind:kind
                        server:[input objectForKey:@"server"]
                          user:nil
                      password:nil
                      settings:settings
                         error:&error]) {
          return @{@"added" : @NO, @"message" : [error localizedDescription] ?: @""};
        }
        return CheckedRemote(client, [input objectForKey:@"name"]);
      }
      then:^(id result) {
        GWCloudExtension *strongSelf = weakSelf;
        [strongSelf->_signInPanel orderOut:nil];
        strongSelf->_signInPanel = nil;
        strongSelf->_signIn = nil;
        [strongSelf storageAdded:result name:[input objectForKey:@"name"] client:client];
      }];
}

/* Called on the sign-in's thread with the page to open. */
- (void)signInLink:(NSURL *)link
{
  [self performSelectorOnMainThread:@selector(openLink:) withObject:link waitUntilDone:NO];
}

- (void)openLink:(NSURL *)link
{
  if (![_host extensionOpenURL:link]) {
    [self
        showError:[NSString stringWithFormat:GWLocalized(@"Open %@ in the web browser to sign in.",
                                                         @"alert: address"),
                                             [link absoluteString]]
            title:GWLocalized(@"The web browser did not open.", @"alert title")];
  }
}

- (void)showSignInPanelFor:(NSString *)title
{
  NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 380, 96)
                                              styleMask:NSTitledWindowMask
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
  [panel setTitle:GWLocalized(@"Add Storage", @"window and alert title")];
  [panel setReleasedWhenClosed:NO];
  [panel setHidesOnDeactivate:NO];
  NSTextField *text = [[NSTextField alloc] initWithFrame:NSMakeRect(16, 50, 348, 34)];
  [text setStringValue:[NSString
                           stringWithFormat:GWLocalized(@"Sign in to %@ in the web browser. This "
                                                        @"window closes when you are done.",
                                                        @"sign-in panel: storage kind"),
                                            title]];
  [text setEditable:NO];
  [text setBordered:NO];
  [text setDrawsBackground:NO];
  [[panel contentView] addSubview:text];
  NSButton *stop = [[NSButton alloc] initWithFrame:NSMakeRect(264, 12, 100, 26)];
  [stop setTitle:GWLocalized(@"Stop", @"button")];
  [stop setTarget:self];
  [stop setAction:@selector(stopSignIn:)];
  [[panel contentView] addSubview:stop];
  [panel center];
  [panel orderFront:nil];
  _signInPanel = panel;
}

- (void)stopSignIn:(id)sender
{
  [_signIn cancel];
}

@end
