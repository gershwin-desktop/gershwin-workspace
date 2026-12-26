/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The wopen command's rules (S-PLAT-730 to S-PLAT-734) against a stand-in
 * application: what it asks the application to open, what it prints and
 * the exit status. */

#include "../../Tools/GWOpenCommand.m"
#import "Testing.h"
#include <unistd.h>

/* Records the requests; refuses those named in refused. */
@interface FakeWorkspace : NSObject <GWOpenRequests>
@property (nonatomic, retain) NSMutableArray *opened;
@property (nonatomic, retain) NSArray *refused;
@property (nonatomic) BOOL raises;
@end

@implementation FakeWorkspace
- (instancetype)init
{
  self = [super init];
  _opened = [NSMutableArray new];
  return self;
}
- (void)dealloc
{
  [_opened release];
  [_refused release];
  [super dealloc];
}
- (BOOL)application:(id)sender openFile:(NSString *)path
{
  if (self.raises) {
    [NSException raise:NSPortTimeoutException format:@"no answer"];
  }
  [self.opened addObject:path];
  return ![self.refused containsObject:path];
}
@end

static int Run(NSArray *args, NSString *cwd, FakeWorkspace *app, int *connects, NSString **out,
               NSString **err)
{
  NSMutableString *o = [NSMutableString string];
  NSMutableString *e = [NSMutableString string];
  int status = GWOpenCommandRun(
      args, cwd,
      ^id<GWOpenRequests>(void) {
        (*connects)++;
        return app;
      },
      o, e);
  *out = o;
  *err = e;
  return status;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_OpenCommand-%d", (int)getpid()]]
      stringByStandardizingPath];
  NSString *folder = [root stringByAppendingPathComponent:@"Folder"];
  NSString *file = [root stringByAppendingPathComponent:@"note.txt"];
  [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
  [@"x" writeToFile:file atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  NSString *out = nil, *err = nil;
  int connects = 0;

  START_SET("S-PLAT-730 paths are made absolute and each one is opened")
  FakeWorkspace *app = [[FakeWorkspace new] autorelease];
  int status = Run(@[ @"Folder", file, @"./Folder/../note.txt" ], root, app, &connects, &out, &err);
  PASS(status == 0, "the exit status is 0 when everything was accepted");
  PASS_EQUAL(app.opened, (@[ folder, file, file ]),
             "relative paths are taken from the current folder and cleaned up");
  PASS(connects == 1, "the application is looked up once");
  PASS([out length] == 0 && [err length] == 0, "nothing is printed on success");
  app = [[FakeWorkspace new] autorelease];
  Run(@[ @"" ], root, app, &connects, &out, &err);
  PASS_EQUAL(app.opened, (@[ root ]), "an empty argument opens the current folder");
  app = [[FakeWorkspace new] autorelease];
  Run(@[ @"--", @"-x" ], root, app, &connects, &out, &err);
  PASS([app.opened count] == 0 && [err rangeOfString:@"-x"].location != NSNotFound,
       "after -- a name that starts with a dash is a path");
  app = [[FakeWorkspace new] autorelease];
  Run(@[ @"https://example.org/a" ], root, app, &connects, &out, &err);
  PASS_EQUAL(app.opened, (@[ @"https://example.org/a" ]), "an address is handed over as it is");
  END_SET("S-PLAT-730 paths are made absolute and each one is opened")

  START_SET("S-PLAT-731 help and usage")
  FakeWorkspace *app = [[FakeWorkspace new] autorelease];
  connects = 0;
  int status = Run(@[ @"--help" ], root, app, &connects, &out, &err);
  PASS(status == 0 && [out hasPrefix:@"usage: wopen"] && [err length] == 0,
       "--help prints the usage and succeeds");
  status = Run(@[ @"-h" ], root, app, &connects, &out, &err);
  PASS(status == 0 && [out hasPrefix:@"usage: wopen"], "-h is the same");
  status = Run(@[], root, app, &connects, &out, &err);
  PASS(status == 1 && [err hasPrefix:@"usage: wopen"] && [out length] == 0,
       "without a path the usage goes to the error output and the status is 1");
  status = Run(@[ @"-q", file ], root, app, &connects, &out, &err);
  PASS(status == 1 && [err hasPrefix:@"wopen: unknown option -q"] && [app.opened count] == 0,
       "an unknown option opens nothing");
  PASS(connects == 0, "none of these looks for the application");
  END_SET("S-PLAT-731 help and usage")

  START_SET("S-PLAT-732 what cannot be opened is reported")
  FakeWorkspace *app = [[FakeWorkspace new] autorelease];
  NSString *missing = [root stringByAppendingPathComponent:@"missing"];
  int status = Run(@[ @"missing", file ], root, app, &connects, &out, &err);
  PASS(status == 1, "a missing path makes the status 1");
  PASS_EQUAL(err, ([NSString stringWithFormat:@"wopen: %@: No such file or directory\n", missing]),
             "and is named on the error output");
  PASS_EQUAL(app.opened, (@[ file ]), "the other paths are opened all the same");
  app = [[FakeWorkspace new] autorelease];
  app.refused = @[ file ];
  status = Run(@[ file ], root, app, &connects, &out, &err);
  PASS(status == 1 && [err rangeOfString:@"Workspace did not accept"].location != NSNotFound,
       "a request the application refuses is reported");
  app = [[FakeWorkspace new] autorelease];
  app.raises = YES;
  status = Run(@[ file ], root, app, &connects, &out, &err);
  PASS(status == 1 && [err rangeOfString:@"Workspace did not answer"].location != NSNotFound,
       "an application that does not answer is reported, not thrown");
  END_SET("S-PLAT-732 what cannot be opened is reported")

  START_SET("S-PLAT-733 no application")
  NSMutableString *o = [NSMutableString string];
  NSMutableString *e = [NSMutableString string];
  int status = GWOpenCommandRun(
      @[ file, folder ], root,
      ^id<GWOpenRequests>(void) {
        return nil;
      },
      o, e);
  PASS(status == 1 && [e isEqualToString:@"wopen: Workspace is not running\n"],
       "without a running Workspace it says so once and the status is 1");
  END_SET("S-PLAT-733 no application")

  [fm removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
