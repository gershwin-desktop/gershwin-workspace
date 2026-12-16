/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Drops.m - things that arrive from outside a folder window and a view
 * option that is written to the folder's store.  Cards: Q-A-0263 and
 * Q-A-0264 (a dropped link becomes a location file), Q-C-0035 and
 * Q-C-0046 (a background picture is stored as an alias and as a path). */

#import <sys/xattr.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "MiscSupport.h"

static BOOL MDPoll(BOOL (^cond)(void), NSTimeInterval secs)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: secs];

  while (!cond() && [until timeIntervalSinceNow] > 0)
    {
      usleep(100000);
    }
  return cond();
}

static NSNumber *MDOpen(WTPClient *c, NSString *dir)
{
  NSDictionary *a = [c.app openFolder: dir newBrowser: YES];

  [c waitUntilIdle: 20.0];
  return [WTPClient succeeded: a] ? [NSNumber numberWithInteger: [[a objectForKey: WTPKeyWindow] integerValue]]
                                  : nil;
}

static ssize_t MDXattrSize(NSString *path, const char *name)
{
  return getxattr([path fileSystemRepresentation], name, NULL, 0);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  WTPClient *client = [WTPClient connectWithTimeout: 3.0];

  START_SET("Q-A-0263 / Q-A-0264 dropped links")
    NSString *root, *loc, *text;
    NSNumber *w;
    NSDictionary *answer, *plist;
    NSArray *names;
    NSString *ftp = nil;
    NSUInteger i;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = MSFreshRoot(@"drops");
    w = MDOpen(client, root);
    PASS(w != nil, "the folder is open")
    [client.app setViewType: WTPViewTypeIcon ofWindow: w];
    [client waitUntilIdle: 20.0];

    answer = [client.app dropPayload: [NSDictionary dictionaryWithObject: @"http://example.org/page"
                                                                  forKey: WTPDropURL]
                            inWindow: w
                             atPoint: @""];
    PASS([WTPClient succeeded: answer], "a link is dropped on the folder window (%s)",
         WTPStr([answer objectForKey: WTPKeyError]))
    loc = [root stringByAppendingPathComponent: @"example.org:page.webloc"];

    /* Q-A-0264: named after the URL without scheme and slashes. */
    PASS(MDPoll(^BOOL { return [fm fileExistsAtPath: loc]; }, 10.0),
         "Q-A-0264 the file is named after the URL without its scheme: example.org:page.webloc (%s)",
         WTPStr([fm contentsOfDirectoryAtPath: root error: NULL]))

    /* Q-A-0263: a property list with the URL key, in the tab-indented
     * form, with a fork and Finder Info. */
    text = [NSString stringWithContentsOfFile: loc encoding: NSUTF8StringEncoding error: NULL];
    plist = [NSPropertyListSerialization propertyListFromData: [NSData dataWithContentsOfFile: loc]
                                             mutabilityOption: NSPropertyListImmutable
                                                       format: NULL
                                             errorDescription: NULL];
    PASS([[plist objectForKey: @"URL"] isEqual: @"http://example.org/page"],
         "Q-A-0263 the file is a property list whose URL is the dropped link (%s)", WTPStr(plist))
    PASS([text rangeOfString: @"\t<key>URL</key>"].location != NSNotFound
           || [text rangeOfString: @"\t<dict>"].location != NSNotFound,
         "Q-A-0263 and its lines are indented with tabs")
    PASS(MDXattrSize(loc, "user.com.apple.FinderInfo") > 0
           && MDXattrSize(loc, "user.com.apple.ResourceFork") > 0,
         "Q-A-0263 it carries Finder Info and a classic fork")

    /* An ftp link is named and typed after its protocol. */
    answer = [client.app dropPayload: [NSDictionary dictionaryWithObject: @"ftp://ftp.example.org/"
                                                                  forKey: WTPDropURL]
                            inWindow: w
                             atPoint: @""];
    PASS([WTPClient succeeded: answer], "an ftp link is dropped as well")
    PASS(MDPoll(^BOOL {
                  return [[[fm contentsOfDirectoryAtPath: root error: NULL] pathsMatchingExtensions:
                                                              [NSArray arrayWithObject: @"ftploc"]] count] > 0;
                },
                10.0),
         "Q-A-0264 an ftp link is typed after the protocol: a .ftploc file (%s)",
         WTPStr([fm contentsOfDirectoryAtPath: root error: NULL]))
    names = [fm contentsOfDirectoryAtPath: root error: NULL];
    for (i = 0; i < [names count]; i++)
      {
        if ([[names objectAtIndex: i] hasSuffix: @".ftploc"])
          {
            ftp = [names objectAtIndex: i];
          }
      }
    PASS(ftp != nil && [ftp rangeOfString: @"/"].location == NSNotFound
           && [ftp rangeOfString: @"://"].location == NSNotFound,
         "Q-A-0264 its name has no scheme and no slash (%s)", WTPStr(ftp))

    /* Text that is not a link is not made into a file. */
    answer = [client.app dropPayload: [NSDictionary dictionaryWithObject: @"just some words"
                                                                  forKey: WTPDropText]
                            inWindow: w
                             atPoint: @""];
    usleep(500000);
    PASS(![WTPClient succeeded: answer] && [[fm contentsOfDirectoryAtPath: root error: NULL] count] <= 3,
         "text that is no link is refused (%s)", WTPStr(answer))
    [client.app closeWindow: w];
    [client waitUntilIdle: 20.0];
    [fm removeItemAtPath: root error: NULL];
  END_SET("Q-A-0263 / Q-A-0264 dropped links")

  [pool release];
  return 0;
}
