/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Measuring tool: runs the commands of the file named by KP_SCRIPT against a
 * running application, one per line, printing what each did.  Skips when
 * the variable is not set, so it costs the suites nothing.
 *
 *   mkfix              make the probe fixture, remember its folder
 *   open               open the fixture in a browsing window
 *   fresh              close that window and open the fixture again
 *   spatial [DIR]      open the fixture in a spatial window
 *   mkdesk             put a few files on the Desktop
 *   desktop            work on the Desktop window from now on
 *   dclick NAME        double click
 *   view icon|list|column
 *   click NAME [cmd]   a real mouse click on an item
 *   select NAME        click it so that it is the only selection
 *   keys TEXT          type keys as WTP -typeKeys: does, then print the state
 *   xkey KEYSYM        a real X key event (xdotool key), then print the state
 *   kq TEXT            the same, quiet and at once
 *   snap               selection, path, windows
 *   sleep SECONDS
 *   files              the names in the folder
 *   menu PATH          perform a menu item
 *   say TEXT           print a marker line */

#import "KeyProbe.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *script = [[[NSProcessInfo processInfo] environment] objectForKey: @"KP_SCRIPT"];
  NSString *root = nil, *d = nil;
  NSNumber *w = nil;

  if (script == nil)
    {
      printf("skipped: no KP_SCRIPT\n");
      return 0;
    }
  client = [WTPClient connectWithTimeout: 10.0];
  if (client == nil)
    {
      printf("no application\n");
      return 1;
    }
  {
    NSArray *lines = [[NSString stringWithContentsOfFile: script encoding: NSUTF8StringEncoding
                                                   error: NULL]
        componentsSeparatedByString: @"\n"];
    NSUInteger i;

    for (i = 0; i < [lines count]; i++)
      {
        NSString *line = [lines objectAtIndex: i];
        NSRange sp = [line rangeOfString: @" "];
        NSString *cmd = sp.location == NSNotFound ? line : [line substringToIndex: sp.location];
        NSString *arg = sp.location == NSNotFound ? @"" : [line substringFromIndex: sp.location + 1];

        if ([cmd length] == 0 || [cmd hasPrefix: @"#"])
          {
            continue;
          }
        printf("> %s\n", [line UTF8String]);
        if ([cmd isEqual: @"mkfix"])
          {
            root = VTempRoot(@"keyscript");
            d = Fixture(root);
            printf("fixture %s\n", [d UTF8String]);
          }
        else if ([cmd isEqual: @"mkdesk"])
          {
            NSString *desk = [NSHomeDirectory() stringByAppendingPathComponent: @"Desktop"];
            NSArray *n = [NSArray arrayWithObjects: @"alpha.txt", @"Beta.txt", @"gamma.txt",
                                  @"delta.txt", @"eps.txt", nil];
            NSUInteger k;

            for (k = 0; k < [n count]; k++)
              {
                VTouch(desk, [n objectAtIndex: k]);
              }
            VMkdir(desk, @"dsub");
            [NSThread sleepForTimeInterval: 2.0];
            [client waitUntilIdle: 20.0];
          }
        else if ([cmd isEqual: @"open"] || [cmd isEqual: @"fresh"])
          {
            /* start from no folder window at all, whatever earlier steps opened */
            {
              NSArray *all = WTPPlain([client.app windows]);
              NSUInteger k;

              for (k = 0; k < [all count]; k++)
                {
                  NSDictionary *o = [all objectAtIndex: k];

                  if ([[o objectForKey: WTPWindowKind] isEqual: WTPKindViewer]
                      || ([[o objectForKey: WTPWindowKind] isEqual: WTPKindOther]
                          && ![[o objectForKey: WTPWindowTitle] isEqual: @"Desktop"]))
                    {
                      [client.app closeWindow: [o objectForKey: WTPWindowNumber]];
                    }
                }
              [client waitUntilIdle: 20.0];
            }
            ClickAnywhere = NO;
            w = VOpen(client, [arg length] > 0 ? arg : d, YES);
            VFocus(client, w);
          }
        else if ([cmd isEqual: @"spatial"])
          {
            w = VOpenSpatial(client, [arg length] > 0 ? arg : d);
            VFocus(client, w);
          }
        else if ([cmd isEqual: @"desktop"])
          {
            NSArray *all = WTPPlain([client.app windows]);
            NSUInteger k;

            for (k = 0; k < [all count]; k++)
              {
                if ([[[all objectAtIndex: k] objectForKey: WTPWindowKind] isEqual: WTPKindDesktop])
                  {
                    w = [[all objectAtIndex: k] objectForKey: WTPWindowNumber];
                  }
              }
            ClickAnywhere = YES;
          }
        else if ([cmd isEqual: @"view"])
          {
            VMenu(client, [arg isEqual: @"icon"] ? @"View > as Icons"
                                                  : [arg isEqual: @"list"] ? @"View > as List"
                                                                           : @"View > as Columns");
            VFocus(client, w);
          }
        else if ([cmd isEqual: @"click"])
          {
            NSArray *p = [arg componentsSeparatedByString: @" cmd"];

            Click(w, [p objectAtIndex: 0], [p count] > 1 ? @"cmd" : nil);
          }
        else if ([cmd isEqual: @"dclick"])
          {
            ClickTwice = YES;
            Click(w, arg, nil);
            ClickTwice = NO;
          }
        else if ([cmd isEqual: @"select"])
          {
            Select(w, [arg isEqual: @"-"] ? nil : arg);
          }
        else if ([cmd isEqual: @"keys"])
          {
            Probe(w, @"keys", arg);
          }
        else if ([cmd isEqual: @"kq"])
          {
            [client.app typeKeys: arg inWindow: w];
            [client waitUntilIdle: 20.0];
          }
        else if ([cmd isEqual: @"xkey"])
          {
            /* a real X key event, as the keyboard sends it */
            ShSh([NSString stringWithFormat: @"DISPLAY=%@; export DISPLAY; xdotool key %@",
                           [[[NSProcessInfo processInfo] environment] objectForKey: @"WTP_DISPLAY"], arg],
                 NULL);
            [client waitUntilIdle: 20.0];
            [NSThread sleepForTimeInterval: 0.4];
            printf("xkey %s => %s\n", [arg UTF8String], [Snap(w) UTF8String]);
          }
        else if ([cmd isEqual: @"keyse"])
          {
            ProbeE(w, @"keys", arg);
          }
        else if ([cmd isEqual: @"snap"])
          {
            printf("%s edit=%s\n", [Snap(w) UTF8String], [Editing(w) UTF8String]);
          }
        else if ([cmd isEqual: @"sleep"])
          {
            [NSThread sleepForTimeInterval: [arg doubleValue]];
          }
        else if ([cmd isEqual: @"files"])
          {
            printf("%s\n", [[[[[NSFileManager defaultManager] contentsOfDirectoryAtPath: d error: NULL]
                              sortedArrayUsingSelector: @selector(compare:)]
                             componentsJoinedByString: @","] UTF8String]);
          }
        else if ([cmd isEqual: @"menu"])
          {
            printf("menu %s\n", VMenu(client, arg) ? "ok" : "failed");
          }
        else if ([cmd isEqual: @"menus"])
          {
            MenuLevel(@"");
          }
        fflush(stdout);
      }
  }
  if (root != nil)
    {
      VCloseAllUnder(client, root);
      VRemove(root);
    }
  [pool release];
  return 0;
}
