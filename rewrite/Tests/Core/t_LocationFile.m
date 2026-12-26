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
    PASS_EQUAL([GWLocationFile linkOfFileAtPath:path], @"http://example.org/a?b=1&c=<2>",
               "the file written is read back")
    RemoveFolder(root);
    END_SET("the file")

    START_SET("S-CORE-093 reading the link")
    NSData *xml = [GWLocationFile contentsForURL:@"sftp://bob@example.invalid:2222"];
    PASS_EQUAL([GWLocationFile linkInContents:xml resourceFork:nil],
               @"sftp://bob@example.invalid:2222", "an XML property list")
    NSData *binary =
        [NSPropertyListSerialization dataFromPropertyList:@{ @"URL" : @"https://example.org/" }
                                                   format:NSPropertyListBinaryFormat_v1_0
                                         errorDescription:NULL];
    PASS_EQUAL([GWLocationFile linkInContents:binary resourceFork:nil], @"https://example.org/",
               "a binary property list")
    NSData *ini =
        [@"[DEFAULT]\r\nBASEURL=http://other.invalid/\r\n[InternetShortcut]\r\n"
         @"IDList=\r\nURL=http://example.org/x\r\n" dataUsingEncoding:NSUTF8StringEncoding];
    PASS_EQUAL([GWLocationFile linkInContents:ini resourceFork:nil], @"http://example.org/x",
               "the URL of the InternetShortcut group of a .url file, not another group's")
    NSData *fork = [GWAlias
        resourceForkWithType:"url "
                  resourceID:256
                        data:[@"ftp://example.org/" dataUsingEncoding:NSUTF8StringEncoding]];
    PASS_EQUAL([GWLocationFile linkInContents:[NSData data] resourceFork:fork],
               @"ftp://example.org/", "an empty file with the link in its classic fork")
    PASS([GWLocationFile linkInContents:[GWLocationFile contentsForURL:@"no link"]
                           resourceFork:nil] == nil,
         "words are no link")
    PASS([GWLocationFile linkInContents:[@"plain text" dataUsingEncoding:NSUTF8StringEncoding]
                           resourceFork:nil] == nil,
         "nor is a text file")
    NSString *other = MakeTempFolder();
    NSString *misnamed = [other stringByAppendingPathComponent:@"page.txt"];
    [xml writeToFile:misnamed atomically:NO];
    PASS([GWLocationFile linkOfFileAtPath:misnamed] == nil,
         "a file not named as a location file is not read")
    NSString *shortcut = [other stringByAppendingPathComponent:@"Page.URL"];
    [ini writeToFile:shortcut atomically:NO];
    PASS_EQUAL([GWLocationFile linkOfFileAtPath:shortcut], @"http://example.org/x",
               "the extension is compared without case")
    RemoveFolder(other);
    END_SET("S-CORE-093 reading the link")
  }
  return 0;
}
