/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ColumnPackages.m - S-VIEW-214, S-CORE-112: in the column view a
 * package selected is one item, as a file is: the column after it is its
 * preview, not a listing of what it holds.  An application, a bundle, a
 * plug-in, an interface file and a rich text folder are packages; a plain
 * folder, a framework and a Workspace extension are folders to look into.
 * Measured on the old application. */

#import "ViewersCommon.h"

static WTPClient *client;

/* What the column view shows after name is selected: the number of
 * columns, the last one's name and whether it is a preview. */
static NSString *Shown(NSNumber *w, NSString *name, BOOL *preview)
{
  NSArray *columns;
  NSDictionary *last;

  [client.app selectItems: [NSArray arrayWithObject: name] inWindow: w];
  [client waitUntilIdle: 20.0];
  [NSThread sleepForTimeInterval: 0.3];
  columns = WTPPlain([client.app columnsInWindow: w]);
  last = [columns lastObject];
  *preview = [columns count] == 2 && [[last objectForKey: WTPColumnPreview] boolValue]
    && [[[last objectForKey: WTPColumnPath] lastPathComponent] isEqual: name];
  return [NSString stringWithFormat: @"%lu columns, the last %@%s", (unsigned long)[columns count],
                   [[last objectForKey: WTPColumnPath] lastPathComponent],
                   [[last objectForKey: WTPColumnPreview] boolValue] ? " (a preview)" : ""];
}

/* A listing of name itself, the second of two columns. */
static BOOL Listed(NSNumber *w, NSString *name, NSString **seen)
{
  NSArray *columns;
  NSDictionary *last;
  BOOL preview;

  *seen = Shown(w, name, &preview);
  columns = WTPPlain([client.app columnsInWindow: w]);
  last = [columns lastObject];
  return [columns count] == 2 && ![[last objectForKey: WTPColumnPreview] boolValue]
    && [[[last objectForKey: WTPColumnPath] lastPathComponent] isEqual: name];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Viewers: packages in columns")
    NSString *root, *app, *seen;
    NSNumber *w;
    NSArray *packages = [NSArray arrayWithObjects: @"Tool.app", @"Kit.bundle", @"Tab.plugin",
                                 @"Panel.gorm", @"Notes.rtfd", nil];
    NSArray *folders = [NSArray arrayWithObjects: @"Plain", @"Kit.framework", @"Look.gwext", nil];
    NSUInteger i;
    BOOL preview;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = VTempRoot(@"colpkg");
    for (i = 0; i < [packages count]; i++)
      {
        VTouch(VMkdir(root, [packages objectAtIndex: i]), @"inside.txt");
      }
    for (i = 0; i < [folders count]; i++)
      {
        VTouch(VMkdir(root, [folders objectAtIndex: i]), @"inside.txt");
      }
    /* The old application takes a folder named .app for an application
     * only once it holds the description of one. */
    app = [root stringByAppendingPathComponent: @"Tool.app"];
    VMkdir(app, @"Resources");
    [@"{ NSExecutable = Tool; }"
      writeToFile: [app stringByAppendingPathComponent: @"Resources/Info-gnustep.plist"]
       atomically: YES];
    VTouch(app, @"Tool");
    VTouch(root, @"plain.txt");

    w = VOpen(client, root, YES);
    PASS(w != nil, "a window of the folder opens")
    [client.app setViewType: WTPViewTypeColumn ofWindow: w];
    [client waitUntilIdle: 20.0];
    [NSThread sleepForTimeInterval: 0.5];

    seen = Shown(w, @"plain.txt", &preview);
    PASS(preview, "S-VIEW-214 a selected file gets the preview column (%s)", WTPStr(seen))
    for (i = 0; i < [packages count]; i++)
      {
        NSString *name = [packages objectAtIndex: i];

        seen = Shown(w, name, &preview);
        PASS(preview, "S-VIEW-214 a selected package, %s, gets the preview column, as a file"
             " does, not a column of what it holds (%s)", [name UTF8String], WTPStr(seen))
      }
    for (i = 0; i < [folders count]; i++)
      {
        NSString *name = [folders objectAtIndex: i];

        PASS(Listed(w, name, &seen), "S-VIEW-214 a selected folder, %s, gets a column of what it"
             " holds (%s)", [name UTF8String], WTPStr(seen))
      }

    VClose(client, w);
    VRemove(root);
  END_SET("Viewers: packages in columns")

  [pool release];
  return 0;
}
