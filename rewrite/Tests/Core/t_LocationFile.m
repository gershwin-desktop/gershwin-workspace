/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Location files from dropped links (S-CORE-092). */

#import "CoreTestSupport.h"
#import "GWAlias.h"
#import "GWLocationFile.h"
#import "Testing.h"

int main(void)
{
  @autoreleasepool {
    START_SET("names")
    PASS_EQUAL([GWLocationFile fileNameForURL:@"http://example.org/page"],
               @"example.org:page.webloc", "the scheme and its slashes go, a slash becomes a colon")
    PASS_EQUAL([GWLocationFile fileNameForURL:@"ftp://ftp.example.org/"], @"ftp.example.org.ftploc",
               "an ftp link is typed after the protocol, no trailing slash")
    PASS_EQUAL([GWLocationFile fileNameForURL:@"mailto:someone@example.org"],
               @"someone@example.org.mailloc", "a mail link")
    PASS([GWLocationFile fileNameForURL:@"just some words"] == nil, "words are no link")
    PASS([GWLocationFile fileNameForURL:@"/relative/path"] == nil, "a relative link is refused")
    PASS([GWLocationFile fileNameForURL:@"http://"] == nil, "a link that leaves no name is refused")
    END_SET("names")

    START_SET("the file")
    NSString *root = MakeTempFolder();
    NSString *error = nil;
    NSString *path = [GWLocationFile writeLocationForURL:@"http://example.org/a?b=1&c=<2>"
                                                inFolder:root
                                                   error:&error];
    PASS(path != nil && error == nil, "a location file is written")
    NSDictionary *plist =
        [NSPropertyListSerialization propertyListFromData:[NSData dataWithContentsOfFile:path]
                                         mutabilityOption:NSPropertyListImmutable
                                                   format:NULL
                                         errorDescription:NULL];
    PASS_EQUAL([plist objectForKey:@"URL"], @"http://example.org/a?b=1&c=<2>",
               "it is a property list holding the link")
    NSString *text = [NSString stringWithContentsOfFile:path
                                               encoding:NSUTF8StringEncoding
                                                  error:NULL];
    PASS([text rangeOfString:@"\t<key>URL</key>"].location != NSNotFound, "indented with tabs")
    NSData *info = [GWAlias finderInfoAtPath:path];
    PASS([info length] == 32 && memcmp([info bytes], "ilhtMACS", 8) == 0,
         "its Finder information names an internet location")
    PASS([[GWAlias resourceForkAtPath:path] length] > 0, "it has a classic fork")
    NSString *second = [GWLocationFile writeLocationForURL:@"http://example.org/a?b=1&c=<2>"
                                                  inFolder:root
                                                     error:NULL];
    PASS(second != nil && ![second isEqual:path], "a second drop of the same link gets a new name")
    RemoveFolder(root);
    END_SET("the file")
  }
  return 0;
}
