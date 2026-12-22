/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Go > Connect to Server (Network.md 1.4, 1.5): the panel with its recent
 * servers and its keys (S-NET-201), the ending of the credentials panel by
 * Cancel (S-NET-403) and that a mount attempt runs on a worker and hands
 * its result to the main thread (S-NET-306).  The panels are driven from a
 * timer of the modal run loop; no server is contacted. */

#import "../Platform/ApplicationTestSupport.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <GWPlatform/GWPlatform.h>
#import <objc/runtime.h>

extern Class ShimCommands(void);
extern void ShimReplace(SEL selector, IMP replacement);
extern void ShimRestore(SEL selector);

/* What a modal panel held when the timer looked at it. */
static NSMutableArray *Seen;
static NSString *ChosenRecent;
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
  NSPopUpButton *recent = nil;
  for (NSView *view in views) {
    if ([view isKindOfClass:[NSPopUpButton class]]) {
      recent = (NSPopUpButton *)view;
    }
    else if ([view isKindOfClass:[NSButton class]]) {
      [buttons addObject:view];
    }
  }
  NSMutableDictionary *seen = [NSMutableDictionary dictionary];
  [seen setObject:[panel title] forKey:@"title"];
  [seen setObject:[buttons valueForKey:@"title"] forKey:@"buttons"];
  [seen setObject:[buttons valueForKey:@"keyEquivalent"] forKey:@"keys"];
  if (recent != nil) {
    [seen setObject:[recent itemTitles] forKey:@"recent"];
    [seen setObject:@([recent isEnabled]) forKey:@"recentEnabled"];
  }
  [Seen addObject:seen];
  [timer invalidate];
  NSButton *connect = nil;
  for (NSButton *button in buttons) {
    if ([[button keyEquivalent] isEqual:@"\r"]) {
      connect = button;
    }
  }
  if (!PressCancel && recent != nil && ChosenRecent != nil) {
    [recent selectItemWithTitle:ChosenRecent];
    [[recent target] performSelector:[recent action] withObject:recent];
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
static void WithDriver(BOOL cancel, NSString *recent, void (^block)(void))
{
  PressCancel = cancel;
  ChosenRecent = recent;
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

static void CountAttempt(id self, SEL _cmd, NSDictionary *request)
{
  Attempts++;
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

  START_SET("S-NET-201 recent servers, the panel and its keys")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults removeObjectForKey:@"GWRecentServers"];
  /* With no server connected yet the field starts with the scheme the old
   * application suggested, so the user only types the host. */
  __block NSString *first = nil;
  WithDriver(NO, nil, ^{
    first = [commands performSelector:NSSelectorFromString(@"askForAddressStartingWith:")
                           withObject:nil];
  });
  PASS_EQUAL(first, @"sftp://", "with no recent server the address starts as sftp://");
  [Seen removeAllObjects];
  SEL remember = NSSelectorFromString(@"rememberServer:");
  for (int i = 0; i < 12; i++) {
    NSString *text = [NSString stringWithFormat:@"smb://host%d/share", i];
    [commands performSelector:remember
                   withObject:[GWServerAddress addressWithString:text error:NULL]];
  }
  NSArray *recent = [commands performSelector:NSSelectorFromString(@"recentServers")];
  PASS([recent count] == 10, "the last ten connected servers are kept");
  PASS([[recent firstObject] hasSuffix:@"host11/share"] &&
           [[recent lastObject] hasSuffix:@"host2/share"],
       "the newest comes first");
  [commands performSelector:remember
                 withObject:[GWServerAddress addressWithString:@"smb://host5/share" error:NULL]];
  recent = [commands performSelector:NSSelectorFromString(@"recentServers")];
  PASS([recent count] == 10 && [[recent firstObject] hasSuffix:@"host5/share"],
       "a server connected again moves to the front, not twice into the list");

  [Seen removeAllObjects];
  __block NSString *typed = nil;
  WithDriver(NO, [recent objectAtIndex:3], ^{
    typed = [commands performSelector:NSSelectorFromString(@"askForAddressStartingWith:")
                           withObject:nil];
  });
  NSDictionary *panel = [Seen firstObject];
  PASS([[panel objectForKey:@"buttons"] containsObject:@"Cancel"] &&
           [[panel objectForKey:@"buttons"] containsObject:@"Connect"],
       "the panel has the buttons Cancel and Connect");
  NSUInteger cancelAt = [[panel objectForKey:@"buttons"] indexOfObject:@"Cancel"];
  NSUInteger connectAt = [[panel objectForKey:@"buttons"] indexOfObject:@"Connect"];
  PASS(cancelAt != NSNotFound && connectAt != NSNotFound &&
           [[[panel objectForKey:@"keys"] objectAtIndex:cancelAt] isEqual:@"\e"] &&
           [[[panel objectForKey:@"keys"] objectAtIndex:connectAt] isEqual:@"\r"],
       "Return is Connect's key and Escape is Cancel's");
  NSArray *menu = [panel objectForKey:@"recent"];
  PASS([menu count] == 11 && [[menu objectAtIndex:1] isEqual:[recent objectAtIndex:0]],
       "the menu lists the recent servers, newest first, under its title");
  PASS([typed isEqual:[recent objectAtIndex:3]],
       "a recent server chosen from the menu is the address that Connect returns");

  [Seen removeAllObjects];
  typed = @"unchanged";
  WithDriver(YES, nil, ^{
    typed = [commands performSelector:NSSelectorFromString(@"askForAddressStartingWith:")
                           withObject:nil];
  });
  PASS(typed == nil, "Cancel answers no address");

  /* S-NET-206: a link filled in the panel is the address Connect returns,
   * not the last recent server. */
  WithDriver(NO, nil, ^{
    typed = [commands performSelector:NSSelectorFromString(@"askForAddressStartingWith:")
                           withObject:@"sftp://ada@pi.local:2222"];
  });
  PASS([typed isEqual:@"sftp://ada@pi.local:2222"],
       "the address field starts with the link's host, port and user");
  END_SET("S-NET-201 recent servers, the panel and its keys")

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
  WithDriver(YES, nil, ^{
    [commands performSelector:NSSelectorFromString(@"attemptEnded:") withObject:answer];
  });
  PASS([Seen count] == 1 && [[[Seen firstObject] objectForKey:@"buttons"] containsObject:@"Cancel"],
       "the credentials panel was shown, and it was the only panel");
  PASS(Attempts == 0, "after Cancel no new attempt starts");
  ShimRestore(NSSelectorFromString(@"startAttempt:"));
  END_SET("S-NET-403 Cancel in the credentials panel ends the attempt quietly")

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
