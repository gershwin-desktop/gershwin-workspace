/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWNetworkCommands.h"
#import "GWImageWriteOperation.h"
#import "GWItemCollectionController.h"
#import "GWPanelMetrics.h"

#import <GWPlatform/GWPlatform.h>

/* The servers connected last, newest first (S-NET-201). */
static NSString *const RecentServersKey = @"GWRecentServers";
static const NSUInteger RecentServersKept = 10;
/* S-NET-002: discovery waits for the session's windows. */
static const NSTimeInterval BrowseDelay = 3.0;

static GWNetworkBrowser *Browser;
static GWNetworkFolder *Folder;

#pragma mark Panels

/* A modal panel built in code: a prompt, the controls of the caller, and
 * Cancel and a default button.  YES for the default button. */
static BOOL RunPanel(NSString *title, NSString *prompt, NSArray *controls, NSString *action,
                     CGFloat height)
{
  NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 420, height)
                                              styleMask:NSTitledWindowMask
                                                backing:NSBackingStoreBuffered
                                                  defer:YES];
  NSView *content = [panel contentView];
  NSTextField *label = [[NSTextField alloc] initWithFrame:NSMakeRect(20, height - 50, 380, 34)];
  NSButton *cancel = [[NSButton alloc] initWithFrame:NSMakeRect(212, 12, 90, 26)];
  NSButton *go = [[NSButton alloc] initWithFrame:NSMakeRect(310, 12, 90, 26)];
  NSInteger answer;

  [panel setTitle:title];
  [label setStringValue:prompt];
  [label setEditable:NO];
  [label setSelectable:NO];
  [label setBezeled:NO];
  [label setDrawsBackground:NO];
  [content addSubview:label];
  for (NSView *control in controls) {
    [content addSubview:control];
  }
  [cancel setTitle:@"Cancel"];
  [cancel setKeyEquivalent:@"\e"];
  [cancel setTarget:NSApp];
  [cancel setAction:@selector(abortModal)];
  [content addSubview:cancel];
  [go setTitle:action];
  [go setKeyEquivalent:@"\r"];
  [go setTarget:NSApp];
  [go setAction:@selector(stopModal)];
  [content addSubview:go];
  GWPlacePanelBelowMenuBar(panel);
  [panel makeKeyAndOrderFront:nil];
  for (NSView *control in controls) {
    if ([control isKindOfClass:[NSTextField class]] && [(NSTextField *)control isEditable]) {
      [panel makeFirstResponder:control];
      break;
    }
  }
  answer = [NSApp runModalForWindow:panel];
  [panel orderOut:nil];
  return answer == NSModalResponseStop;
}

static NSTextField *Field(NSRect frame, BOOL secure)
{
  NSTextField *field = secure ? [[NSSecureTextField alloc] initWithFrame:frame]
                              : [[NSTextField alloc] initWithFrame:frame];
  [field setEditable:YES];
  [field setBezeled:YES];
  return field;
}

static NSTextField *Caption(NSRect frame, NSString *text)
{
  NSTextField *caption = [[NSTextField alloc] initWithFrame:frame];
  [caption setStringValue:text];
  [caption setEditable:NO];
  [caption setSelectable:NO];
  [caption setBezeled:NO];
  [caption setDrawsBackground:NO];
  [caption setAlignment:NSRightTextAlignment];
  return caption;
}

/* Fills the address field from the recent servers menu. */
@interface GWRecentServerTarget : NSObject
@property (nonatomic, weak) NSTextField *field;
@end

@implementation GWRecentServerTarget
- (void)pickRecent:(NSPopUpButton *)sender
{
  NSString *title = [[sender selectedItem] representedObject];
  if (title != nil) {
    [_field setStringValue:title];
  }
}
@end

@interface GWNetworkCommands ()
+ (void)connectTo:(GWServerAddress *)address;
+ (void)showRefusedLink:(NSString *)reason;
+ (void)showLinkDialog:(NSString *)text;
@end

@implementation GWNetworkCommands

+ (NSArray *)recentServers
{
  NSArray *recent = [[NSUserDefaults standardUserDefaults] arrayForKey:RecentServersKey];
  return [recent isKindOfClass:[NSArray class]] ? recent : @[];
}

+ (void)rememberServer:(GWServerAddress *)address
{
  NSMutableArray *recent = [[self recentServers] mutableCopy];
  NSString *url = [address URLString];

  [recent removeObject:url];
  [recent insertObject:url atIndex:0];
  while ([recent count] > RecentServersKept) {
    [recent removeLastObject];
  }
  [[NSUserDefaults standardUserDefaults] setObject:recent forKey:RecentServersKey];
}

/* S-NET-201: the address typed, nil when cancelled. */
+ (NSString *)askForAddressStartingWith:(NSString *)text
{
  NSTextField *field = Field(NSMakeRect(20, 86, 380, 24), NO);
  NSPopUpButton *recent = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(20, 52, 220, 24)
                                                     pullsDown:YES];
  GWRecentServerTarget *target = [[GWRecentServerTarget alloc] init];
  NSArray *servers = [self recentServers];

  /* With nothing to offer yet the field holds the usual scheme, so only
   * the host is left to type. */
  [field setStringValue:text ?: [servers firstObject] ?: @"sftp://"];
  [recent addItemWithTitle:@"Recent Servers"];
  for (NSString *url in servers) {
    [recent addItemWithTitle:url];
    [[recent lastItem] setRepresentedObject:url];
  }
  [recent setEnabled:[servers count] > 0];
  target.field = field;
  [recent setTarget:target];
  [recent setAction:@selector(pickRecent:)];
  if (!RunPanel(@"Connect to Server", @"Server Address:", @[ field, recent ], @"Connect", 160)) {
    return nil;
  }
  return [field stringValue];
}

/* S-NET-402: name, password and guest; NO when cancelled (S-NET-403). */
+ (BOOL)askCredentialsFor:(GWServerAddress *)address
                     user:(NSString **)user
                 password:(NSString **)password
                    guest:(BOOL *)guest
{
  NSTextField *name = Field(NSMakeRect(110, 96, 290, 24), NO);
  NSTextField *secret = Field(NSMakeRect(110, 64, 290, 24), YES);
  NSButton *asGuest = [[NSButton alloc] initWithFrame:NSMakeRect(110, 40, 290, 20)];
  NSMutableArray *controls = [NSMutableArray
      arrayWithObjects:Caption(NSMakeRect(10, 98, 94, 20), @"Name:"), name,
                       Caption(NSMakeRect(10, 66, 94, 20), @"Password:"), secret, nil];

  [name setStringValue:address.user ?: NSUserName()];
  [asGuest setButtonType:NSSwitchButton];
  [asGuest setTitle:@"Connect as Guest"];
  if (address.protocol == GWNetworkProtocolSMB) {
    [controls addObject:asGuest];
  }
  if (!RunPanel(@"Connect to Server",
                [NSString stringWithFormat:@"Enter your name and password for the server \"%@\".",
                                           address.host],
                controls, @"Connect", 180)) {
    return NO;
  }
  *guest = [asGuest state] == NSOnState;
  *user = [name stringValue];
  *password = [secret stringValue];
  return YES;
}

/* S-NET-204: the share to connect to; nil when cancelled. */
+ (NSString *)askShareOf:(GWServerAddress *)address among:(NSArray *)shares
{
  NSTextField *typed = Field(NSMakeRect(20, 60, 380, 24), NO);
  NSPopUpButton *list = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(20, 60, 380, 24)
                                                   pullsDown:NO];
  BOOL listed = [shares count] > 0;
  NSString *prompt =
      listed ? [NSString stringWithFormat:@"Select the share to connect to on \"%@\".",
                                          [address displayName]]
             : [NSString stringWithFormat:@"Type the name of the share to connect to on \"%@\".",
                                          [address displayName]];

  [list addItemsWithTitles:shares ?: @[]];
  if (!RunPanel(@"Connect to Server", prompt, @[ listed ? list : typed ], @"Connect", 120)) {
    return nil;
  }
  return listed ? [list titleOfSelectedItem] : [typed stringValue];
}

#pragma mark Connecting (S-NET-301 to S-NET-307)

+ (GWNetworkMounter *)mounter
{
  static GWNetworkMounter *mounter;
  if (mounter == nil) {
    mounter = [[GWNetworkMounter alloc] initWithSystem:GWCurrentSystem()];
  }
  return mounter;
}

/* On a worker: the attempt blocks for up to its deadline. */
+ (void)attempt:(NSDictionary *)request
{
  @autoreleasepool {
    GWServerAddress *address = [request objectForKey:@"address"];
    NSString *point = nil, *message = nil;
    GWMountResult result = [[self mounter] mount:address
                                            user:[request objectForKey:@"user"]
                                        password:[request objectForKey:@"password"]
                                           guest:[[request objectForKey:@"guest"] boolValue]
                                      mountPoint:&point
                                           error:&message];
    NSMutableDictionary *answer = [NSMutableDictionary dictionary];
    [answer setObject:address forKey:@"address"];
    [answer setObject:@(result) forKey:@"result"];
    if (point != nil) {
      [answer setObject:point forKey:@"point"];
    }
    if (message != nil) {
      [answer setObject:message forKey:@"message"];
    }
    if (result == GWMountNeedsShare) {
      NSArray *shares = [[self mounter] sharesOfServer:address];
      if (shares != nil) {
        [answer setObject:shares forKey:@"shares"];
      }
    }
    /* S-NET-306: everything else happens on the main thread. */
    [self performSelectorOnMainThread:@selector(attemptEnded:)
                           withObject:answer
                        waitUntilDone:NO
                                modes:@[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
  }
}

+ (void)startAttempt:(NSDictionary *)request
{
  [NSThread detachNewThreadSelector:@selector(attempt:) toTarget:self withObject:request];
}

+ (void)connectTo:(GWServerAddress *)address
{
  [self startAttempt:@{ @"address" : address }];
}

+ (void)attemptEnded:(NSDictionary *)answer
{
  GWServerAddress *address = [answer objectForKey:@"address"];
  NSString *user = nil, *password = nil, *share;
  BOOL guest = NO;

  switch ((GWMountResult)[[answer objectForKey:@"result"] integerValue]) {
    case GWMountDone: {
      GWAppDelegate *owner = (GWAppDelegate *)[NSApp delegate];
      [self rememberServer:address];
      if ([owner isKindOfClass:[GWAppDelegate class]]) {
        [owner openFolderAtPath:[answer objectForKey:@"point"] newBrowser:NO];
      }
      break;
    }
    case GWMountNeedsPassword:
      if ([self askCredentialsFor:address user:&user password:&password guest:&guest]) {
        NSMutableDictionary *request = [NSMutableDictionary dictionaryWithObject:address
                                                                          forKey:@"address"];
        [request setObject:@(guest) forKey:@"guest"];
        if (!guest) {
          [request setObject:user forKey:@"user"];
          [request setObject:password forKey:@"password"];
        }
        [self startAttempt:request];
      }
      break;
    case GWMountNeedsShare:
      share = [self askShareOf:address among:[answer objectForKey:@"shares"]];
      if ([share length] > 0) {
        [self connectTo:[address addressWithShare:share]];
      }
      break;
    case GWMountFailed:
      /* S-NET-501: one alert, after every route was tried. */
      NSRunAlertPanel(@"Connect to Server", @"The server \"%@\" cannot be connected: %@", @"OK",
                      nil, nil, [address displayName], [answer objectForKey:@"message"] ?: @"");
      break;
  }
}

+ (BOOL)openNetworkEntry:(NSString *)path
{
  GWNetworkFolder *folder =
      Folder ?: [[GWNetworkFolder alloc] initWithPath:[GWNetworkFolder defaultPath]];

  if (![folder isEntry:path]) {
    return NO;
  }
  /* S-NET-104: the services come in order of preference. */
  for (NSString *url in [folder servicesOfEntry:path]) {
    GWServerAddress *address = [GWServerAddress addressWithString:url error:NULL];
    if (address != nil) {
      [self connectTo:[address addressNamed:[path lastPathComponent]
                                  reachedAt:[folder addressOfEntry:path]]];
      return YES;
    }
  }
  return NO;
}

+ (BOOL)openLink:(NSString *)link
{
  NSString *text = nil;
  NSString *reason = nil;
  SEL show = @selector(showLinkDialog:);
  NSString *shown = nil;

  switch (GWRouteOfLink(link, &text, &reason)) {
    case GWLinkRouteElsewhere:
      return NO;
    case GWLinkRouteRefused:
      /* Not handed on: the URL opener would send it back here. */
      show = @selector(showRefusedLink:);
      shown = reason ?: @"";
      break;
    case GWLinkRouteConnectDialog:
      shown = text;
      break;
  }
  /* On a later turn, in the modes of a request: the dialog is modal and a
   * caller of the Distributed Objects service must not wait on it. */
  [[NSRunLoop mainRunLoop] performSelector:show
                                    target:self
                                  argument:shown
                                     order:0
                                     modes:@[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
  return YES;
}

+ (void)showRefusedLink:(NSString *)reason
{
  NSRunAlertPanel(@"Connect to Server", @"%@", @"OK", nil, nil, reason ?: @"");
}

+ (void)showLinkDialog:(NSString *)text
{
  [NSApp activateIgnoringOtherApps:YES];
  [(GWAppDelegate *)[NSApp delegate] connectToServerStartingWith:text];
}

@end

#pragma mark Application commands

@implementation GWAppDelegate (GWNetwork)

- (void)startNetworkBrowsing
{
  NSString *base = [[GWNetworkFolder defaultPath] stringByDeletingLastPathComponent];

  if (Browser != nil) {
    return;
  }
  Folder = [[GWNetworkFolder alloc] initWithPath:[GWNetworkFolder defaultPath]];
  /* The folder starts empty: entries of an earlier session may be stale. */
  [Folder showHosts:@[]];
  Browser = [[GWNetworkBrowser alloc] initWithHandler:^(NSArray *hosts) {
    [Folder showHosts:hosts];
  }];
  Browser.cachePath = [base stringByAppendingPathComponent:@"NetworkHosts.plist"];
  [Browser startAfterDelay:BrowseDelay];
}

- (void)connectToServer:(id)sender
{
  [self connectToServerStartingWith:nil];
}

- (void)connectToServerStartingWith:(NSString *)text
{
  NSString *typed = [GWNetworkCommands askForAddressStartingWith:text];
  NSString *error = nil;
  GWServerAddress *address;

  if ([typed length] == 0) {
    return;
  }
  address = [GWServerAddress addressWithString:typed error:&error];
  if (address == nil) {
    NSRunAlertPanel(@"Connect to Server", @"%@", @"OK", nil, nil, error);
    return;
  }
  [GWNetworkCommands connectTo:address];
}

- (BOOL)application:(NSApplication *)application openURL:(NSURL *)url
{
  /* Only the scheme the bundle declares arrives here. */
  return [GWNetworkCommands openLink:[url absoluteString]];
}

- (NSArray *)selectedPathsOfCommandTargetUpTo:(NSUInteger)limit
{
  id target = [self commandTarget];
  GWItemCollectionController *collection =
      [target respondsToSelector:@selector(collection)] ? [target collection] : nil;
  return [[collection selectedItemsUpTo:limit] valueForKey:@"path"] ?: @[];
}

- (BOOL)canWriteImageToDisk
{
  /* Validated on every event, and exactly one path qualifies: a second one
   * is enough to say no, so a large selection is not listed. */
  return [GWImageWriter canWritePaths:[self selectedPathsOfCommandTargetUpTo:2]];
}

- (void)writeImageToDisk:(id)sender
{
  NSArray *paths = [self selectedPathsOfCommandTargetUpTo:NSUIntegerMax];
  if ([GWImageWriter canWritePaths:paths]) {
    [GWImageWriter writeImageAtPath:[paths firstObject]];
  }
}

@end
