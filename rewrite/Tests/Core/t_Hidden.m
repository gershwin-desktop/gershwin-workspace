/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Which entries are shown (S-CORE-006 to S-CORE-010). */

#import "CoreTestSupport.h"
#import "GWHiddenPolicy.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

static BOOL Shows(GWHiddenPolicy *policy, NSString *folder, NSString *name, NSSet *hiddenNames)
{
  WriteFile(folder, name, 1);
  return [policy showsItem:[GWItem itemAtPath:[folder stringByAppendingPathComponent:name]]
         folderHiddenNames:hiddenNames];
}

int main(void)
{
  @autoreleasepool {
    NSString *folder = MakeTempFolder();
    GWHiddenPolicy *open = [[GWHiddenPolicy alloc] initWithHideDotFiles:NO hiddenPaths:nil];
    GWHiddenPolicy *strict = [[GWHiddenPolicy alloc] initWithHideDotFiles:YES hiddenPaths:nil];

    START_SET("always hidden names")
    NSArray *never = @[
      @".DS_Store", @".DS_Store.sb-1234-abcd", @"._photo.png", @"__MACOSX", @".gwsort", @"Icon\r"
    ];
    for (NSString *name in never) {
      PASS([GWHiddenPolicy isAlwaysHiddenName:name], "%s is never shown", [name UTF8String])
      PASS(!Shows(open, folder, name, nil), "and the open policy agrees for %s", [name UTF8String])
    }
    PASS(![GWHiddenPolicy isAlwaysHiddenName:@"Icon"],
         "Icon without the carriage return is an ordinary name")
    PASS(![GWHiddenPolicy isAlwaysHiddenName:@"photo._png"],
         "a dot-underscore inside a name does not hide it")
    END_SET("always hidden names")

    START_SET("dot files")
    PASS(Shows(open, folder, @".profile", nil), "dot files show when the switch is off")
    PASS(!Shows(strict, folder, @".profile", nil), "dot files hide when the switch is on")
    PASS(Shows(strict, folder, @"plain.txt", nil), "ordinary names always show")
    BOOL written = WriteLabel([folder stringByAppendingPathComponent:@"plain.txt"], GWLabelNone);
    if (written) {
      /* Flags 0x4000 is the invisible bit. */
      unsigned char info[32] = { 0 };
      info[8] = 0x40;
#if defined(__linux__)
      setxattr([[folder stringByAppendingPathComponent:@"plain.txt"] fileSystemRepresentation],
               "user.com.apple.FinderInfo", info, sizeof(info), 0);
#endif
      GWItem *item = [GWItem itemAtPath:[folder stringByAppendingPathComponent:@"plain.txt"]];
      PASS(item.invisible, "the invisible flag is read from FinderInfo")
      PASS([open showsItem:item folderHiddenNames:nil],
           "invisible items show when the switch is off")
      PASS(![strict showsItem:item folderHiddenNames:nil],
           "invisible items hide when the switch is on")
    }
    END_SET("dot files")

    START_SET("hidden lists")
    PASS(!Shows(open, folder, @"secret.txt", [NSSet setWithObject:@"secret.txt"]),
         "a name in the folder's .hidden file is hidden whatever the switch")
    PASS(Shows(open, folder, @"other.txt", [NSSet setWithObject:@"secret.txt"]), "other names stay")
    NSString *listed = [folder stringByAppendingPathComponent:@"listed.txt"];
    GWHiddenPolicy *byPath = [[GWHiddenPolicy alloc] initWithHideDotFiles:NO
                                                              hiddenPaths:@[ listed ]];
    PASS(!Shows(byPath, folder, @"listed.txt", nil), "a path in the hidden-path list is hidden")
    PASS(Shows(byPath, folder, @"unlisted.txt", nil), "paths not in the list show")
    PASS(byPath.hideDotFiles == NO && strict.hideDotFiles == YES, "the policy reports its switch")
    END_SET("hidden lists")

    START_SET("S-PREF-106 a folder's .hidden file is read and written as the Files tab needs")
    NSString *box = [folder stringByAppendingPathComponent:@"box"];
    [[NSFileManager defaultManager] createDirectoryAtPath:box
                              withIntermediateDirectories:NO
                                               attributes:nil
                                                    error:NULL];
    for (NSString *name in @[ @"b", @"a10", @"a9", @".dot", @".DS_Store" ]) {
      WriteFile(box, name, 1);
    }
    PASS_EQUAL([GWHiddenPolicy hiddenNamesInFolder:box], @[], "no .hidden file hides nothing");
    PASS_EQUAL([GWHiddenPolicy hideableNamesInFolder:box], (@[ @"a9", @"a10", @"b" ]),
               "the names it can hide are the entries without dot files, in name order");
    [@"b\n\n  a9 \nb\ngone\n" writeToFile:[box stringByAppendingPathComponent:@".hidden"]
                               atomically:NO
                                 encoding:NSUTF8StringEncoding
                                    error:NULL];
    PASS_EQUAL([GWHiddenPolicy hiddenNamesInFolder:box], (@[ @"b", @"a9", @"gone" ]),
               "its lines are read in order, trimmed, each once, blank ones skipped");
    BOOL written = [GWHiddenPolicy writeHiddenNames:@[ @"a10", @"b" ] inFolder:box];
    PASS(written, "a new list is written");
    NSString *text =
        [NSString stringWithContentsOfFile:[box stringByAppendingPathComponent:@".hidden"]
                                  encoding:NSUTF8StringEncoding
                                     error:NULL];
    PASS_EQUAL(text, @"a10\nb\n", "one name per line");
    PASS([GWHiddenPolicy writeHiddenNames:@[] inFolder:box], "an empty list is written");
    text = [NSString stringWithContentsOfFile:[box stringByAppendingPathComponent:@".hidden"]
                                     encoding:NSUTF8StringEncoding
                                        error:NULL];
    PASS_EQUAL(text, @"", "as an empty file");
    PASS(![GWHiddenPolicy writeHiddenNames:@[ @"x" ]
                                  inFolder:[box stringByAppendingPathComponent:@"none"]],
         "a folder that is not there takes no list");
    END_SET("S-PREF-106 a folder's .hidden file is read and written as the Files tab needs")

    RemoveFolder(folder);
  }
  return 0;
}
