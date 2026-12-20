/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Dock icon service (S-PLAT-705, S-DOCK-057 to S-DOCK-059): the
 * indicator rules, the launcher entry names, and a real client in another
 * process that is known by its process id and cleared when it ends.  The
 * client is this tool started again with --dock-client. */

#import "GWDockIcon.h"
#import "Testing.h"
#include <objc/runtime.h>

@interface DockRecorder : NSObject <GWDockIconDelegate>
@property (nonatomic, retain) NSMutableArray *updates;
@property (nonatomic) int disconnected;
@end

@implementation DockRecorder
- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _updates = [[NSMutableArray alloc] init];
  }
  return self;
}
- (void)dockIconProcess:(int)pid didUpdate:(NSDictionary *)properties cleared:(BOOL)cleared
{
  [_updates addObject:@[ @(pid), properties, @(cleared) ]];
}
- (void)dockIconProcessDidDisconnect:(int)pid
{
  _disconnected = pid;
}
@end

static void RunUntil(NSTimeInterval seconds, BOOL (^done)(void))
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];

  while (!done() && [limit timeIntervalSinceNow] > 0) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    [pool release];
  }
}

/* The other process: sets a badge and a progress, clears, and ends. */
static int RunClient(NSString *name)
{
  id proxy = [NSConnection rootProxyForConnectionWithRegisteredName:name host:nil];
  if (proxy == nil) {
    return 2;
  }
  [proxy setProtocolForProxy:@protocol(GWDockIconProtocol)];
  [proxy setBadgeCount:7];
  [proxy setCountVisible:YES];
  [proxy setProgressValue:2.5];
  [proxy clearAll];
  /* Lets the one-way messages leave before the process ends. */
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
  return 0;
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
  NSArray *arguments = [[NSProcessInfo processInfo] arguments];
  NSUInteger client = [arguments indexOfObject:@"--dock-client"];

  if (client != NSNotFound && client + 1 < [arguments count]) {
    int status = RunClient([arguments objectAtIndex:client + 1]);
    [pool release];
    return status;
  }

  START_SET("indicators (S-DOCK-058, S-DOCK-059)")
  {
    GWDockIndicators *indicators = [[[GWDockIndicators alloc] init] autorelease];
    PASS([indicators isEmpty] && [indicators badgeText] == nil, "a tile starts with nothing");
    PASS(([indicators applyProperties:@{
            GWDockCountKey : @(-4),
            GWDockCountVisibleKey : @YES
          }] == NO),
         "a count below 0 is 0, and 0 draws no badge");
    PASS([indicators count] == 0, "the count is 0");
    PASS([indicators applyProperties:@{GWDockCountKey : @(5)}], "a count of 5 is drawn");
    PASS([[indicators badgeText] isEqualToString:@"5"], "as 5");
    PASS(![indicators applyProperties:@{GWDockCountKey : @(5)}], "the same count changes nothing");
    [indicators applyProperties:@{GWDockCountKey : @(1234)}];
    PASS([[indicators badgeText] isEqualToString:@"99+"], "a large count is capped at 99+");
    [indicators applyProperties:@{GWDockCountVisibleKey : @NO}];
    PASS([indicators badgeText] == nil && [indicators count] == 1234,
         "count-visible hides the badge and keeps the count");
    [indicators applyProperties:@{GWDockProgressKey : @(3.0), GWDockProgressVisibleKey : @YES}];
    PASS([indicators progress] == 1.0, "progress is clamped to 1");
    [indicators applyProperties:@{GWDockProgressKey : @(-7.0)}];
    PASS([indicators progress] == -1.0, "and to -1, indeterminate");
    PASS(![indicators applyProperties:@{ GWDockUrgentKey : @"yes" }] && ![indicators urgent],
         "a value of the wrong type is ignored");
    [indicators applyProperties:@{GWDockUrgentKey : @YES}];
    PASS([indicators urgent] && ![indicators isEmpty], "urgent is set");
    PASS([indicators clear] && [indicators isEmpty], "clear all removes everything");
    PASS(![indicators clear], "and a second clear changes nothing");
    PASS([GWDockBadgeText(99) isEqualToString:@"99"] &&
             [GWDockBadgeText(100) isEqualToString:@"99+"],
         "99 is shown, 100 is 99+");
  }
  END_SET("indicators (S-DOCK-058, S-DOCK-059)")

  START_SET("launcher entry names (S-DOCK-058)")
  {
    PASS([GWLauncherEntryApplicationName(@"application://TextEdit.desktop")
             isEqualToString:@"TextEdit"],
         "prefix and suffix are stripped");
    PASS([GWLauncherEntryApplicationName(@"TextEdit") isEqualToString:@"TextEdit"],
         "a bare name is the name");
    PASS(GWLauncherEntryApplicationName(@"application://.desktop") == nil,
         "nothing left is no name");
  }
  END_SET("launcher entry names (S-DOCK-058)")

  START_SET("the service (S-PLAT-705)")
  {
    NSString *name = [NSString stringWithFormat:@"GWDockIconTest%d", getpid()];
    DockRecorder *recorder = [[[DockRecorder alloc] init] autorelease];
    GWDockIconService *service =
        [[[GWDockIconService alloc] initWithDelegate:recorder] autorelease];
    GWDockIconService *second = [[[GWDockIconService alloc] initWithDelegate:recorder] autorelease];
    NSTask *task = [[[NSTask alloc] init] autorelease];

    PASS([service registerName:name], "the service registers its name");
    PASS(![second registerName:name], "a name is vended once");
    [task setLaunchPath:[[NSBundle mainBundle] executablePath]];
    [task setArguments:@[ @"--dock-client", name ]];
    [task launch];
    RunUntil(10, ^BOOL {
      return [[recorder updates] count] >= 4 && [recorder disconnected] != 0;
    });
    NSArray *updates = [recorder updates];
    PASS([updates count] == 4, "the four calls arrive (%lu)", (unsigned long)[updates count]);
    if ([updates count] == 4) {
      PASS([[[updates objectAtIndex:0] objectAtIndex:0] intValue] == [task processIdentifier],
           "the caller is known by its process id");
      PASS([[[updates objectAtIndex:0] objectAtIndex:1] isEqual:@{
             GWDockCountKey : @7
           }],
           "a count is a count property");
      PASS([[[updates objectAtIndex:2] objectAtIndex:1] isEqual:@{
             GWDockProgressKey : @2.5
           }],
           "progress is passed on as given and clamped where applied");
      PASS([[[updates objectAtIndex:3] objectAtIndex:2] boolValue], "clear all is a clear");
    }
    PASS([recorder disconnected] == [task processIdentifier],
         "the end of the client is reported, so its indicators go");
    [task waitUntilExit];
    PASS([task terminationStatus] == 0, "the client found the service");
    [service unregister];
  }
  END_SET("the service (S-PLAT-705)")

  START_SET("the six calls (S-PLAT-705)")
  {
    SEL selectors[] = { @selector(setBadgeCount:),     @selector(setCountVisible:),
                        @selector(setProgressValue:),  @selector(setProgressVisible:),
                        @selector(setUrgent:),         @selector(clearAll) };
    GWDockIconService *service = [[[GWDockIconService alloc] initWithDelegate:nil] autorelease];
    BOOL allOneWay = YES;
    BOOL allServed = YES;
    size_t i;

    for (i = 0; i < sizeof(selectors) / sizeof(selectors[0]); i++) {
      struct objc_method_description method =
          protocol_getMethodDescription(@protocol(GWDockIconProtocol), selectors[i], YES, YES);

      /* One-way calls carry the V qualifier in front of the return type. */
      allOneWay = allOneWay && method.types != NULL && strchr(method.types, 'V') != NULL &&
                  strchr(method.types, 'V') < strchr(method.types, 'v');
      allServed = allServed && [service respondsToSelector:selectors[i]];
    }
    PASS(sizeof(selectors) / sizeof(selectors[0]) == 6 && allOneWay,
         "the protocol has six one-way calls with the selectors clients send");
    PASS(allServed, "and the service answers all six");
    PASS(strstr(protocol_getMethodDescription(@protocol(GWDockIconProtocol),
                                              @selector(setBadgeCount:), YES, YES)
                    .types,
                "q") != NULL,
         "a badge count is 64 bits wide");
  }
  END_SET("the six calls (S-PLAT-705)")

  [pool release];
  return 0;
}
