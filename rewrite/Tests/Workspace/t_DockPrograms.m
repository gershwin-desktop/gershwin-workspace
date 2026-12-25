/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Tiles for plain X11 programs (S-DOCK-068): one for each window class,
 * named and pictured from the desktop entry and the window's icon. */

#import "GWDockPrograms.h"
#import "Testing.h"
#include <unistd.h>

static GWClientWindow *Window(unsigned long ident, NSString *windowClass, NSString *instance,
                              int pid)
{
  return [[[GWClientWindow alloc] initWithID:ident
                                       title:@"t"
                                       class:windowClass
                                    instance:instance
                                         pid:pid
                                      hidden:NO
                                skipsTaskbar:NO
                                      mapped:YES] autorelease];
}

static void Write(NSString *path, NSString *text)
{
  [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-DOCK-068 one group for each window class")
  GWClientWindow *dialog = Window(9, @"Xmessage", @"xmessage", 40);
  dialog.secondary = YES;
  NSArray *windows = @[
    Window(1, @"XClock", @"xclock", 10), Window(2, @"XEyes", @"xeyes", 0),
    Window(3, @"XClock", @"xclock", 11), Window(4, @"GNUstep", @"TextEdit", 12),
    Window(5, @"Own", @"own", 13), Window(6, @"Gimp", @"gimp", 14), dialog, Window(7, @"", @"", 15)
  ];
  NSArray *groups =
      GWDockProgramGroups(windows, [NSSet setWithObject:@13], [NSSet setWithObject:@"gimp"]);
  PASS_EQUAL([groups valueForKey:GWProgramKey], (@[ @"xclock", @"xeyes", @"xmessage" ]),
             "toolkit windows, owned processes, bundle classes and nameless windows are left out");
  PASS_EQUAL([[groups objectAtIndex:0] objectForKey:GWProgramWindows], (@[ @1, @3 ]),
             "two windows of a class share one group");
  PASS_EQUAL([[groups objectAtIndex:0] objectForKey:GWProgramPids],
             ([NSSet setWithObjects:@10, @11, nil]), "with both processes");
  PASS([[[groups objectAtIndex:0] objectForKey:GWProgramHasMainWindow] boolValue],
       "it has a window of its own");
  PASS(![[[groups objectAtIndex:2] objectForKey:GWProgramHasMainWindow] boolValue],
       "a class with dialogs only makes no tile");
  END_SET("S-DOCK-068 one group for each window class")

  START_SET("S-DOCK-068 the desktop entry of a class")
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:@"t_DockPrograms"];
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  NSString *apps = [root stringByAppendingPathComponent:@"applications"];
  NSString *header = @"[Desktop Entry]\nType=Application\n";
  Write([apps stringByAppendingPathComponent:@"debian-xterm.desktop"],
        [header stringByAppendingString:@"Name=XTerm\nExec=xterm -u8\nIcon=mini.xterm\n"]);
  Write([apps stringByAppendingPathComponent:@"org.example.Viewer.desktop"],
        [header stringByAppendingString:@"Name=Picture Viewer\nExec=eog\n"]);
  Write([apps stringByAppendingPathComponent:@"eyes.desktop"],
        [header stringByAppendingString:@"Name=Eyes\nExec=/bin/e\nStartupWMClass=XEyes\n"]);
  Write([root stringByAppendingPathComponent:@"pixmaps/mini.xterm.xpm"], @"x");
  NSArray *directories = @[ root ];
  PASS_EQUAL([GWDockEntryForClass(@"XEyes", @"xeyes", directories) name], @"Eyes",
             "the entry that declares the class");
  PASS_EQUAL([GWDockEntryForClass(@"XTerm", @"xterm", directories) name], @"XTerm",
             "else the one whose program is the instance");
  PASS_EQUAL([GWDockEntryForClass(@"Viewer", @"viewer", directories) name], @"Picture Viewer",
             "a reverse domain id names the class in its last part");
  PASS(GWDockEntryForClass(@"XClock", @"xclock", directories) == nil, "none for an unknown class");
  PASS_EQUAL(GWDesktopIconPath(@"mini.xterm", directories),
             [root stringByAppendingPathComponent:@"pixmaps/mini.xterm.xpm"],
             "an icon name is looked up in the icon folders");
  PASS(GWDesktopIconPath(@"nothing", directories) == nil, "a missing icon is none");

  /* What a kept program file starts (S-DOCK-016): a program's windows go to
   * the kept tile they belong to, also after a restart. */
  NSString *xterm = [apps stringByAppendingPathComponent:@"debian-xterm.desktop"];
  NSString *eyes = [apps stringByAppendingPathComponent:@"eyes.desktop"];
  PASS(GWDockKeptFileStartsProgram(xterm, @"XTerm", @"xterm", nil, nil),
       "a kept desktop entry starts the class it names");
  PASS(GWDockKeptFileStartsProgram(eyes, @"XEyes", @"xeyes", nil, nil) &&
           !GWDockKeptFileStartsProgram(eyes, @"XTerm", @"xterm", nil, nil),
       "an entry that declares a class starts that class only");
  PASS(GWDockKeptFileStartsProgram(@"/usr/bin/xterm", @"XTerm", @"xterm", nil, nil) &&
           !GWDockKeptFileStartsProgram(@"/usr/bin/xclock", @"XTerm", @"xterm", nil, nil),
       "a kept program file starts the instance it is named as");
  PASS(GWDockKeptFileStartsProgram(@"/opt/run", @"Big", @"big", nil, @"/opt/run") &&
           GWDockKeptFileStartsProgram(xterm, @"Other", @"other", xterm, nil),
       "the program file or desktop entry the program was found to have starts it");
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  END_SET("S-DOCK-068 the desktop entry of a class")

  START_SET("S-DOCK-068 the window's own icon")
  NSMutableArray *cardinals = [NSMutableArray arrayWithObjects:@1, @1, @0x80ff0000, @2, @1, nil];
  [cardinals addObject:@0xff00ff00];
  [cardinals addObject:@0xff0000ff];
  NSDictionary *icon = GWDockWindowIcon(cardinals);
  PASS([[icon objectForKey:@"width"] intValue] == 2 &&
           [[icon objectForKey:@"height"] intValue] == 1,
       "the largest of small icons is taken");
  const unsigned char *bytes = [[icon objectForKey:@"pixels"] bytes];
  PASS(bytes[0] == 0 && bytes[1] == 255 && bytes[3] == 255 && bytes[6] == 255,
       "ARGB cardinals become RGBA bytes");
  NSDictionary *half = GWDockWindowIcon(@[ @1, @1, @0x80ff0000 ]);
  bytes = [[half objectForKey:@"pixels"] bytes];
  PASS(bytes[0] == 128 && bytes[3] == 128, "with the colour premultiplied by the alpha");
  PASS(GWDockWindowIcon(@[ @4, @4, @0 ]) == nil && GWDockWindowIcon(@[]) == nil,
       "a cut off property is no icon");
  END_SET("S-DOCK-068 the window's own icon")

  START_SET("S-DOCK-068 the program file a process runs")
#if defined(__linux__) || defined(__FreeBSD__)
  NSString *own = [GWProcessTree executableOfProcess:getpid()];
  PASS([[own lastPathComponent] isEqualToString:@"t_DockPrograms"],
       "the program file of a process is read from the process table (%s)", [own UTF8String]);
#endif
  PASS([GWProcessTree executableOfProcess:0] == nil, "no process has none");
  END_SET("S-DOCK-068 the program file a process runs")

  [pool release];
  return 0;
}
