/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_NewWindow.m - File > New Workspace Window and its key, measured on the
 * old application: it opens a new browsing window on the root of the system
 * disk, in the icon view, where a browsing window of that folder lies, and every use
 * opens another window. */

#import "KeyProbe.h"

static NSArray *Viewers(void)
{
  NSArray *all = WTPPlain([client.app windows]);
  NSMutableArray *r = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [all count]; i++) {
    if ([[[all objectAtIndex:i] objectForKey:WTPWindowKind] isEqual:WTPKindViewer]) {
      [r addObject:[all objectAtIndex:i]];
    }
  }
  return r;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Keys: New Workspace Window")
  NSDictionary *a, *b;
  NSString *place;
  NSUInteger before;

  client = [WTPClient connectWithTimeout:3.0];
  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  [client waitUntilIdle:20.0];
  {
    NSNumber *r = VOpen(client, @"/", YES);

    place = [VProp(client, r, WTPWindowFrame) retain];
    VClose(client, r);
  }
  before = [Viewers() count];

  PASS(VMenu(client, @"File > New Workspace Window"), "the menu item is performed")
  PASS(VPOLL(5.0, [Viewers() count] == before + 1), "it opens one more window")
  a = [Viewers() lastObject];
  PASS([[a objectForKey:WTPWindowPath] isEqual:@"/"], "it shows the root of the system disk (%s)",
       WTPStr([a objectForKey:WTPWindowPath]))
  PASS(![[a objectForKey:WTPWindowSpatial] boolValue] &&
           [[a objectForKey:WTPWindowViewType] isEqual:@"icon"],
       "it is a browsing window in the icon view")
  PASS([[a objectForKey:WTPWindowFrame] isEqual:place],
       "it lies where a browsing window of that folder lies (%s, not %s)", WTPStr(place),
       WTPStr([a objectForKey:WTPWindowFrame]))
  PASS([[a objectForKey:WTPWindowKey] boolValue], "it is the key window")

  /* the key does the same, and the second window lies where the first did */
  [client.app typeKeys:@"{cmd+n}" inWindow:[a objectForKey:WTPWindowNumber]];
  [client waitUntilIdle:20.0];
  PASS(VPOLL(5.0, [Viewers() count] == before + 2), "Command-N opens another window")
  b = [Viewers() lastObject];
  PASS([[b objectForKey:WTPWindowPath] isEqual:@"/"] &&
           [[b objectForKey:WTPWindowFrame] isEqual:[a objectForKey:WTPWindowFrame]],
       "the second window shows the same folder in the same place")

  VClose(client, [b objectForKey:WTPWindowNumber]);
  VClose(client, [a objectForKey:WTPWindowNumber]);
  END_SET("Keys: New Workspace Window")

  [pool release];
  return 0;
}
