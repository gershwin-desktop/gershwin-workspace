/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ToolbarPaletteClose.m - the Customize Toolbar palette and the window it
 * customizes (S-VIEW-309).  The toolkit's palette keeps an unretained
 * pointer to the toolbar it was opened for; when that window closes while
 * the palette is up, a later Done reads a freed toolbar and the
 * application dies.  The palette therefore ends with its window.  Pressing
 * Done on a palette that outlived its window is the crash itself, so it is
 * only tried on the new application (the old one keeps the palette, a
 * pinned bug). */

#import "ViewersCommon.h"

static NSString *const Customize = @"View > Customize Toolbar...";

/* The numbers of the palettes on screen. */
static NSArray *Palettes(WTPClient *c)
{
  NSMutableArray *found = [NSMutableArray array];
  NSArray *all = WTPPlain([c.app windows]);
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];

      if ([[w objectForKey: WTPWindowTitle] isEqual: @"Customize Toolbar"]
          && [[w objectForKey: WTPWindowVisible] boolValue])
        {
          [found addObject: [w objectForKey: WTPWindowNumber]];
        }
    }
  return found;
}

/* Whether the application still answers over the protocol. */
static BOOL Answers(WTPClient *c)
{
  BOOL answers = NO;

  NS_DURING
    answers = [c.app wtpVersion] == WTPProtocolVersion && [c.app windows] != nil;
  NS_HANDLER
    answers = NO;
  NS_ENDHANDLER
  return answers;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: the toolbar palette ends with its window")
    NSString *root, *d;
    NSNumber *w;
    NSArray *before, *after;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"tbpalette");
    d = VMkdir(root, @"d");
    VTouch(d, @"a.txt");
    VMkdir(d, @"sub");
    w = VOpen(client, d, YES);
    VFocus(client, w);

    before = Palettes(client);
    PASS(VMenu(client, Customize), "View > Customize Toolbar... is performed")
    PASS(VPOLL(5.0, [Palettes(client) count] == [before count] + 1),
         "the Customize Toolbar palette opens (%s)", WTPStr(Palettes(client)))

    /* The window goes while the palette is up. */
    VClose(client, w);
    WTP_PASS_FIXED(VPOLL(5.0, [Palettes(client) count] == [before count]), "S-VIEW-309",
                   "closing the customized window ends the palette (%s)", WTPStr(Palettes(client)));

    /* Another window in column view, where the freed toolbar's memory is
     * soon reused, then Done on a palette that would still be up. */
    w = VOpen(client, d, YES);
    [client.app setViewType: WTPViewTypeColumn ofWindow: w];
    [client waitUntilIdle: 20.0];
    after = Palettes(client);
    if ([after count] > [before count] && !WTPTargetIsOldApp())
      {
        NS_DURING
          [client.app pressButton: @"Done" inWindow: [after lastObject]];
          [client waitUntilIdle: 20.0];
        NS_HANDLER
        NS_ENDHANDLER
        [NSThread sleepForTimeInterval: 2.0];
      }
    PASS(Answers(client), "the application still answers after the window and the palette are gone")

    /* Customizing works again for the new window, and Done ends it. */
    if (Answers(client))
      {
        NSArray *open;
        NSNumber *palette = nil;
        NSUInteger i;

        VFocus(client, w);
        before = Palettes(client);
        PASS(VMenu(client, Customize), "View > Customize Toolbar... is performed again")
        PASS(VPOLL(5.0, [Palettes(client) count] == [before count] + 1),
             "the palette opens for the new window (%s)", WTPStr(Palettes(client)))
        open = Palettes(client);
        for (i = 0; i < [open count]; i++)
          {
            if (![before containsObject: [open objectAtIndex: i]])
              {
                palette = [open objectAtIndex: i];
              }
          }
        PASS(palette != nil && [WTPClient succeeded: [client.app pressButton: @"Done" inWindow: palette]],
             "Done is pressed on it")
        [client waitUntilIdle: 20.0];
        PASS(VPOLL(5.0, ![Palettes(client) containsObject: palette]) && Answers(client),
             "Done ends the palette and the application still answers")
        PASS(VPOLL(5.0, VMenuEnabled(client, Customize)), "View > Customize Toolbar... is on offer again")
        VClose(client, w);
      }
    VRemove(root);
  END_SET("Viewers: the toolbar palette ends with its window")

  [pool release];
  return 0;
}
