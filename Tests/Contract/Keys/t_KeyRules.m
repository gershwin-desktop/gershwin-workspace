/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_KeyRules.m - what the keyboard does in icon, list and column views of
 * a browsing window, measured on the old application and pinned for both:
 * arrows with and without a selection, Option with Up and Down, Tab,
 * disclosure keys in a list, Command-Down and Command-O, Return with
 * modifiers, Tab in a name being edited, and what is selected after
 * Duplicate.  Cards: S-CORE-066 to S-CORE-078, S-VIEW-216. */

#import "KeyProbe.h"

static NSUInteger Count(NSNumber *w)
{
  return [WTPPlain([client.app itemsInWindow: w]) count];
}

static void Keys(NSNumber *w, NSString *keys)
{
  Do(w, keys);
}

static void Pick(NSNumber *w, NSString *name)
{
  Select(w, name);
}

static void Clear(NSNumber *w)
{
  Do(w, @"{escape}");
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Keys: browsing window")
    NSString *root, *dir;
    NSNumber *w;
    NSUInteger i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"keyrules");
    dir = Fixture(root);
    w = VOpen(client, dir, YES);
    VFocus(client, w);
    Keys(w, @"{cmd+1}");

    /* S-CORE-066, S-CORE-068: with nothing selected the first arrow selects
     * the first item and Tab the first, Shift-Tab the last. */
    Clear(w);
    Keys(w, @"{down}");
    PASS([SelOf(w) isEqual: @"apple.txt"], "S-CORE-066 icons: Down with nothing selected selects the first item");
    Clear(w);
    Keys(w, @"{tab}");
    PASS([SelOf(w) isEqual: @"apple.txt"], "S-CORE-068 Tab with nothing selected selects the first item");
    Clear(w);
    Keys(w, @"{shift+tab}");
    PASS([SelOf(w) isEqual: @"zeta"], "S-CORE-068 Shift-Tab with nothing selected selects the last item");
    Keys(w, @"{tab}");
    PASS([SelOf(w) isEqual: @"zeta"], "S-CORE-068 Tab stops at the last item");

    /* S-CORE-072: typing selects by name prefix. */
    Clear(w);
    Keys(w, @"f");
    PASS([SelOf(w) isEqual: @"fig.txt"], "S-CORE-072 typing f selects fig.txt");
    [NSThread sleepForTimeInterval: 1.3];
    Keys(w, @"g");
    PASS([SelOf(w) isEqual: @"grape.txt"], "S-CORE-072 after a pause a new letter starts a new prefix");

    /* S-CORE-070: Return with Shift renames nothing; the next letter then
     * still selects by name. */
    Pick(w, @"cherry.txt");
    Keys(w, @"{shift+return}");
    [NSThread sleepForTimeInterval: 1.3];
    Keys(w, @"f");
    PASS([SelOf(w) isEqual: @"fig.txt"], "S-CORE-070 Shift-Return does not start a rename");
    /* The old application opens the file on Shift-Return.  The text editor
     * it starts must not outlive the test: its window would take the clicks
     * on the desktop of the tests that run after this one. */
    ShStopProgram(@"TextEdit", 10.0);

    /* S-CORE-078: Tab in an edited name ends the edit and the next Tab
     * steps on from that item. */
    Pick(w, @"fig.txt");
    Keys(w, @"{return}");
    Keys(w, @"{tab}");
    PASS([SelOf(w) isEqual: @"fig.txt"], "S-CORE-078 Tab in the editor ends the edit and keeps the selection");
    Keys(w, @"{tab}");
    PASS([SelOf(w) isEqual: @"grape.txt"], "S-CORE-078 the next Tab moves to the next item");

    /* List view: Up with nothing selected is the last row; Option jumps. */
    Keys(w, @"{cmd+2}");
    Clear(w);
    Keys(w, @"{up}");
    PASS([SelOf(w) isEqual: @"zeta"], "S-CORE-066 list: Up with nothing selected selects the last row");
    Pick(w, @"fig.txt");
    Keys(w, @"{alt+up}");
    PASS([SelOf(w) isEqual: @"apple.txt"], "S-CORE-066 list: Option-Up selects the first row");
    Keys(w, @"{alt+down}");
    PASS([SelOf(w) isEqual: @"zeta"], "S-CORE-066 list: Option-Down selects the last row");

    /* S-CORE-067: disclosure keys in a list. */
    Pick(w, @"sub");
    i = Count(w);
    Keys(w, @"{right}");
    PASS(Count(w) == i + 1 && [SelOf(w) isEqual: @"sub"], "S-CORE-067 list: Right opens a folder and stays on it");
    Keys(w, @"{right}");
    PASS([SelOf(w) isEqual: @"inner.txt"], "S-CORE-067 list: Right on an open folder selects its first row");
    Keys(w, @"{left}");
    PASS([SelOf(w) isEqual: @"sub"], "S-CORE-067 list: Left on a row selects its folder");
    Keys(w, @"{left}");
    PASS(Count(w) == i && [SelOf(w) isEqual: @"sub"], "S-CORE-067 list: Left on an open folder closes it");

    /* Column view: with nothing selected Right selects the first item.
     * Escape does not drop the selection of a column view, so the view is
     * entered with nothing selected. */
    Clear(w);
    Keys(w, @"{cmd+1}");
    Clear(w);
    Keys(w, @"{cmd+3}");
    Keys(w, @"{right}");
    PASS([SelOf(w) isEqual: @"apple.txt"], "S-CORE-066 columns: Right with nothing selected selects the first item");
    Keys(w, @"{escape}");
    PASS([SelOf(w) isEqual: @"apple.txt"], "S-VIEW-216 columns: Escape leaves the selection alone");

    /* S-CORE-114: Duplicate leaves the copy selected. */
    Keys(w, @"{cmd+1}");
    Pick(w, @"apple.txt");
    Keys(w, @"{cmd+d}");
    PASS(VPOLL(5.0, [SelOf(w) isEqual: @"apple copy.txt"]), "S-CORE-114 Duplicate selects the copy");

    /* S-CORE-070: Command-O opens a folder in a window of its own,
     * Command-Down in the same window. */
    Pick(w, @"sub");
    Keys(w, @"{cmd+o}");
    PASS(VPOLL(5.0, [VViewersShowing(client, [dir stringByAppendingPathComponent: @"sub"]) count] > 0),
         "S-CORE-070 Command-O opens a folder in a window of its own");
    VCloseAllUnder(client, [dir stringByAppendingPathComponent: @"sub"]);
    w = VOpen(client, dir, NO);
    VFocus(client, w);
    Pick(w, @"sub");
    Keys(w, @"{cmd+down}");
    PASS(VPOLL(5.0, [SelOf(w) isEqual: @""] && Count(w) == 1),
         "S-CORE-070 Command-Down opens a folder in the same window");

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Keys: browsing window")

  [pool release];
  return 0;
}
