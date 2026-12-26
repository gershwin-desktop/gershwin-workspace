/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-SHELL-160, S-SHELL-161: both applications share one bundle identifier,
 * and the services cache builder then reads the first of the two bundles
 * it finds for both.  So the Info plist declares every type and service
 * of the earlier application (Support/EarlierAppDeclarations.plist), and
 * neither loses one whichever plist the cache takes. */

#import "Testing.h"
#import <Foundation/Foundation.h>

/* The entry of list whose key value is value, else nil. */
static NSDictionary *EntryWith(NSArray *list, NSString *key, id value)
{
  for (NSDictionary *entry in list) {
    if ([[entry objectForKey:key] isEqual:value]) {
      return entry;
    }
  }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("the Info plist declares what the earlier application declares")
  NSDictionary *info =
      [NSDictionary dictionaryWithContentsOfFile:@"../../Workspace/WorkspaceNextInfo.plist"];
  NSDictionary *earlier =
      [NSDictionary dictionaryWithContentsOfFile:@"Support/EarlierAppDeclarations.plist"];
  NSArray *types = [info objectForKey:@"NSTypes"];
  NSArray *services = [info objectForKey:@"NSServices"];

  PASS(info != nil && earlier != nil, "both plists read");
  PASS([[earlier objectForKey:@"NSTypes"] count] > 0 &&
           [[earlier objectForKey:@"NSServices"] count] > 0,
       "the earlier application declares types and services");
  for (NSDictionary *want in [earlier objectForKey:@"NSTypes"]) {
    NSArray *extensions = [want objectForKey:@"NSUnixExtensions"];
    NSDictionary *have = EntryWith(types, @"NSUnixExtensions", extensions);
    PASS(have != nil, "the type of %s is declared", [[extensions description] UTF8String]);
    PASS([[have objectForKey:@"NSIcon"] isEqual:[want objectForKey:@"NSIcon"]],
         "with the picture name the earlier application gives it (%s)",
         [[want objectForKey:@"NSIcon"] UTF8String]);
  }
  for (NSDictionary *want in [earlier objectForKey:@"NSServices"]) {
    NSDictionary *have = EntryWith(services, @"NSMessage", [want objectForKey:@"NSMessage"]);
    NSString *message = [want objectForKey:@"NSMessage"];
    PASS(have != nil, "the service %s is declared", [message UTF8String]);
    PASS([[have objectForKey:@"NSMenuItem"] isEqual:[want objectForKey:@"NSMenuItem"]],
         "%s has the same menu titles", [message UTF8String]);
    PASS([[have objectForKey:@"NSPortName"] isEqual:[want objectForKey:@"NSPortName"]],
         "%s goes to the same name", [message UTF8String]);
    PASS([[NSSet setWithArray:[want objectForKey:@"NSSendTypes"]]
             isSubsetOfSet:[NSSet setWithArray:[have objectForKey:@"NSSendTypes"]]],
         "%s takes at least the same selections", [message UTF8String]);
  }

  /* S-SHELL-160: what this application adds to Open in Workspace. */
  NSDictionary *entry = EntryWith(services, @"NSMessage", @"openInWorkspace");
  PASS([[entry objectForKey:@"NSSendTypes"] containsObject:@"NSFilenamesPboardType"],
       "Open in Workspace also takes selected files");
  PASS([entry objectForKey:@"NSReturnTypes"] == nil, "and returns nothing to the caller");
  END_SET("the Info plist declares what the earlier application declares")
  [pool release];
  return 0;
}
