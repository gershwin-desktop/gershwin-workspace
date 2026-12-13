/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 *
 * t_GWPreferencePane.m - the Desktop finds the pane for its picture in the
 * Library folders, the user's first.
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "../../Workspace/Desktop/GWPreferencePane.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_GWPreferencePane_%d",
                                                                (int)getpid()]];
  NSString *user = [root stringByAppendingPathComponent:@"User/Library"];
  NSString *system = [root stringByAppendingPathComponent:@"System/Library"];
  NSArray *libraries = [NSArray arrayWithObjects:user, system, nil];
  NSString *systemPane = [system stringByAppendingPathComponent:@"Bundles/Desk.prefPane"];
  NSString *userPane = [user stringByAppendingPathComponent:@"Bundles/Desk.prefPane"];

  [fm createDirectoryAtPath:systemPane withIntermediateDirectories:YES attributes:nil error:NULL];

  PASS_EQUAL(GWPreferencePanePath(@"Desk", libraries), systemPane,
             "the pane is found in the system's Library");
  [fm createDirectoryAtPath:userPane withIntermediateDirectories:YES attributes:nil error:NULL];
  PASS_EQUAL(GWPreferencePanePath(@"Desk", libraries), userPane, "the user's own comes first");
  PASS(GWPreferencePanePath(@"None", libraries) == nil, "a pane nowhere is not found");
  PASS([GWLibraryDirectories() count] > 0, "there are Library folders to look in");

  [fm removeItemAtPath:root error:NULL];
  [arp release];
  return 0;
}
