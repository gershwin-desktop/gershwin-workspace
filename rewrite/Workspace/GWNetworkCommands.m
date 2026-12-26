/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWNetworkCommands.h"
#import "GWAlert.h"
#import "GWConnectToServerPanel.h"
#import "GWImageWriteOperation.h"
#import "GWItemCollectionController.h"
#import "GWLibraryOffer.h"
#import "GWLocalization.h"
#import "GWNetworkHeader.h"
#import "GWNetworkPictures.h"
#import "GWPanelMetrics.h"
#import "GWServerStore.h"
#import "GWSidebar.h"

#import <GWPlatform/GWPlatform.h>

/* S-NET-002: discovery waits for the session's windows. */
static const NSTimeInterval BrowseDelay = 3.0;
/* S-NET-112: a server's shares are listed again when its window shows it
 * after this long. */
static const NSTimeInterval SharesFreshFor = 30.0;
/* The width of the captions of the credentials sheet, right aligned. */
static const CGFloat CaptionWidth = 90;
/* A message of up to two lines in the System Font. */
static const CGFloat MessageHeight = 34;

NSString *const GWNetworkUserDidChangeNotification = @"GWNetworkUserDidChange";

static GWNetworkBrowser *Browser;
/* Main thread only: the hosts discovery found, and the hosts the test
 * protocol added (S-NET-111 contract tests); the folder shows both. */
static NSArray *Discovered;
static NSArray *TestHosts;

/* Main thread only.  Server entry path -> user name; -> password, kept for
 * the session in memory only (S-NET-402); -> date shares were listed;
 * -> mount points of its shares (S-NET-114). */
static NSMutableDictionary *Users;
static NSMutableDictionary *Passwords;
static NSMutableDictionary *Listed;
static NSMutableDictionary *Mounts;
/* Attempt number -> the window a share was opened from (weakly). */
static NSMapTable *Requesters;
static NSUInteger LastAttempt;

static NSMutableDictionary *Table(NSMutableDictionary *__strong *table)
{
  if (*table == nil) {
    *table = [NSMutableDictionary dictionary];
  }
  return *table;
}

/* What the commands ask of a folder window, without naming its class. */
@protocol GWNetworkViewer <NSObject>
- (void)showFolderFromChrome:(NSString *)path;
- (BOOL)spatial;
@end

#pragma mark Panels

static NSTextField *Caption(NSRect frame, NSString *text, NSTextAlignment alignment)
{
  NSTextField *caption = [[NSTextField alloc] initWithFrame:frame];
  [caption setStringValue:text];
  [caption setEditable:NO];
  [caption setSelectable:NO];
  [caption setBezeled:NO];
  [caption setDrawsBackground:NO];
  [caption setFont:[NSFont systemFontOfSize:GWMetricsSystemFontSize]];
  [caption setAlignment:alignment];
  return caption;
}

static NSTextField *Field(NSRect frame, BOOL secure)
{
  NSTextField *field = secure ? [[NSSecureTextField alloc] initWithFrame:frame]
                              : [[NSTextField alloc] initWithFrame:frame];
  [field setEditable:YES];
  [field setBezeled:YES];
  [field setFont:[NSFont systemFontOfSize:GWMetricsSystemFontSize]];
  return field;
}

static NSButton *PushButton(NSString *title, NSRect frame, NSString *key, SEL action)
{
  NSButton *button = [[NSButton alloc] initWithFrame:frame];
  [button setTitle:title];
  [button setFont:[NSFont systemFontOfSize:GWMetricsSystemFontSize]];
  [button setBezelStyle:NSRoundedBezelStyle];
  [button setKeyEquivalent:key];
  [button setTarget:NSApp];
  [button setAction:action];
  return button;
}

/* A dialog laid out by the classic metrics: controls (laid out by the
 * caller in a content height of height) above Cancel and a default button
 * at the bottom right; a sheet on window when there is one.  YES for the
 * default button. */
static BOOL RunDialog(NSString *title, NSArray *controls, NSString *action, CGFloat height,
                      NSWindow *window)
{
  CGFloat width = GWMetricsWindowMinWidth;
  NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, width, height)
                                              styleMask:NSTitledWindowMask
                                                backing:NSBackingStoreBuffered
                                                  defer:YES];
  NSView *content = [panel contentView];
  CGFloat x = width - GWMetricsContentSideMargin - GWMetricsButtonMinWidth;
  NSButton *go = PushButton(
      action,
      NSMakeRect(x, GWMetricsContentBottomMargin, GWMetricsButtonMinWidth, GWMetricsButtonHeight),
      @"\r", @selector(stopModal));
  NSButton *cancel = PushButton(GWLocalized(@"Cancel", @"button"),
                                NSMakeRect(x - GWMetricsButtonSpacing - GWMetricsButtonMinWidth,
                                           GWMetricsContentBottomMargin, GWMetricsButtonMinWidth,
                                           GWMetricsButtonHeight),
                                @"\e", @selector(abortModal));
  NSInteger answer;

  [panel setTitle:title];
  for (NSView *control in controls) {
    [content addSubview:control];
  }
  [content addSubview:cancel];
  [content addSubview:go];
  if (window == nil) {
    GWPlacePanelBelowMenuBar(panel);
    [panel makeKeyAndOrderFront:nil];
  }
  else {
    [NSApp beginSheet:panel
        modalForWindow:window
         modalDelegate:nil
        didEndSelector:NULL
           contextInfo:NULL];
  }
  for (NSView *control in controls) {
    if ([control isKindOfClass:[NSTextField class]] && [(NSTextField *)control isEditable]) {
      [panel makeFirstResponder:control];
      break;
    }
  }
  answer = [NSApp runModalForWindow:panel];
  if (window != nil) {
    [NSApp endSheet:panel];
  }
  [panel orderOut:nil];
  return answer == NSModalResponseStop;
}

/* Switches the name and password fields with the guest choice. */
@interface GWGuestChoice : NSObject
@property (nonatomic, weak) NSTextField *name;
@property (nonatomic, weak) NSTextField *password;
@property (nonatomic, weak) NSButton *guest;
@property (nonatomic, weak) NSButton *registered;
@end

@implementation GWGuestChoice
- (void)choose:(NSButton *)sender
{
  BOOL guest = sender == _guest;
  [_guest setState:guest ? NSOnState : NSOffState];
  [_registered setState:guest ? NSOffState : NSOnState];
  [_name setEnabled:!guest];
  [_password setEnabled:!guest];
}
@end

@interface GWNetworkCommands ()
+ (void)connectTo:(GWServerAddress *)address;
+ (void)showRefusedLink:(NSString *)reason;
+ (void)showLinkDialog:(NSString *)text;
@end

@implementation GWNetworkCommands

#pragma mark Recent servers (S-NET-201)

+ (NSArray *)recentServers
{
  return [[GWServerStore sharedStore] recentServers];
}

+ (void)rememberServer:(GWServerAddress *)address
{
  [[GWServerStore sharedStore] rememberServer:[address URLString]];
}

/* S-NET-402, S-NET-113: name, password and, for SMB, the guest; NO when
 * cancelled (S-NET-403).  A sheet on window when there is one. */
+ (BOOL)askCredentialsFor:(GWServerAddress *)address
                     user:(NSString **)user
                 password:(NSString **)password
                    guest:(BOOL *)guest
                   window:(NSWindow *)window
                  picture:(NSImage *)picture
{
  BOOL smb = address.protocol == GWNetworkProtocolSMB;
  CGFloat width = GWMetricsWindowMinWidth;
  CGFloat fieldLeft = GWMetricsTextLeft + CaptionWidth + GWMetricsLabelGap;
  CGFloat fieldWidth = width - GWMetricsContentSideMargin - fieldLeft;
  CGFloat y = GWMetricsContentBottomMargin + GWMetricsButtonHeight + GWMetricsGroupGap;
  NSTextField *secret = Field(NSMakeRect(fieldLeft, y, fieldWidth, GWMetricsTextFieldHeight), YES);
  NSTextField *name;
  NSButton *asGuest = nil, *registered = nil;
  NSMutableArray *controls = [NSMutableArray array];
  GWGuestChoice *choice = [[GWGuestChoice alloc] init];
  NSImageView *icon;
  CGFloat height;

  [controls addObject:Caption(NSMakeRect(GWMetricsTextLeft, y, CaptionWidth, GWMetricsLabelHeight),
                              GWLocalized(@"Password:", @"label"), NSRightTextAlignment)];
  [controls addObject:secret];
  y += GWMetricsTextFieldHeight + GWMetricsLabelGap;
  name = Field(NSMakeRect(fieldLeft, y, fieldWidth, GWMetricsTextFieldHeight), NO);
  [controls addObject:Caption(NSMakeRect(GWMetricsTextLeft, y, CaptionWidth, GWMetricsLabelHeight),
                              GWLocalized(@"Name:", @"label"), NSRightTextAlignment)];
  [controls addObject:name];
  y += GWMetricsTextFieldHeight;
  if (smb) {
    /* Connect as: (o) Guest  ( ) Registered User, the guest first. */
    y += GWMetricsControlGap;
    registered = [[NSButton alloc]
        initWithFrame:NSMakeRect(fieldLeft, y, fieldWidth, GWMetricsRadioButtonSize)];
    asGuest = [[NSButton alloc] initWithFrame:NSMakeRect(fieldLeft, y + GWMetricsRadioLineSpacing,
                                                         fieldWidth, GWMetricsRadioButtonSize)];
    for (NSButton *radio in @[ asGuest, registered ]) {
      [radio setButtonType:NSRadioButton];
      [radio setFont:[NSFont systemFontOfSize:GWMetricsSystemFontSize]];
      [radio setTarget:choice];
      [radio setAction:@selector(choose:)];
      [controls addObject:radio];
    }
    [asGuest setTitle:GWLocalized(@"Guest", @"radio button: connect as a guest")];
    [registered
        setTitle:GWLocalized(@"Registered User", @"radio button: connect with a user name")];
    [controls addObject:Caption(NSMakeRect(GWMetricsTextLeft, y + GWMetricsRadioLineSpacing,
                                           CaptionWidth, GWMetricsLabelHeight),
                                GWLocalized(@"Connect as:", @"label"), NSRightTextAlignment)];
    y += GWMetricsRadioLineSpacing + GWMetricsRadioButtonSize;
  }
  y += GWMetricsControlGap;
  [controls
      addObject:Caption(
                    NSMakeRect(GWMetricsTextLeft, y,
                               width - GWMetricsContentSideMargin - GWMetricsTextLeft,
                               MessageHeight),
                    [NSString
                        stringWithFormat:GWLocalized(@"Enter your name and password for the server "
                                                     @"\"%@\".",
                                                     @"password dialog"),
                                         [address serverName]],
                    NSLeftTextAlignment)];
  y += MessageHeight;
  height = MAX(y + GWMetricsContentTopMargin, GWMetricsIconTop + GWMetricsIconSide +
                                                  GWMetricsContentBottomMargin +
                                                  GWMetricsButtonHeight + GWMetricsGroupGap);
  icon = [[NSImageView alloc]
      initWithFrame:NSMakeRect(GWMetricsIconLeft, height - GWMetricsIconTop - GWMetricsIconSide,
                               GWMetricsIconSide, GWMetricsIconSide)];
  [icon setImage:picture ?: GWNetworkPicture(GWNetworkEntryHost, GWNetworkDeviceComputer)];
  [icon setImageScaling:NSImageScaleProportionallyUpOrDown];
  [controls addObject:icon];

  [name setStringValue:address.user ?: (*user ?: NSUserName())];
  choice.name = name;
  choice.password = secret;
  choice.guest = asGuest;
  choice.registered = registered;
  if (smb) {
    [choice choose:*guest ? asGuest : registered];
  }
  if (!RunDialog(GWLocalized(@"Connect to Server", @"window title"), controls,
                 GWLocalized(@"Connect", @"button"), height, window)) {
    return NO;
  }
  *guest = smb && [asGuest state] == NSOnState;
  *user = [name stringValue];
  *password = [secret stringValue];
  return YES;
}

+ (BOOL)askCredentialsFor:(GWServerAddress *)address
                     user:(NSString **)user
                 password:(NSString **)password
                    guest:(BOOL *)guest
{
  return [self askCredentialsFor:address
                            user:user
                        password:password
                           guest:guest
                          window:nil
                         picture:nil];
}

/* S-NET-404: whether to connect with the older algorithms the server is
 * limited to; remember says whether to keep them for the server.  Remember
 * starts checked, as the record of a host key does: the question is about
 * this server, and asking at every connection would only teach to click
 * Connect. */
+ (BOOL)askAlgorithms:(NSDictionary *)algorithms
            forServer:(GWServerAddress *)address
             remember:(BOOL *)remember
{
  CGFloat width = GWMetricsWindowMinWidth;
  CGFloat textWidth = width - GWMetricsContentSideMargin - GWMetricsTextLeft;
  CGFloat y = GWMetricsContentBottomMargin + GWMetricsButtonHeight + GWMetricsGroupGap;
  NSButton *keep = [[NSButton alloc]
      initWithFrame:NSMakeRect(GWMetricsTextLeft, y, textWidth, GWMetricsRadioButtonSize)];
  NSMutableArray *controls = [NSMutableArray arrayWithObject:keep];
  NSImageView *icon;
  CGFloat height;

  [keep setButtonType:NSSwitchButton];
  [keep setFont:[NSFont systemFontOfSize:GWMetricsSystemFontSize]];
  [keep
      setTitle:GWLocalized(@"Remember for this server", @"checkbox of the SFTP consent question")];
  [keep setState:NSOnState];
  y += GWMetricsRadioButtonSize + GWMetricsControlGap;
  /* Up to four lines: the algorithms are named. */
  [controls addObject:Caption(NSMakeRect(GWMetricsTextLeft, y, textWidth, 2 * MessageHeight),
                              [GWNetworkMounter questionForServer:[address serverName]
                                                       algorithms:algorithms],
                              NSLeftTextAlignment)];
  y += 2 * MessageHeight;
  height = MAX(y + GWMetricsContentTopMargin, GWMetricsIconTop + GWMetricsIconSide +
                                                  GWMetricsContentBottomMargin +
                                                  GWMetricsButtonHeight + GWMetricsGroupGap);
  icon = [[NSImageView alloc]
      initWithFrame:NSMakeRect(GWMetricsIconLeft, height - GWMetricsIconTop - GWMetricsIconSide,
                               GWMetricsIconSide, GWMetricsIconSide)];
  [icon setImage:GWNetworkPicture(GWNetworkEntryHost, GWNetworkDeviceComputer)];
  [icon setImageScaling:NSImageScaleProportionallyUpOrDown];
  [controls addObject:icon];
  if (!RunDialog(GWLocalized(@"Connect to Server", @"window title"), controls,
                 GWLocalized(@"Connect", @"button"), height, nil)) {
    return NO;
  }
  *remember = [keep state] == NSOnState;
  return YES;
}

/* S-NET-204: the share to connect to; nil when cancelled. */
+ (NSString *)askShareOf:(GWServerAddress *)address among:(NSArray *)shares
{
  CGFloat width = GWMetricsWindowMinWidth - 2 * GWMetricsContentSideMargin;
  CGFloat y = GWMetricsContentBottomMargin + GWMetricsButtonHeight + GWMetricsGroupGap;
  NSRect frame = NSMakeRect(GWMetricsContentSideMargin, y, width, GWMetricsTextFieldHeight);
  NSTextField *typed = Field(frame, NO);
  NSPopUpButton *list = [[NSPopUpButton alloc] initWithFrame:frame pullsDown:NO];
  BOOL listed = [shares count] > 0;
  NSString *prompt =
      listed
          ? [NSString stringWithFormat:GWLocalized(@"Select the share to connect to on \"%@\".",
                                                   @"share dialog"),
                                       [address displayName]]
          : [NSString
                stringWithFormat:GWLocalized(@"Type the name of the share to connect to on \"%@\".",
                                             @"share dialog"),
                                 [address displayName]];
  NSTextField *label;

  y += GWMetricsTextFieldHeight + GWMetricsLabelGap;
  label = Caption(NSMakeRect(GWMetricsContentSideMargin, y, width, GWMetricsLabelHeight), prompt,
                  NSLeftTextAlignment);
  [list addItemsWithTitles:shares ?: @[]];
  if (!RunDialog(GWLocalized(@"Connect to Server", @"window title"),
                 @[ label, listed ? list : typed ], GWLocalized(@"Connect", @"button"),
                 y + GWMetricsLabelHeight + GWMetricsContentTopMargin, nil)) {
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
    NSDictionary *proposal = nil;
    GWMountResult result = [[self mounter] mount:address
                                            user:[request objectForKey:@"user"]
                                        password:[request objectForKey:@"password"]
                                           guest:[[request objectForKey:@"guest"] boolValue]
                                      algorithms:[request objectForKey:@"algorithms"]
                                        remember:[[request objectForKey:@"remember"] boolValue]
                                        proposal:&proposal
                                      mountPoint:&point
                                           error:&message];
    NSMutableDictionary *answer = [NSMutableDictionary dictionary];
    if (proposal != nil) {
      [answer setObject:proposal forKey:@"proposal"];
    }
    /* What was allowed goes on to the attempt with a password. */
    for (NSString *key in @[ @"attempt", @"server", @"algorithms", @"remember" ]) {
      if ([request objectForKey:key] != nil) {
        [answer setObject:[request objectForKey:key] forKey:key];
      }
    }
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

/* The window a share was opened from shows it, when it is a browsing
 * window that is still there; otherwise a window opens on it. */
+ (void)showMountPoint:(NSString *)point forAttempt:(NSNumber *)attempt
{
  NSWindow *window = attempt != nil ? [Requesters objectForKey:attempt] : nil;
  id<GWNetworkViewer> viewer = (id<GWNetworkViewer>)[window windowController];
  GWAppDelegate *owner = (GWAppDelegate *)[NSApp delegate];

  if (attempt != nil) {
    [Requesters removeObjectForKey:attempt];
  }
  if ([window isVisible] && [viewer respondsToSelector:@selector(showFolderFromChrome:)] &&
      [viewer respondsToSelector:@selector(spatial)] && ![viewer spatial]) {
    [viewer showFolderFromChrome:point];
  }
  else if ([owner isKindOfClass:[GWAppDelegate class]]) {
    [owner openFolderAtPath:point newBrowser:NO];
  }
}

+ (void)attemptEnded:(NSDictionary *)answer
{
  GWServerAddress *address = [answer objectForKey:@"address"];
  NSString *server = [answer objectForKey:@"server"];
  NSString *user = server != nil ? [Users objectForKey:server] : nil;
  NSString *password = nil, *share;
  BOOL guest = server != nil && user == nil;

  switch ((GWMountResult)[[answer objectForKey:@"result"] integerValue]) {
    case GWMountDone: {
      NSString *point = [answer objectForKey:@"point"];
      [self rememberServer:address];
      if (server != nil && point != nil) {
        NSMutableArray *points = [Table(&Mounts) objectForKey:server];
        if (points == nil) {
          points = [NSMutableArray array];
          [Mounts setObject:points forKey:server];
        }
        if (![points containsObject:point]) {
          [points addObject:point];
        }
        [[NSNotificationCenter defaultCenter]
            postNotificationName:GWNetworkHostsDidChangeNotification
                          object:nil];
      }
      [self showMountPoint:point forAttempt:[answer objectForKey:@"attempt"]];
      break;
    }
    case GWMountNeedsPassword:
      if ([self askCredentialsFor:address user:&user password:&password guest:&guest]) {
        NSMutableDictionary *request = [NSMutableDictionary dictionaryWithObject:address
                                                                          forKey:@"address"];
        [request setObject:@(guest) forKey:@"guest"];
        for (NSString *key in @[ @"attempt", @"server", @"algorithms", @"remember" ]) {
          if ([answer objectForKey:key] != nil) {
            [request setObject:[answer objectForKey:key] forKey:key];
          }
        }
        if (!guest) {
          [request setObject:user forKey:@"user"];
          [request setObject:password forKey:@"password"];
        }
        if (server != nil) {
          [self setUser:guest ? nil : user password:guest ? nil : password ofServer:server];
        }
        [self startAttempt:request];
      }
      break;
    case GWMountNeedsAlgorithms: {
      /* S-NET-404: asked, then tried again with what was allowed. */
      NSDictionary *proposal = [answer objectForKey:@"proposal"];
      BOOL remember = YES;
      if ([self askAlgorithms:proposal forServer:address remember:&remember]) {
        NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:@{
          @"address" : address,
          @"algorithms" : proposal,
          @"remember" : @(remember)
        }];
        for (NSString *key in @[ @"attempt", @"server" ]) {
          if ([answer objectForKey:key] != nil) {
            [request setObject:[answer objectForKey:key] forKey:key];
          }
        }
        [self startAttempt:request];
      }
      break;
    }
    case GWMountNeedsShare:
      share = [self askShareOf:address among:[answer objectForKey:@"shares"]];
      if ([share length] > 0) {
        [self connectTo:[address addressWithShare:share]];
      }
      break;
    case GWMountFailed:
      /* S-NET-501: one alert, after every route was tried.  A helper
       * program that is not installed is offered (S-SHELL-129). */
      {
        NSString *title = GWLocalized(@"Connect to Server", @"window title");
        NSString *text = [NSString
            stringWithFormat:GWLocalized(@"The server \"%@\" cannot be connected: %@", @"alert"),
                             [address serverName], [answer objectForKey:@"message"] ?: @""];
        if (!GWOfferMissingProgram(title, text)) {
          GWShowAlert(title, text);
        }
      }
      break;
  }
}

+ (BOOL)openNetworkEntry:(NSString *)path
{
  return [self openNetworkEntry:path fromWindow:nil];
}

+ (BOOL)openNetworkEntry:(NSString *)path fromWindow:(NSWindow *)window
{
  GWNetworkFolder *folder = [GWNetworkFolder sharedFolder];
  NSString *url = [folder URLOfShare:path];
  NSString *server = [folder hostOfEntry:path];
  NSString *user = server != nil ? [Users objectForKey:server] : nil;
  GWServerAddress *address;
  NSMutableDictionary *request;

  if (url == nil) {
    return NO;
  }
  address = [GWServerAddress addressWithString:url error:NULL];
  if (address == nil) {
    return NO;
  }
  address = [address addressNamed:[server lastPathComponent]
                        reachedAt:[folder addressOfEntry:path]];
  request = [NSMutableDictionary
      dictionaryWithObjectsAndKeys:address, @"address", server, @"server", nil];
  if (user != nil) {
    [request setObject:user forKey:@"user"];
    [request setObject:[Passwords objectForKey:server] ?: @"" forKey:@"password"];
  }
  else {
    /* S-NET-402: an SMB server is tried as the guest first. */
    [request setObject:@(address.protocol == GWNetworkProtocolSMB) forKey:@"guest"];
  }
  if (window != nil) {
    NSNumber *attempt = @(++LastAttempt);
    if (Requesters == nil) {
      Requesters = [NSMapTable strongToWeakObjectsMapTable];
    }
    [Requesters setObject:window forKey:attempt];
    [request setObject:attempt forKey:@"attempt"];
  }
  [self startAttempt:request];
  return YES;
}

#pragma mark A server's shares and its user (S-NET-112, S-NET-113)

+ (BOOL)isServerFolder:(NSString *)path
{
  return [[GWNetworkFolder sharedFolder] kindOfEntry:path] == GWNetworkEntryHost;
}

+ (NSString *)userOfServer:(NSString *)server
{
  return [Users objectForKey:[server stringByStandardizingPath]];
}

+ (void)setUser:(NSString *)user password:(NSString *)password ofServer:(NSString *)server
{
  if ([user length] > 0) {
    [Table(&Users) setObject:user forKey:server];
    [Table(&Passwords) setObject:password ?: @"" forKey:server];
  }
  else {
    [Users removeObjectForKey:server];
    [Passwords removeObjectForKey:server];
  }
  [[NSNotificationCenter defaultCenter] postNotificationName:GWNetworkUserDidChangeNotification
                                                      object:server];
}

+ (void)folderShown:(NSString *)path
{
  NSString *server = [path stringByStandardizingPath];
  NSDate *listed = [Listed objectForKey:server];

  if (![self isServerFolder:server] ||
      (listed != nil && [listed timeIntervalSinceNow] > -SharesFreshFor)) {
    return;
  }
  [self listSharesOf:server];
}

+ (void)listSharesOf:(NSString *)server
{
  GWNetworkFolder *folder = [GWNetworkFolder sharedFolder];
  NSMutableDictionary *request = [NSMutableDictionary dictionaryWithObject:server forKey:@"server"];
  NSArray *services = [folder servicesOfEntry:server];

  if (services != nil) {
    [request setObject:services forKey:@"services"];
  }
  if ([folder addressOfEntry:server] != nil) {
    [request setObject:[folder addressOfEntry:server] forKey:@"address"];
  }
  if ([Users objectForKey:server] != nil) {
    [request setObject:[Users objectForKey:server] forKey:@"user"];
    [request setObject:[Passwords objectForKey:server] ?: @"" forKey:@"password"];
  }
  [Table(&Listed) setObject:[NSDate date] forKey:server];
  [NSThread detachNewThreadSelector:@selector(listShares:) toTarget:self withObject:request];
}

/* On a worker: smbclient may take its whole deadline. */
+ (void)listShares:(NSDictionary *)request
{
  @autoreleasepool {
    NSMutableArray *shares = [NSMutableArray array];
    NSString *user = [request objectForKey:@"user"];
    NSMutableArray *slow = [NSMutableArray array];
    /* An SFTP server has no shares: its home folder stands for them, shown
     * at once, while an SMB server is still asked for its list. */
    for (NSString *url in [request objectForKey:@"services"]) {
      GWServerAddress *address = [GWServerAddress addressWithString:url error:NULL];
      if (address.protocol == GWNetworkProtocolSFTP) {
        [shares addObject:[[address addressWithUser:user] URLString]];
      }
      else if (address.protocol == GWNetworkProtocolSMB) {
        [slow addObject:address];
      }
    }
    if ([shares count] > 0 || [slow count] == 0) {
      [self deliverShares:shares of:[request objectForKey:@"server"]];
    }
    for (GWServerAddress *address in slow) {
      NSArray *listed = [[self mounter] sharesOfServer:address
                                                  user:user
                                              password:[request objectForKey:@"password"]];
      [shares addObjectsFromArray:listed ?: @[]];
      [self deliverShares:shares of:[request objectForKey:@"server"]];
    }
  }
}

+ (void)deliverShares:(NSArray *)shares of:(NSString *)server
{
  [self performSelectorOnMainThread:@selector(sharesListed:)
                         withObject:@{ @"server" : server, @"shares" : [shares copy] }
                      waitUntilDone:NO
                              modes:@[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
}

+ (void)sharesListed:(NSDictionary *)answer
{
  [[GWNetworkFolder sharedFolder] showShares:[answer objectForKey:@"shares"]
                                      ofHost:[answer objectForKey:@"server"]];
}

+ (void)connectAsToServer:(NSString *)server inWindow:(NSWindow *)window
{
  GWNetworkFolder *folder = [GWNetworkFolder sharedFolder];
  NSString *url = [[folder servicesOfEntry:server] firstObject];
  GWServerAddress *address = url != nil ? [GWServerAddress addressWithString:url error:NULL] : nil;
  NSString *user = [Users objectForKey:server];
  NSString *password = nil;
  BOOL guest = user == nil;

  if (address == nil) {
    return;
  }
  address = [address addressNamed:[server lastPathComponent]
                        reachedAt:[folder addressOfEntry:server]];
  if (![self askCredentialsFor:address
                          user:&user
                      password:&password
                         guest:&guest
                        window:window
                       picture:GWNetworkPicture(GWNetworkEntryHost,
                                                [folder deviceKindOfEntry:server])]) {
    return;
  }
  [self setUser:guest ? nil : user password:guest ? nil : password ofServer:server];
  [self listSharesOf:server];
}

#pragma mark The servers shown (S-NET-110)

+ (void)showHosts
{
  NSMutableArray *all = [NSMutableArray arrayWithArray:Discovered ?: @[]];
  [all addObjectsFromArray:TestHosts ?: @[]];
  /* S-NET-114: the sidebars follow, as the hosts come and go. */
  if ([[GWNetworkFolder sharedFolder] showHosts:all]) {
    [[NSNotificationCenter defaultCenter] postNotificationName:GWNetworkHostsDidChangeNotification
                                                        object:nil];
  }
}

+ (void)addTestHosts:(NSArray *)descriptions
{
  NSDictionary *protocols = @{
    @"smb" : @(GWNetworkProtocolSMB),
    @"sftp" : @(GWNetworkProtocolSFTP),
    @"printing" : @(GWNetworkProtocolPrinting)
  };
  GWNetworkHostList *list = [[GWNetworkHostList alloc] initWithLocalAddresses:@[] localName:nil];
  NSMutableArray *hosts = [NSMutableArray arrayWithArray:TestHosts ?: @[]];

  for (NSDictionary *description in descriptions) {
    for (NSString *name in [description objectForKey:@"protocols"]) {
      NSNumber *protocol = [protocols objectForKey:name];
      GWNetworkService *service;
      if (protocol == nil) {
        continue;
      }
      service = [GWNetworkService serviceWithName:[description objectForKey:@"name"]
                                             host:nil
                                          address:[description objectForKey:@"address"]
                                         protocol:[protocol integerValue]
                                             port:0
                                           source:GWNetworkSourceMDNS];
      [list addService:[service serviceWithModel:[description objectForKey:@"model"]
                                       workgroup:[description objectForKey:@"workgroup"]]];
    }
  }
  [hosts addObjectsFromArray:[list hosts]];
  TestHosts = hosts;
  [self showHosts];
}

#pragma mark The sidebar's servers (S-NET-114)

+ (NSArray *)mountPointsOfServer:(NSString *)server
{
  NSMutableArray *points = [Mounts objectForKey:server];
  NSMutableSet *mounted = [NSMutableSet set];
  for (GWVolume *volume in [[GWVolumes systemVolumes] currentVolumes]) {
    [mounted addObject:volume.mountPoint];
  }
  for (NSString *point in [points copy]) {
    /* The share is opened inside its mount (smbnetfs mounts the server). */
    BOOL live = NO;
    for (NSString *mount in mounted) {
      if ([point isEqual:mount] || [point hasPrefix:[mount stringByAppendingString:@"/"]]) {
        live = YES;
        break;
      }
    }
    if (!live) {
      [points removeObject:point];
    }
  }
  return [points copy] ?: @[];
}

+ (void)sidebarEjectRequested:(NSNotification *)note
{
  [self ejectServer:[[note userInfo] objectForKey:GWSidebarEjectPathKey]];
}

+ (void)ejectServer:(NSString *)server
{
  NSArray *points = [self mountPointsOfServer:server];
  [Mounts removeObjectForKey:server];
  if ([points count] > 0) {
    [NSThread detachNewThreadSelector:@selector(unmount:) toTarget:self withObject:points];
  }
}

/* On a worker: an unmount of a share that stopped answering can wait. */
+ (void)unmount:(NSArray *)points
{
  @autoreleasepool {
    for (NSString *point in points) {
      NSString *mount = point;
      /* An smbnetfs share is a folder inside the server's mount. */
      for (GWVolume *volume in [[GWVolumes systemVolumes] currentVolumes]) {
        if ([point hasPrefix:[volume.mountPoint stringByAppendingString:@"/"]]) {
          mount = volume.mountPoint;
        }
      }
      [[self mounter] unmountPath:mount error:NULL];
    }
    [self performSelectorOnMainThread:@selector(unmounted:)
                           withObject:nil
                        waitUntilDone:NO
                                modes:@[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
  }
}

+ (void)unmounted:(id)unused
{
  [[NSNotificationCenter defaultCenter] postNotificationName:GWNetworkHostsDidChangeNotification
                                                      object:nil];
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
  /* On a later turn, in the modes of a request: a caller of the
   * Distributed Objects service must not wait on what it opens. */
  [[NSRunLoop mainRunLoop] performSelector:show
                                    target:self
                                  argument:shown
                                     order:0
                                     modes:@[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
  return YES;
}

+ (void)showRefusedLink:(NSString *)reason
{
  GWShowAlert(GWLocalized(@"Connect to Server", @"window title"), reason);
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
  GWNetworkFolder *folder = [GWNetworkFolder sharedFolder];

  if (Browser != nil) {
    return;
  }
  folder.pictureProvider = ^NSData *(GWNetworkEntryKind kind, GWNetworkDeviceKind device) {
    return GWNetworkPictureData(kind, device);
  };
  GWSidebarSetServerMountsSource(^NSArray *(NSString *server) {
    return [GWNetworkCommands mountPointsOfServer:server];
  });
  [[NSNotificationCenter defaultCenter] addObserver:[GWNetworkCommands class]
                                           selector:@selector(sidebarEjectRequested:)
                                               name:GWSidebarServerEjectRequestNotification
                                             object:nil];
  /* The folder starts empty: entries of an earlier session may be stale. */
  [folder showHosts:@[]];
  Browser = [[GWNetworkBrowser alloc] initWithHandler:^(NSArray *hosts) {
    Discovered = [hosts copy];
    [GWNetworkCommands showHosts];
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
  GWConnectToServerPanel *panel = [GWConnectToServerPanel sharedPanel];

  panel.connectHandler = ^(NSString *typed) {
    GWServerAddress *address = [GWServerAddress addressWithString:typed error:NULL];
    if (address != nil) {
      [GWNetworkCommands connectTo:address];
    }
  };
  panel.browseHandler = ^{
    /* Browse is Go > Network (S-NET-207). */
    [NSApp sendAction:NSSelectorFromString(@"goToNetwork:") to:nil from:nil];
  };
  [panel showWithAddress:text];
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
