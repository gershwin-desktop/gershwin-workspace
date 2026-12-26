/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_OpenInService.m - S-SHELL-160, S-SHELL-161: the Services menu of any application
 * offers Open in Workspace for a selected path.  The test is that other
 * application: it registers the application under test's bundle the way
 * an installed one is found, rebuilds the services cache and asks for the
 * service with NSPerformService, as a Services menu item does. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

static NSString *const Service = @"Open in Workspace";

static BOOL Perform(NSString *type, id value)
{
  NSPasteboard *pb = [NSPasteboard pasteboardWithUniqueName];
  BOOL ok;

  [pb declareTypes: [NSArray arrayWithObject: type] owner: nil];
  if ([type isEqual: NSStringPboardType])
    {
      [pb setString: value forType: type];
    }
  else
    {
      [pb setPropertyList: value forType: type];
    }
  ok = NSPerformService(Service, pb);
  [pb releaseGlobally];
  return ok;
}

static BOOL PerformText(NSString *text)
{
  return Perform(NSStringPboardType, text);
}

/* The bundle of the application under test, linked into ~/Applications,
 * the first place the services cache is built from. */
static NSString *LinkApplication(void)
{
  NSString *exe = [[[NSProcessInfo processInfo] environment] objectForKey: @"WTP_APP_PATH"];
  NSString *bundle = [exe stringByDeletingLastPathComponent];
  NSString *link = [[ShHome() stringByAppendingPathComponent: @"Applications"]
                     stringByAppendingPathComponent: [bundle lastPathComponent]];

  ShSh([NSString stringWithFormat: @"mkdir -p '%@' && ln -sfn '%@' '%@'",
                 [link stringByDeletingLastPathComponent], bundle, link], NULL);
  return link;
}

/* Whether the application list of the services cache has application
 * (a bundle name) claim files with extension (lower case). */
static BOOL Claims(NSString *application, NSString *extension)
{
  NSData *data = [NSData dataWithContentsOfFile: [ShHome()
      stringByAppendingPathComponent: @"Library/Services/.GNUstepAppList"]];
  NSDictionary *list = data == nil ? nil
    : [NSDeserializer deserializePropertyListFromData: data mutableContainers: NO];
  NSDictionary *byExtension = [list objectForKey: @"GSExtensionsMap"];

  return [[byExtension objectForKey: extension] objectForKey: application] != nil;
}

static BOOL WaitFile(NSString *path, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  while ([deadline timeIntervalSinceNow] > 0)
    {
      if ([[NSFileManager defaultManager] fileExistsAtPath: path])
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  return NO;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Open in Workspace from another application")
    WTPClient *client = [WTPClient connectWithTimeout: 3.0];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root, *dir, *other, *probe, *marker, *link;
    NSData *cache;

    if (client == nil)
      {
        SKIP("no application under test")
      }
    [client waitUntilIdle: 10.0];
    link = LinkApplication();
    ShSh(@"make_services >/dev/null 2>&1", NULL);
    cache = [NSData dataWithContentsOfFile: [ShHome()
        stringByAppendingPathComponent: @"Library/Services/.GNUstepServices"]];
    PASS(cache != nil && [cache rangeOfData: [@"openInWorkspace" dataUsingEncoding: NSASCIIStringEncoding]
                                   options: 0
                                     range: NSMakeRange(0, [cache length])].location != NSNotFound,
         "S-SHELL-160 the services cache lists the application's Open in Workspace")

    /* S-SHELL-161: both applications share one bundle identifier, so the
     * cache builder reads the bundle it finds first, here the one under
     * test, for the other one installed as well; neither may lose a type
     * the earlier application declares. */
    {
      NSString *name = [link lastPathComponent];
      NSString *twin = [name isEqual: @"Workspace.app"] ? @"WorkspaceNext.app" : @"Workspace.app";
      NSString *extensions[] = { @"savedsearch", @"webloc" };
      BOOL installed = [fm fileExistsAtPath:
                             [@"/System/Applications" stringByAppendingPathComponent: twin]];
      int i;

      for (i = 0; i < 2; i++)
        {
          PASS(Claims(name, extensions[i]), "S-SHELL-161 the application claims .%s files",
               [extensions[i] UTF8String])
          PASS(!installed || Claims(twin, extensions[i]),
               "S-SHELL-161 so does %s installed beside it", [twin UTF8String])
        }
    }

    root = ShFixture(@"openin");
    dir = [root stringByAppendingPathComponent: @"Folder A"];
    other = [root stringByAppendingPathComponent: @"Folder B"];
    ShWrite([dir stringByAppendingPathComponent: @"note.txt"], @"x");
    ShWrite([other stringByAppendingPathComponent: @"b.txt"], @"x");

    PASS(PerformText(dir), "S-SHELL-160 the service takes a selected folder path")
    PASS(ShViewerFor(client, dir, 10.0) != nil, "S-SHELL-160 the folder opens in its window")
    ShCloseViewersUnder(client, root);

    PASS(PerformText([NSString stringWithFormat: @"  %@\n", other]) &&
           ShViewerFor(client, other, 10.0) != nil,
         "S-SHELL-160 blanks and a line end around the path are left out")
    ShCloseViewersUnder(client, root);

    /* Anything else opens as a double click opens it: an application starts. */
    probe = [root stringByAppendingPathComponent: @"WtpServiceProbe.app"];
    marker = [root stringByAppendingPathComponent: @"probe-started"];
    ShWrite([probe stringByAppendingPathComponent: @"Resources/Info-gnustep.plist"],
            @"{ NSExecutable = WtpServiceProbe; ApplicationName = WtpServiceProbe; }\n");
    ShWrite([probe stringByAppendingPathComponent: @"WtpServiceProbe"],
            [NSString stringWithFormat: @"#!/bin/sh\ntouch '%@'\n", marker]);
    ShSh([NSString stringWithFormat: @"chmod 755 '%@/WtpServiceProbe'", probe], NULL);
    PASS(PerformText(probe) && WaitFile(marker, 15.0),
         "S-SHELL-160 a selected application is started")

    WTP_PASS_FIXED(PerformText([@"file://" stringByAppendingString:
                                  [dir stringByReplacingOccurrencesOfString: @" "
                                                                 withString: @"%20"]])
                     && ShViewerFor(client, dir, 10.0) != nil,
                   "S-SHELL-160", "a selected file URL opens what it names");
    ShCloseViewersUnder(client, root);

    WTP_PASS_FIXED(PerformText([NSString stringWithFormat: @"%@\n%@\n", dir, other])
                     && ShViewerFor(client, dir, 10.0) != nil
                     && ShViewerFor(client, other, 10.0) != nil,
                   "S-SHELL-160", "each selected line opens");
    ShCloseViewersUnder(client, root);

    WTP_PASS_FIXED(Perform(NSFilenamesPboardType, [NSArray arrayWithObject: other])
                     && ShViewerFor(client, other, 10.0) != nil,
                   "S-SHELL-160", "selected files are taken as well as text");
    ShCloseViewersUnder(client, root);

    WTP_PASS_FIXED(!PerformText([root stringByAppendingPathComponent: @"nothing here"]),
                   "S-SHELL-160", "a path that names nothing is reported to the asking application");

    ShStopProgram(@"WtpServiceProbe", 5.0);
    [fm removeItemAtPath: link error: NULL];
    [fm removeItemAtPath: root error: NULL];
    ShSh(@"make_services >/dev/null 2>&1", NULL);
  END_SET("Open in Workspace from another application")

  [pool release];
  return 0;
}
