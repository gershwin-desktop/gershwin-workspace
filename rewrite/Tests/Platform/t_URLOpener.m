/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The pure parts of the URL opener (S-SHELL-300 to S-SHELL-318; Q-B-0114,
 * Q-B-0115, Q-B-0116), on temporary XDG folders. */

#import "GWURLOpener.h"
#import "Testing.h"
#include <sys/stat.h>
#include <unistd.h>

static NSString *Root;

static void Write(NSString *relative, NSString *text)
{
  NSString *path = [Root stringByAppendingPathComponent:relative];
  [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [text writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL];
}

static NSString *Path(NSString *relative)
{
  return [Root stringByAppendingPathComponent:relative];
}

static NSString *Entry(NSString *exec)
{
  return
      [NSString stringWithFormat:@"[Desktop Entry]\nType=Application\nName=Test\nExec=%@\n", exec];
}

static NSDictionary *Env(void)
{
  return @{
    @"HOME" : Path(@"home"),
    @"XDG_CONFIG_HOME" : Path(@"home/.config"),
    @"XDG_CONFIG_DIRS" : [NSString stringWithFormat:@"%@:%@", Path(@"etc1"), Path(@"etc2")],
    @"XDG_DATA_HOME" : Path(@"home/.local/share"),
    @"XDG_DATA_DIRS" : [NSString stringWithFormat:@"%@:%@", Path(@"share1"), Path(@"share2")],
    @"PATH" : Path(@"bin")
  };
}

int main(void)
{
  @autoreleasepool {
    Root = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"urlopener%d", getpid()]];

    [[NSFileManager defaultManager] removeItemAtPath:Root error:NULL];

    START_SET("S-SHELL-301 folders")
    NSDictionary *none = @{ @"HOME" : @"/h" };
    PASS([GWXDGConfigDirectories(none) isEqual:(@[ @"/h/.config", @"/etc/xdg" ])],
         "config defaults");
    PASS([GWXDGDataDirectories(none)
             isEqual:(@[ @"/h/.local/share", @"/usr/local/share", @"/usr/share" ])],
         "data defaults");
    NSDictionary *set = @{
      @"HOME" : @"/h",
      @"XDG_CONFIG_HOME" : @"/c",
      @"XDG_CONFIG_DIRS" : @"/a:/b",
      @"XDG_DATA_HOME" : @"/d",
      @"XDG_DATA_DIRS" : @"/x:/y"
    };
    PASS([GWXDGConfigDirectories(set) isEqual:(@[ @"/c", @"/a", @"/b" ])], "config from variables");
    PASS([GWXDGDataDirectories(set) isEqual:(@[ @"/d", @"/x", @"/y" ])], "data from variables");
    NSDictionary *bad = @{
      @"HOME" : @"/h",
      @"XDG_CONFIG_HOME" : @"rel",
      @"XDG_CONFIG_DIRS" : @"/a::rel:/b",
      @"XDG_DATA_HOME" : @"",
      @"XDG_DATA_DIRS" : @"."
    };
    PASS([GWXDGConfigDirectories(bad) isEqual:(@[ @"/h/.config", @"/a", @"/b" ])],
         "relative and empty entries are ignored");
    PASS([GWXDGDataDirectories(bad)
             isEqual:(@[ @"/h/.local/share", @"/usr/local/share", @"/usr/share" ])],
         "an empty home and only relative dirs take the defaults");
    END_SET("S-SHELL-301 folders")

    START_SET("S-SHELL-306 escapes")
    PASS([GWDesktopUnescape(@"a\\sb\\nc\\td\\re\\\\f") isEqual:@"a b\nc\td\re\\f"],
         "the five escapes");
    PASS([GWDesktopUnescape(@"a\\qb\\") isEqual:@"a\\qb\\"],
         "unknown escapes and a lone backslash stay (Q-B-0116)");
    END_SET("S-SHELL-306 escapes")

    START_SET("S-SHELL-303 association list")
    NSDictionary *list = GWParseAssociationList(
        @"# comment\n[Default Applications]\nx-scheme-handler/http=a.desktop;b.desktop;\n"
        @"junk line\n=nokey\nx-scheme-handler/ftp = f.desktop\n[Removed Associations]\n"
        @"x-scheme-handler/http=c.desktop;;d\\;e.desktop\n[Broken\nmore=1\n");
    NSDictionary *defaults = [list objectForKey:@"Default Applications"];
    PASS([[defaults objectForKey:@"x-scheme-handler/http"]
             isEqual:(@[ @"a.desktop", @"b.desktop" ])],
         "values split at semicolons, trailing empty dropped");
    PASS([[defaults objectForKey:@"x-scheme-handler/ftp"] isEqual:(@[ @"f.desktop" ])],
         "blanks around the equal sign are ignored and one stray line costs only itself");
    PASS([[[list objectForKey:@"Removed Associations"] objectForKey:@"x-scheme-handler/http"]
             isEqual:(@[ @"c.desktop", @"d;e.desktop" ])],
         "an escaped semicolon stays inside an item");
    PASS([list objectForKey:@"Broken"] == nil, "a broken group line is lost");
    END_SET("S-SHELL-303 association list")

    START_SET("S-SHELL-310 strict desktop entry")
    PASS([GWDesktopEntry entryWithText:Entry(@"app %u") filePath:nil desktopID:nil] != nil,
         "a plain entry");
    GWDesktopEntry *good = [GWDesktopEntry
        entryWithText:@"# c\n[Desktop Entry]\nType = Application\nName=N\nName[de]=D\n"
                      @"Exec=app\\s%u\nIcon=ic\nPath=/tmp\n\n[Desktop Action x]\nName=X\n"
             filePath:nil
            desktopID:nil];
    PASS(good != nil && [[good name] isEqual:@"N"], "localized keys and other groups are ignored");
    PASS([[good exec] isEqual:@"app %u"], "string escapes of Exec are resolved");
    PASS([[good icon] isEqual:@"ic"] && [[good workingPath] isEqual:@"/tmp"], "icon and path");
    NSArray *refused = @[
      @"[Desktop Entry]\nType=Application\nName=N\n",
      @"[Desktop Entry]\nName=N\nExec=a\n",
      @"[Desktop Entry]\nType=Link\nName=N\nExec=a\n",
      @"[Desktop Entry]\nType=Application\nExec=a\n",
      @"[Desktop Entry]\nType=Application\nName=N\nExec=a\nHidden=true\n",
      @"[Desktop Entry]\nType=Application\nName=N\nExec=a\nHidden=yes\n",
      @"Type=Application\nName=N\nExec=a\n",
      @"[Other]\nType=Application\nName=N\nExec=a\n[Desktop Entry]\n",
      @"[Desktop Entry]\nType=Application\nName=N\nExec=a\nstray line\n",
      @"[Desktop Entry]\nType=Application\nName=N\nExec=a\nExec=b\n",
      @"[Desktop Entry]\nType=Application\nName=N\nExec=a\n[Desktop Entry]\nType=Application\n",
      @"[Desktop Entry]\nType=Application\nName=N\nExec=a\nba d=1\n",
      @"[Desktop Entry]\nType=Application\nName=N\nExec=a\n[Group\n",
      @"[Desktop Entry]\nType=Application\nName=N\nExec=a\nTryExec=/nonexistent/program\n",
      @"[Desktop Entry]\nType=Application\nName=N\nExec=a\nNAME[=x\n",
    ];
    NSUInteger i = 0;
    for (NSString *text in refused) {
      PASS([GWDesktopEntry entryWithText:text filePath:nil desktopID:nil] == nil,
           "refused case %lu", (unsigned long)i++);
    }
    Write(@"bad.desktop", @"x");
    NSData *latin = [NSData dataWithBytes:"[Desktop Entry]\nType=Application\nName=\xe9\nExec=a\n"
                                   length:48];
    [latin writeToFile:Path(@"latin.desktop") atomically:NO];
    PASS([GWDesktopEntry entryAtPath:Path(@"latin.desktop") desktopID:nil] == nil,
         "text that is not UTF-8 is refused");
    PASS([GWDesktopEntry entryAtPath:Path(@"missing.desktop") desktopID:nil] == nil, "no file");
    GWDesktopEntry *hide = [GWDesktopEntry
        entryWithText:@"[Desktop Entry]\nType=Application\nName=N\nExec=a\nNoDisplay=true\n"
             filePath:nil
            desktopID:nil];
    PASS(hide != nil, "NoDisplay only hides the menu entry, it stays a handler");
    PASS([GWDesktopEntry
             entryWithText:@"[Desktop Entry]\nType=Application\nName=N\nExec=a\nTryExec=/bin/sh\n"
                  filePath:nil
                 desktopID:nil] != nil,
         "TryExec that exists passes");
    END_SET("S-SHELL-310 strict desktop entry")

    START_SET("S-SHELL-312 Exec words")
    BOOL takes = NO;
    NSArray *w =
        GWDesktopExecWords(@"app --x \"a b\" %u", @"http://e/x?a=1&b=2", @"N", @"I", @"/k", &takes);
    PASS([w isEqual:(@[ @"app", @"--x", @"a b", @"http://e/x?a=1&b=2" ])] && takes,
         "split, quoted word and %%u");
    w = GWDesktopExecWords(@"app %U %%", @"http://e/", @"N", nil, nil, &takes);
    PASS([w isEqual:(@[ @"app", @"http://e/", @"%" ])], "%%U is the URL and %%%% a percent sign");
    w = GWDesktopExecWords(@"app --url=%u", @"http://e/", @"N", nil, nil, &takes);
    PASS([w isEqual:(@[ @"app", @"--url=http://e/" ])], "a code inside a word");
    w = GWDesktopExecWords(@"app %i %c %k %d %n", @"http://e/", @"My App", @"ic", @"/k.desktop",
                           &takes);
    PASS([w isEqual:(@[ @"app", @"--icon", @"ic", @"My App", @"/k.desktop" ])] && !takes,
         "%%i, %%c, %%k and the removed deprecated codes");
    w = GWDesktopExecWords(@"app %i", @"http://e/", @"N", nil, nil, &takes);
    PASS([w isEqual:(@[ @"app" ])], "%%i without an icon drops");
    w = GWDesktopExecWords(@"app \"a\\\\\\\\b \\$c \\\"d\\`e \\q\"", @"http://e/", @"N", nil, nil,
                           &takes);
    PASS([w isEqual:(@[ @"app", @"a\\\\b $c \"d`e \\q" ])] ||
             [w isEqual:(@[ @"app", @"a\\b $c \"d`e \\q" ])],
         "escapes inside quotes");
    w = GWDesktopExecWords(@"app \"a\\\\b\"", @"u:", @"N", nil, nil, &takes);
    PASS([w isEqual:(@[ @"app", @"a\\b" ])],
         "a doubled backslash in quotes is one (after the string unescape)");
    w = GWDesktopExecWords(@"app \"\" x", @"u:", @"N", nil, nil, &takes);
    PASS([w isEqual:(@[ @"app", @"", @"x" ])], "an empty quoted word is kept");
    w = GWDesktopExecWords(@"app %f", @"http://e/", @"N", nil, nil, &takes);
    PASS(w == nil, "%%f cannot take a web address");
    w = GWDesktopExecWords(@"app %f %u", @"file:///tmp/a%20b", @"N", nil, nil, &takes);
    PASS([w isEqual:(@[ @"app", @"/tmp/a b", @"file:///tmp/a%20b" ])],
         "%%f is the path of a file URL");
    for (NSString *bad in @[
           @"app 'x'", @"app \"x", @"app a;b", @"app a|b", @"app $HOME", @"app a\\ b",
           @"app \"%u\"", @"app %z", @"app %", @"%u app", @"", @"   ", @"app a>b", @"app ~/x",
           @"app *"
         ]) {
      PASS(GWDesktopExecWords(bad, @"http://e/", @"N", nil, nil, &takes) == nil, "refused: %s",
           [bad UTF8String]);
    }
    w = GWDesktopExecWords(@"app", @"http://e/", @"N", nil, nil, &takes);
    PASS([w isEqual:(@[ @"app" ])] && !takes, "no code: the URL is not carried");
    END_SET("S-SHELL-312 Exec words")

    START_SET("S-SHELL-304 precedence")
    Write(@"share1/applications/a.desktop", Entry(@"/bin/echo %u"));
    Write(@"share1/applications/b.desktop", Entry(@"/bin/echo %u"));
    Write(@"share2/applications/c.desktop", Entry(@"/bin/echo %u"));
    Write(@"share2/applications/d.desktop", Entry(@"/bin/echo %u"));
    Write(@"share1/applications/mimeinfo.cache",
          @"[MIME Cache]\nx-scheme-handler/web=b.desktop;a.desktop;\n");
    Write(@"share2/applications/mimeinfo.cache",
          @"[MIME Cache]\nx-scheme-handler/web=d.desktop;c.desktop;a.desktop;\n");
    PASS([GWURLSchemeCandidates(@"web", Env())
             isEqual:(@[ @"b.desktop", @"a.desktop", @"d.desktop", @"c.desktop" ])],
         "only caches: each folder's cache in the folder order, no duplicates");
    Write(@"etc2/mimeapps.list", @"[Added Associations]\nx-scheme-handler/web=c.desktop;\n");
    PASS([[GWURLSchemeCandidates(@"web", Env()) firstObject] isEqual:@"c.desktop"],
         "a list of a config folder comes before every cache");
    Write(@"etc1/mimeapps.list", @"[Default Applications]\nx-scheme-handler/web=d.desktop;\n");
    PASS([[GWURLSchemeCandidates(@"web", Env()) firstObject] isEqual:@"d.desktop"],
         "a default comes first");
    Write(@"home/.config/mimeapps.list",
          @"[Default Applications]\nx-scheme-handler/web=a.desktop\n");
    NSArray *got = GWURLSchemeCandidates(@"web", Env());
    PASS([[got firstObject] isEqual:@"a.desktop"] && [got count] == 4 &&
             [got indexOfObject:@"d.desktop"] == 1,
         "the user's default wins over the system's");
    Write(@"home/.config/mimeapps.list",
          @"[Default Applications]\nx-scheme-handler/web=a.desktop\n"
          @"[Removed Associations]\nx-scheme-handler/web=d.desktop;c.desktop\n");
    got = GWURLSchemeCandidates(@"web", Env());
    PASS([got isEqual:(@[ @"a.desktop", @"b.desktop" ])],
         "a removal hides the associations of every lower list and cache");
    Write(@"home/.config/mimeapps.list",
          @"[Added Associations]\nx-scheme-handler/web=a.desktop\n"
          @"[Removed Associations]\nx-scheme-handler/web=a.desktop\n");
    got = GWURLSchemeCandidates(@"web", Env());
    PASS([got containsObject:@"a.desktop"], "a removal does not hide what its own list adds");
    Write(@"home/.config/mimeapps.list", @"");
    Write(@"etc1/mimeapps.list", @"[Removed Associations]\nx-scheme-handler/web=a.desktop;\n");
    Write(@"share1/applications/mimeapps.list",
          @"[Added Associations]\nx-scheme-handler/web=a.desktop;\n");
    got = GWURLSchemeCandidates(@"web", Env());
    PASS(![got containsObject:@"a.desktop"],
         "a removal in the config folder hides the data folder's add and the caches");
    Write(@"etc1/mimeapps.list", @"");
    Write(@"share1/applications/mimeapps.list", @"");
    Write(@"home/.config/gershwin-mimeapps.list",
          @"[Default Applications]\nx-scheme-handler/web=c.desktop\n");
    NSMutableDictionary *desk = [Env() mutableCopy];
    [desk setObject:@"Foo:Gershwin" forKey:@"XDG_CURRENT_DESKTOP"];
    PASS([[GWURLSchemeCandidates(@"web", desk) firstObject] isEqual:@"c.desktop"],
         "the file named for the current desktop comes first (lower case name)");
    PASS([GWURLSchemeCandidates(@"Web", Env()) count] > 0, "the scheme is read in lower case");
    PASS([GWURLSchemeCandidates(@"a/b", Env()) count] == 0 &&
             [GWURLSchemeCandidates(@"", Env()) count] == 0 &&
             [GWURLSchemeCandidates(@"9x", Env()) count] == 0,
         "a scheme that is not a scheme has no handler");
    Write(@"home/.local/share/applications/mimeapps.list",
          @"[Default Applications]\nx-scheme-handler/data=b.desktop\n");
    PASS([[GWURLSchemeCandidates(@"data", Env()) firstObject] isEqual:@"b.desktop"],
         "the applications folder of the data home holds a list too");
    END_SET("S-SHELL-304 precedence")

    START_SET("S-SHELL-307 lookup by id")
    Write(@"share2/applications/sub/e.desktop", Entry(@"/bin/echo %u"));
    PASS([GWDesktopEntryForID(@"c.desktop", Env()) filePath] != nil, "found in a later folder");
    PASS([[GWDesktopEntryForID(@"sub-e.desktop", Env()) filePath] hasSuffix:@"sub/e.desktop"],
         "a dash may be a folder");
    PASS(GWDesktopEntryForID(@"nope.desktop", Env()) == nil, "missing");
    PASS(GWDesktopEntryForID(@"../x.desktop", Env()) == nil &&
             GWDesktopEntryForID(@"a", Env()) == nil,
         "ids with a slash or no .desktop suffix are refused");
    Write(@"share1/applications/c.desktop", @"[Desktop Entry]\nType=Application\n");
    PASS([[GWDesktopEntryForID(@"c.desktop", Env()) filePath] hasPrefix:Path(@"share2")],
         "an invalid file in an earlier folder does not shadow a valid later one");
    END_SET("S-SHELL-307 lookup by id")

    START_SET("S-SHELL-308 handler for a URL")
    Write(@"bin/prog", @"#!/bin/sh\n");
    chmod([Path(@"bin/prog") fileSystemRepresentation], 0755);
    Write(@"share1/applications/gone.desktop", Entry(@"nothere %u"));
    Write(@"share1/applications/nourl.desktop", Entry(@"prog"));
    Write(@"share1/applications/term.desktop",
          @"[Desktop Entry]\nType=Application\nName=T\nExec=prog %u\nTerminal=true\n");
    Write(@"share1/applications/ok.desktop", Entry(@"prog --open %u"));
    Write(@"home/.config/mimeapps.list",
          @"[Default "
          @"Applications]\nx-scheme-handler/"
          @"foo=gone.desktop;nourl.desktop;term.desktop;ok.desktop\n");
    NSArray *argv = nil;
    GWDesktopEntry *found = GWURLHandlerForURL(@"foo://x/y", Env(), &argv);
    PASS(found != nil && [[found desktopID] isEqual:@"ok.desktop"],
         "a missing program, an entry that cannot take the URL and a terminal entry are skipped");
    PASS([argv isEqual:(@[ Path(@"bin/prog"), @"--open", @"foo://x/y" ])], "program found on PATH");
    PASS(GWURLHandlerForURL(@"bar://x", Env(), &argv) == nil && argv == nil, "no handler");
    PASS(GWURLHandlerForURL(@"not a url", Env(), &argv) == nil, "no scheme");
    NSMutableDictionary *rel = [Env() mutableCopy];
    [rel setObject:@"bin:." forKey:@"PATH"];
    PASS(GWURLHandlerForURL(@"foo://x", rel, &argv) == nil,
         "a relative PATH entry is never searched (Q-B-0059)");
    END_SET("S-SHELL-308 handler for a URL")

    START_SET("S-SHELL-140 launching a desktop entry")
    GWDesktopEntry *plain =
        [GWDesktopEntry entryWithText:@"[Desktop Entry]\nType=Application\nName=N\nIcon=ic\n"
                                      @"Exec=prog --a %f %u %F %U %i -- %c\n"
                             filePath:@"/x/n.desktop"
                            desktopID:nil];
    PASS_EQUAL(GWDesktopLaunchCommand(plain, Env()),
               (@[ Path(@"bin/prog"), @"--a", @"--icon", @"ic", @"--", @"N" ]),
               "the file and address codes expand to nothing, the program is found on PATH");
    PASS(GWDesktopLaunchCommand([GWDesktopEntry entryWithText:Entry(@"nothere")
                                                     filePath:nil
                                                    desktopID:nil],
                                Env()) == nil,
         "an entry whose program is missing cannot be launched");
    Write(@"home/.local/share/icons/hicolor/48x48/apps/ic.png", @"x");
    PASS_EQUAL(GWDesktopIconPath(@"ic", GWXDGDataDirectories(Env())),
               Path(@"home/.local/share/icons/hicolor/48x48/apps/ic.png"),
               "a named icon is found in the icon theme");
    PASS_EQUAL(GWDesktopIconPath(Path(@"bin/prog"), GWXDGDataDirectories(Env())), Path(@"bin/prog"),
               "an absolute icon path is used as it is");
    PASS(GWDesktopIconPath(@"nothing", GWXDGDataDirectories(Env())) == nil,
         "an unknown name has no file");
    END_SET("S-SHELL-140 launching a desktop entry")

    [[NSFileManager defaultManager] removeItemAtPath:Root error:NULL];
  }
  return 0;
}
