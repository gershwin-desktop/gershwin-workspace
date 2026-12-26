/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Go > Connect to Server (Network.md 1.4, 1.5): the window with its recent
 * and favorite servers and its buttons (S-NET-201, S-NET-207), the ending of the credentials panel
 * by Cancel (S-NET-403) and that a mount attempt runs on a worker and hands its result to the main
 * thread (S-NET-306).  The panels are driven from a timer of the modal run loop; no server is
 * contacted. */

#import "../Platform/ApplicationTestSupport.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <GWPlatform/GWPlatform.h>
#import <objc/runtime.h>

#import "../../Workspace/GWConnectToServerPanel.h"
#import "../../Workspace/GWServerStore.h"

extern Class ShimCommands(void);
extern void ShimReplace(SEL selector, IMP replacement);
extern void ShimRestore(SEL selector);

/* What a modal panel held when the timer looked at it. */
static NSMutableArray *Seen;
static BOOL PressCancel;

static void Collect(NSView *view, NSMutableArray *found)
{
  [found addObject:view];
  for (NSView *sub in [view subviews]) {
    Collect(sub, found);
  }
}

@interface PanelDriver : NSObject
- (void)look:(NSTimer *)timer;
@end

@implementation PanelDriver
- (void)look:(NSTimer *)timer
{
  NSWindow *panel = [NSApp modalWindow];
  if (panel == nil) {
    return;
  }
  NSMutableArray *views = [NSMutableArray array];
  Collect([panel contentView], views);
  NSMutableArray *buttons = [NSMutableArray array];
  for (NSView *view in views) {
    if ([view isKindOfClass:[NSButton class]] && ![view isKindOfClass:[NSPopUpButton class]]) {
      [buttons addObject:view];
    }
  }
  NSMutableArray *texts = [NSMutableArray array];
  for (NSView *view in views) {
    if ([view isKindOfClass:[NSTextField class]]) {
      [texts addObject:[(NSTextField *)view stringValue]];
    }
    else if ([view isKindOfClass:[NSTextView class]]) {
      [texts addObject:[(NSTextView *)view string]];
    }
  }
  NSMutableDictionary *seen = [NSMutableDictionary dictionary];
  [seen setObject:[panel title] forKey:@"title"];
  [seen setObject:[texts componentsJoinedByString:@" "] forKey:@"text"];
  [seen setObject:[buttons valueForKey:@"title"] forKey:@"buttons"];
  [seen setObject:[buttons valueForKey:@"keyEquivalent"] forKey:@"keys"];
  [Seen addObject:seen];
  [timer invalidate];
  NSButton *connect = nil;
  for (NSButton *button in buttons) {
    if ([[button keyEquivalent] isEqual:@"\r"]) {
      connect = button;
    }
  }
  if (PressCancel) {
    /* The Cancel button is not clicked: the answer it stands for is given
     * directly, so only what follows a cancelled panel is tested. */
    [NSApp stopModalWithCode:NSModalResponseAbort];
  }
  else {
    [connect performClick:nil];
  }
  /* The modal loop looks at its state only when an event comes. */
  [NSApp postEvent:[NSEvent otherEventWithType:NSApplicationDefined
                                      location:NSZeroPoint
                                 modifierFlags:0
                                     timestamp:0
                                  windowNumber:0
                                       context:nil
                                       subtype:0
                                         data1:0
                                         data2:0]
           atStart:YES];
}
@end

/* Runs block with a panel driver watching the modal loop. */
static void WithDriver(BOOL cancel, void (^block)(void))
{
  PressCancel = cancel;
  PanelDriver *driver = [[[PanelDriver alloc] init] autorelease];
  NSTimer *timer = [NSTimer timerWithTimeInterval:0.2
                                           target:driver
                                         selector:@selector(look:)
                                         userInfo:nil
                                          repeats:YES];
  [[NSRunLoop currentRunLoop] addTimer:timer forMode:NSModalPanelRunLoopMode];
  [[NSRunLoop currentRunLoop] addTimer:timer forMode:NSDefaultRunLoopMode];
  block();
  [timer invalidate];
}

static int Attempts;
static GWNetworkMounter *Stub;
static volatile BOOL Ended;
static volatile BOOL EndedOnMain;

static NSDictionary *LastRequest;

static void CountAttempt(id self, SEL _cmd, NSDictionary *request)
{
  Attempts++;
  [LastRequest release];
  LastRequest = [request retain];
}

static GWNetworkMounter *GiveStub(id self, SEL _cmd)
{
  return Stub;
}

static void NoteEnded(id self, SEL _cmd, NSDictionary *result)
{
  EndedOnMain = [NSThread isMainThread];
  Ended = YES;
}

/* Answers by name which of its calls were made, and on which thread. */
@interface StubMounter : GWNetworkMounter
@property (nonatomic) BOOL askedOnMain;
@property (nonatomic) BOOL askedAtAll;
@end

@implementation StubMounter
- (GWMountResult)mount:(GWServerAddress *)address
                  user:(NSString *)user
              password:(NSString *)password
                 guest:(BOOL)guest
            algorithms:(NSDictionary *)algorithms
              remember:(BOOL)remember
              proposal:(NSDictionary **)proposal
            mountPoint:(NSString **)mountPoint
                 error:(NSString **)message
{
  self.askedAtAll = YES;
  self.askedOnMain = [NSThread isMainThread];
  *message = @"stand-in";
  return GWMountFailed;
}
@end

int main(void)
{
  NSString *home = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwconnect-%@",
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:home
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  /* The recent servers are a defaults key: keep it out of the real ones. */
  setenv("GNUSTEP_USER_DEFAULTS_DIR",
         [[home stringByAppendingPathComponent:@"Defaults"] fileSystemRepresentation], 1);
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  Seen = [[NSMutableArray alloc] init];
  Class commands = ShimCommands();

  START_SET("S-NET-201 S-NET-207 the Connect to Server window")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults removeObjectForKey:@"GWRecentServers"];
  [defaults removeObjectForKey:@"GWFavoriteServers"];
  GWServerStore *store = [[[GWServerStore alloc] initWithDefaults:defaults] autorelease];
  GWConnectToServerPanel *panel =
      [[[GWConnectToServerPanel alloc] initWithStore:store] autorelease];
  __block NSString *connected = nil;
  __block BOOL browsed = NO;
  panel.connectHandler = ^(NSString *address) {
    connected = [address copy];
  };
  panel.browseHandler = ^{
    browsed = YES;
  };
  /* With no server connected yet the field starts with the scheme the old
   * application suggested, so the user only types the host. */
  [panel showWithAddress:nil];
  NSWindow *window = [panel window];
  PASS([window isVisible] && [NSApp modalWindow] == nil,
       "the window shows, and it is no modal panel: the application goes on");
  PASS_EQUAL([window title], @"Connect to Server", "the window is titled Connect to Server");
  PASS_EQUAL([panel address], @"sftp://", "with no recent server the address starts as sftp://");

  NSMutableArray *views = [NSMutableArray array];
  Collect([window contentView], views);
  NSMutableArray *titles = [NSMutableArray array];
  NSButton *connect = nil;
  NSPopUpButton *recent = nil;
  for (NSView *view in views) {
    if ([view isKindOfClass:[NSPopUpButton class]]) {
      recent = (NSPopUpButton *)view;
    }
    else if ([view isKindOfClass:[NSButton class]]) {
      [titles addObject:[(NSButton *)view title]];
      if ([[(NSButton *)view keyEquivalent] isEqual:@"\r"]) {
        connect = (NSButton *)view;
      }
    }
  }
  PASS([titles containsObject:@"+"] && [titles containsObject:@"Remove"] &&
           [titles containsObject:@"Browse"] && [titles containsObject:@"Connect"],
       "the window has +, Remove, Browse and Connect");
  PASS_EQUAL([connect title], @"Connect", "Return is Connect's key");
  PASS(recent != nil && ![recent isEnabled], "the recent servers wait until one was connected");

  for (int i = 0; i < 3; i++) {
    [store rememberServer:[NSString stringWithFormat:@"smb://host%d/share", i]];
  }
  [window orderOut:nil];
  [panel showWithAddress:nil];
  PASS_EQUAL([panel address], @"smb://host2/share", "the window starts with the last server");
  NSArray *menu = [recent itemTitles];
  PASS([recent isEnabled] && [menu count] == 6 &&
           [[menu objectAtIndex:1] isEqual:@"smb://host2/share"] &&
           [[menu lastObject] isEqual:@"Clear Recent Servers"],
       "the clock lists the recent servers, newest first, and Clear Recent Servers");
  [recent selectItemAtIndex:3];
  [panel pickRecent:recent];
  PASS_EQUAL([panel address], @"smb://host0/share", "a recent server chosen is the address");

  [panel setAddress:@"nas.local"];
  [panel addFavorite:nil];
  PASS_EQUAL([store favoriteServers], (@[ @"smb://nas.local" ]),
             "+ adds the address to the favorite servers, written the one way");
  [panel removeFavorite:nil];
  PASS([[store favoriteServers] count] == 0, "Remove takes the selected favorite away");

  [panel browse:nil];
  PASS(browsed, "Browse goes to the Network window");

  [panel setAddress:@"office-pc"];
  [connect performClick:nil];
  PASS_EQUAL(connected, @"smb://office-pc", "Connect hands on the address, a bare host as SMB");
  PASS(![window isVisible], "Connect closes the window");

  /* S-NET-206: a link filled in is the address, not the last server. */
  [panel showWithAddress:@"sftp://ada@pi.local:2222"];
  PASS_EQUAL([panel address], @"sftp://ada@pi.local:2222",
             "the address field starts with the link's host, port and user");
  [window performClose:nil];
  PASS(![window isVisible], "the close button closes the window");
  END_SET("S-NET-201 S-NET-207 the Connect to Server window")

  START_SET("S-NET-403 Cancel in the credentials panel ends the attempt quietly")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  Attempts = 0;
  ShimReplace(NSSelectorFromString(@"startAttempt:"), (IMP)CountAttempt);
  [Seen removeAllObjects];
  NSDictionary *answer = @{
    @"address" : [GWServerAddress addressWithString:@"smb://secret.example/share" error:NULL],
    @"result" : @(GWMountNeedsPassword)
  };
  WithDriver(YES, ^{
    [commands performSelector:NSSelectorFromString(@"attemptEnded:") withObject:answer];
  });
  PASS([Seen count] == 1 && [[[Seen firstObject] objectForKey:@"buttons"] containsObject:@"Cancel"],
       "the credentials panel was shown, and it was the only panel");
  PASS(Attempts == 0, "after Cancel no new attempt starts");
  ShimRestore(NSSelectorFromString(@"startAttempt:"));
  END_SET("S-NET-403 Cancel in the credentials panel ends the attempt quietly")

  START_SET("S-NET-501 the failure alert and the login name the server, not a folder")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  Attempts = 0;
  ShimReplace(NSSelectorFromString(@"startAttempt:"), (IMP)CountAttempt);
  NSArray *cases = @[
    @[ @"dav://127.0.0.1:8099/dav", @"\"127.0.0.1:8099\"", @"\"dav\"" ],
    @[ @"sftp://host.example/some/folder", @"\"host.example\"", @"\"folder\"" ],
    @[ @"smb://nas.example:139/Music", @"\"nas.example:139\"", @"\"Music\"" ]
  ];
  for (NSArray *one in cases) {
    GWServerAddress *failing = [GWServerAddress addressWithString:[one objectAtIndex:0] error:NULL];
    [Seen removeAllObjects];
    WithDriver(NO, ^{
      [commands performSelector:NSSelectorFromString(@"attemptEnded:")
                     withObject:@{
                       @"address" : failing,
                       @"result" : @(GWMountFailed),
                       @"message" : @"stand-in"
                     }];
    });
    NSString *text = [[Seen firstObject] objectForKey:@"text"];
    PASS([Seen count] == 1 && [text rangeOfString:[one objectAtIndex:1]].location != NSNotFound &&
             [text rangeOfString:[one objectAtIndex:2]].location == NSNotFound,
         "the failure alert for %s names the server %s (%s)", [[one objectAtIndex:0] UTF8String],
         [[one objectAtIndex:1] UTF8String], [text UTF8String]);
  }
  [Seen removeAllObjects];
  WithDriver(YES, ^{
    [commands performSelector:NSSelectorFromString(@"attemptEnded:")
                   withObject:@{
                     @"address" : [GWServerAddress addressWithString:@"dav://127.0.0.1:8099/dav"
                                                               error:NULL],
                     @"result" : @(GWMountNeedsPassword)
                   }];
  });
  PASS([[[Seen firstObject] objectForKey:@"text"] rangeOfString:@"\"127.0.0.1:8099\""].location !=
           NSNotFound,
       "the login a WebDAV server wants names the server (%s)",
       [[[Seen firstObject] objectForKey:@"text"] UTF8String]);
  PASS(Attempts == 0, "no attempt starts after an alert or a cancelled login");
  ShimRestore(NSSelectorFromString(@"startAttempt:"));
  END_SET("S-NET-501 the failure alert and the login name the server, not a folder")

  START_SET("S-NET-404 the question about older algorithms")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  Attempts = 0;
  ShimReplace(NSSelectorFromString(@"startAttempt:"), (IMP)CountAttempt);
  [Seen removeAllObjects];
  NSDictionary *proposal = @{@"KexAlgorithms" : @[ @"diffie-hellman-group14-sha1" ]};
  NSDictionary *limited = @{
    @"address" : [GWServerAddress addressWithString:@"sftp://old.example/srv" error:NULL],
    @"result" : @(GWMountNeedsAlgorithms),
    @"proposal" : proposal,
    @"attempt" : @7
  };
  WithDriver(YES, ^{
    [commands performSelector:NSSelectorFromString(@"attemptEnded:") withObject:limited];
  });
  NSArray *buttons = [[Seen firstObject] objectForKey:@"buttons"];
  PASS([Seen count] == 1 && [buttons containsObject:@"Connect"] &&
           [buttons containsObject:@"Cancel"] &&
           [buttons containsObject:@"Remember for this server"],
       "a server limited to older algorithms asks first, with Connect, Cancel and Remember");
  PASS(Attempts == 0, "Cancel connects no more");
  [Seen removeAllObjects];
  WithDriver(NO, ^{
    [commands performSelector:NSSelectorFromString(@"attemptEnded:") withObject:limited];
  });
  PASS(Attempts == 1 && [[LastRequest objectForKey:@"algorithms"] isEqual:proposal] &&
           [[LastRequest objectForKey:@"remember"] boolValue] &&
           [[LastRequest objectForKey:@"attempt"] isEqual:@7],
       "Connect tries again with them, remembered by default");
  ShimRestore(NSSelectorFromString(@"startAttempt:"));
  END_SET("S-NET-404 the question about older algorithms")

  START_SET("S-NET-306 the worker hands the result to the main thread")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  StubMounter *stub = [[[StubMounter alloc] initWithSystem:GWCurrentSystem()] autorelease];
  Stub = stub;
  ShimReplace(NSSelectorFromString(@"mounter"), (IMP)GiveStub);
  ShimReplace(NSSelectorFromString(@"attemptEnded:"), (IMP)NoteEnded);
  [commands performSelector:NSSelectorFromString(@"connectTo:")
                 withObject:[GWServerAddress addressWithString:@"sftp://host.example/x"
                                                         error:NULL]];
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow:5];
  while (!Ended && [until timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  PASS(Ended && stub.askedAtAll && !stub.askedOnMain, "the mount itself runs off the main thread");
  PASS(EndedOnMain,
       "what the mount changes (recent servers, windows, alerts) runs on the main thread");
  ShimRestore(NSSelectorFromString(@"mounter"));
  ShimRestore(NSSelectorFromString(@"attemptEnded:"));
  END_SET("S-NET-306 the worker hands the result to the main thread")

  [[NSFileManager defaultManager] removeItemAtPath:home error:NULL];
  [pool release];
  return 0;
}
