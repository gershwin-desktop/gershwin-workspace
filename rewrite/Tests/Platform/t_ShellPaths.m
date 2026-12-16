/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Go to Folder paths and suggestions, the viewers an unmount closes
 * (S-PLAT-608) and the terminal arguments, on a scratch folder. */

#import "GWShellPaths.h"
#import "Testing.h"

int main(void)
{
  @autoreleasepool {
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *root = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString
                                           stringWithFormat:@"t_ShellPaths-%d", (int)getpid()]];

    for (NSString *name in @[ @"quokkaland", @"quokkatown", @"other", @".hidden-dir" ]) {
      [files createDirectoryAtPath:[root stringByAppendingPathComponent:name]
          withIntermediateDirectories:YES
                           attributes:nil
                                error:NULL];
    }
    [@"x" writeToFile:[root stringByAppendingPathComponent:@"quokka-file.txt"]
           atomically:NO
             encoding:NSUTF8StringEncoding
                error:NULL];
    [@"x" writeToFile:[root stringByAppendingPathComponent:@"aaa-file"]
           atomically:NO
             encoding:NSUTF8StringEncoding
                error:NULL];

    START_SET("Go to Folder paths")
    PASS([GWGoToFolderPath(@"/tmp/../usr/", nil) isEqualToString:@"/usr"],
         "an absolute path is standardized");
    PASS([GWGoToFolderPath(@"~", nil) isEqualToString:NSHomeDirectory()],
         "the tilde is the home folder");
    PASS([GWGoToFolderPath(@"other", root)
             isEqualToString:[root stringByAppendingPathComponent:@"other"]],
         "a relative path is taken from the front window's folder");
    PASS([GWGoToFolderPath(@"x", nil)
             isEqualToString:[NSHomeDirectory() stringByAppendingPathComponent:@"x"]],
         "without a window a relative path is taken from the home folder");
    PASS(GWGoToFolderPath(@"  ", root) == nil, "blank text names nothing");
    END_SET("Go to Folder paths")

    START_SET("Go to Folder suggestions")
    NSString *quok = [root stringByAppendingPathComponent:@"quok"];
    PASS([GWFolderCompletionSuffix(quok, nil) isEqualToString:@"kaland"],
         "the first folder in name order completes the last component");
    PASS([GWFolderCompletionSuffix(@"oth", root) isEqualToString:@"er"],
         "relative text is completed from the base folder");
    PASS(GWFolderCompletionSuffix([root stringByAppendingPathComponent:@"aaa"], nil) == nil,
         "files are never suggested");
    PASS(GWFolderCompletionSuffix([root stringByAppendingPathComponent:@"other"], nil) == nil,
         "a name that is already a folder gets no suggestion");
    PASS(GWFolderCompletionSuffix([root stringByAppendingString:@"/"], nil) == nil,
         "nothing is suggested after a slash");
    PASS(GWFolderCompletionSuffix([root stringByAppendingPathComponent:@"zz"], nil) == nil,
         "a prefix no folder has gets no suggestion");
    PASS(GWFolderCompletionSuffix([root stringByAppendingPathComponent:@"h"], nil) == nil,
         "hidden folders are not suggested for a plain prefix");
    PASS([GWFolderCompletionSuffix([root stringByAppendingPathComponent:@".hid"], nil)
             isEqualToString:@"den-dir"],
         "hidden folders are suggested when a dot is typed");
    PASS(GWFolderCompletionSuffix([root stringByAppendingPathComponent:@"missing/qu"], nil) == nil,
         "a missing folder gives no suggestion and no error");
    END_SET("Go to Folder suggestions")

    START_SET("document packages")
    NSString *package = [root stringByAppendingPathComponent:@"thing.unclaimed"];
    [files createDirectoryAtPath:[package stringByAppendingPathComponent:@"Contents"]
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
    PASS(GWHasPackageLayout(package), "a folder with an extension and a Contents folder");
    PASS(!GWHasPackageLayout([root stringByAppendingPathComponent:@"other"]),
         "a plain folder is not a package");
    PASS(!GWHasPackageLayout([root stringByAppendingPathComponent:@"quokka-file.txt"]),
         "a file is not a package");
    END_SET("document packages")

    START_SET("unmounted paths (S-PLAT-608)")
    PASS(GWPathIsAtOrInside(@"/media/disk", @"/media/disk"), "the mount point itself");
    PASS(GWPathIsAtOrInside(@"/media/disk/a/b", @"/media/disk/"), "a folder inside it");
    PASS(!GWPathIsAtOrInside(@"/media/disk2", @"/media/disk"), "a sibling with a longer name");
    PASS(!GWPathIsAtOrInside(@"/media", @"/media/disk"), "the parent folder");
    PASS(!GWPathIsAtOrInside(nil, @"/media/disk"), "no path");
    END_SET("unmounted paths (S-PLAT-608)")

    START_SET("terminal arguments")
    PASS([GWTerminalArguments(@"  -e   sh ") isEqual:(@[ @"-e", @"sh" ])],
         "words separated by white space");
    PASS([GWTerminalArguments(@"") count] == 0 && [GWTerminalArguments(nil) count] == 0,
         "no arguments");
    END_SET("terminal arguments")

    [files removeItemAtPath:root error:NULL];
  }
  return 0;
}
