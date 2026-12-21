/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What the Cloud extension's actions do (S-EXT-207, S-EXT-208) and that its
 * work keeps off the main thread while what the user sees stays on it
 * (S-EXT-013).  The daemon client and the host are stand-ins, the
 * question panel is replaced by one that records what was asked and
 * answers as the test says. */

#import "../Platform/ApplicationTestSupport.h"
#import "CloudRCClient.h"
#import "GWExtension.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

extern Class ShimCloudExtensionClass(void);

/* The question panel: what was asked, and the button the test presses. */
static NSString *AskedTitle;
static NSString *AskedText;
static NSArray *AskedButtons;
static NSInteger Answer;
static int Asked;

NSInteger NSRunAlertPanel(NSString *title, NSString *msg, NSString *defaultButton,
                          NSString *alternateButton, NSString *otherButton, ...)
{
  va_list arguments;
  va_start(arguments, otherButton);
  NSString *text = [[[NSString alloc] initWithFormat:msg arguments:arguments] autorelease];
  va_end(arguments);
  [AskedTitle release];
  [AskedText release];
  [AskedButtons release];
  AskedTitle = [title copy];
  AskedText = [text copy];
  AskedButtons =
      [[NSArray alloc] initWithObjects:defaultButton ?: @"", alternateButton ?: @"", nil];
  Asked++;
  return Answer;
}

/* The calls the extension made on the client, with the thread of each. */
static NSMutableArray *Calls;
static BOOL CallOnMain;
static NSString *RemoveFailure;
static NSString *UnmountFailure;

@interface StubClient : CloudRCClient
@end

@implementation StubClient
- (BOOL)unmountFolder:(NSString *)folder error:(NSError **)error
{
  @synchronized(Calls) {
    [Calls addObject:[@"unmount " stringByAppendingString:folder]];
    CallOnMain = CallOnMain || [NSThread isMainThread];
  }
  if (UnmountFailure != nil) {
    *error = [NSError errorWithDomain:@"test"
                                 code:1
                             userInfo:@{ NSLocalizedDescriptionKey : UnmountFailure }];
    return NO;
  }
  return YES;
}

- (BOOL)removeRemote:(NSString *)name error:(NSError **)error
{
  @synchronized(Calls) {
    [Calls addObject:[@"remove " stringByAppendingString:name]];
    CallOnMain = CallOnMain || [NSThread isMainThread];
  }
  if (RemoveFailure != nil) {
    *error = [NSError errorWithDomain:@"test"
                                 code:2
                             userInfo:@{ NSLocalizedDescriptionKey : RemoveFailure }];
    return NO;
  }
  return YES;
}
@end

static StubClient *Client;
static volatile int Refreshes;

static id GiveClient(id self, SEL _cmd)
{
  return Client;
}

/* The extension reads the storages again after each action; here that only
 * says the action has finished. */
static void CountRefresh(id self, SEL _cmd)
{
  Refreshes++;
}

@interface StubHost : NSObject <GWExtensionHost>
@property (nonatomic, readonly) NSMutableArray *errors;
@property (nonatomic) BOOL shownOffMain;
@end

@implementation StubHost
- (instancetype)init
{
  self = [super init];
  _errors = [[NSMutableArray alloc] init];
  return self;
}
- (void)dealloc
{
  [_errors release];
  [super dealloc];
}
- (void)extensionOpenFolder:(NSString *)path
{
}
- (void)extensionCopyPaths:(NSArray *)paths toFolder:(NSString *)folder
{
}
- (void)extensionShowError:(NSString *)message title:(NSString *)title
{
  self.shownOffMain = self.shownOffMain || ![NSThread isMainThread];
  [_errors addObject:@[ message ?: @"", title ?: @"" ]];
}
- (BOOL)extensionOpenURL:(NSURL *)url
{
  return YES;
}
- (void)extensionOpenTerminalAtFolder:(NSString *)path
{
}
- (void)extensionBadgesDidChange
{
}
@end

static void Spin(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                           beforeDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

/* Chooses Remove Storage for a storage; waits for the work to finish when
 * it is expected to start. */
static void RemoveStorage(id extension, NSString *name, BOOL waits)
{
  NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle:name action:NULL
                                          keyEquivalent:@""] autorelease];
  [item setRepresentedObject:name];
  int before = Refreshes;
  [extension performSelector:NSSelectorFromString(@"removeRemote:") withObject:item];
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow:waits ? 5 : 0.4];
  while ([until timeIntervalSinceNow] > 0 && !(waits && Refreshes > before)) {
    Spin(0.05);
  }
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  Calls = [[NSMutableArray alloc] init];

  START_SET("S-EXT-207 S-EXT-208 S-EXT-013 Remove Storage")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  Class extensionClass = ShimCloudExtensionClass();
  class_replaceMethod(extensionClass, NSSelectorFromString(@"client"), (IMP)GiveClient, "@@:");
  class_replaceMethod(extensionClass, NSSelectorFromString(@"refresh"), (IMP)CountRefresh, "v@:");
  Client = [[StubClient alloc] initWithURL:[NSURL URLWithString:@"http://127.0.0.1:1/"]
                                      user:@"u"
                                  password:@"p"];
  /* Kept: the run loop empties the autorelease pools. */
  StubHost *host = [[StubHost alloc] init];
  id extension = [[extensionClass alloc] init];
  [extension extensionDidLoadWithHost:host];
  Refreshes = 0;

  /* S-EXT-207: asks first. */
  Answer = NSAlertDefaultReturn;
  RemoveStorage(extension, @"Drive", NO);
  PASS(Asked == 1 && [AskedTitle isEqual:@"Remove Storage"], "Remove Storage asks first");
  PASS([AskedText rangeOfString:@"Drive"].location != NSNotFound &&
           [AskedText rangeOfString:@"files stay in the cloud"].location != NSNotFound,
       "the question names the storage and says that the files stay in the cloud");
  PASS([[AskedButtons objectAtIndex:0] isEqual:@"Cancel"] &&
           [[AskedButtons objectAtIndex:1] isEqual:@"Remove"],
       "Cancel is the default button, Remove the other");
  PASS([Calls count] == 0 && Refreshes == 0, "Cancel changes nothing");

  /* A storage that is not open is only forgotten. */
  Answer = NSAlertAlternateReturn;
  RemoveStorage(extension, @"Drive", YES);
  PASS_EQUAL(Calls, (@[ @"remove Drive" ]), "Remove forgets the storage's settings");
  PASS(!CallOnMain, "the daemon is asked off the main thread (S-EXT-013)");

  /* A storage that is open is unmounted first. */
  [Calls removeAllObjects];
  [extension setValue:@{ @"Drive" : @"/tmp/gw-cloud/Drive" } forKey:@"mounts"];
  RemoveStorage(extension, @"Drive", YES);
  PASS_EQUAL(Calls, (@[ @"unmount /tmp/gw-cloud/Drive", @"remove Drive" ]),
             "an open storage is unmounted, then forgotten");
  PASS([host.errors count] == 0, "nothing is shown when all went well");

  /* S-EXT-208: the daemon's own words. */
  [Calls removeAllObjects];
  RemoveFailure = @"rclone said: config is locked";
  RemoveStorage(extension, @"Drive", YES);
  PASS_EQUAL([host.errors lastObject],
             (@[ @"rclone said: config is locked", @"The storage cannot be removed." ]),
             "the host shows the daemon's own message under the action's title");
  PASS(!host.shownOffMain, "and shows it on the main thread (S-EXT-013)");

  [Calls removeAllObjects];
  UnmountFailure = @"target is busy";
  RemoveStorage(extension, @"Drive", YES);
  PASS_EQUAL(Calls, (@[ @"unmount /tmp/gw-cloud/Drive" ]),
             "when the unmount fails the storage is not forgotten");
  PASS_EQUAL([host.errors lastObject], (@[ @"target is busy", @"The storage cannot be removed." ]),
             "and the unmount's message is the one shown");
  END_SET("S-EXT-207 S-EXT-208 S-EXT-013 Remove Storage")

  [pool release];
  return 0;
}
