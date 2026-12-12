/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_CompletionFieldFolders.m - Go to Folder suggests folders only: a bare
 * name completes among the folders of the home folder, never to the name of
 * an application or a command, and a path never to a file.  Connect to
 * Server suggests nothing. */

#import "CompletionField.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#include <unistd.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *home = [NSHomeDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"cfTest-%d", (int)getpid()]];
  NSString *base = [home lastPathComponent];
  CompletionField *field;

  [NSApplication sharedApplication];
  [fm createDirectoryAtPath:[home stringByAppendingPathComponent:@"zqFolder"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  [fm createFileAtPath:[home stringByAppendingPathComponent:@"zqaFile"]
              contents:[NSData data]
            attributes:nil];
  [fm createDirectoryAtPath:[home stringByAppendingPathComponent:@"zqbFolder"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];

  /* More folders of the same prefix, so a completion that went by the
   * order the directory lists them in would pick one of these. */
  for (int i = 0; i < 30; i++) {
    [fm createDirectoryAtPath:[home stringByAppendingPathComponent:[NSString
                                                                       stringWithFormat:@"zqc%02d",
                                                                                        i]]
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
  }

  field = [[[CompletionField alloc] initWithFrame:NSMakeRect(0, 0, 200, 20)] autorelease];
  [field setCompletionKind:CompletionFieldFolders];

  /* A bare name is looked up in the home folder, where the test's own folder
   * is: its name completes, and a name inside it is a path. */
  PASS_EQUAL([field completionForText:[base substringToIndex:[base length] - 1]],
             [base stringByAppendingString:@"/"],
             "a bare name completes among the folders of the home folder");
  PASS_EQUAL([field completionForText:[base stringByAppendingPathComponent:@"zqF"]],
             [base stringByAppendingString:@"/zqFolder/"],
             "a name inside a folder of the home folder completes there");
  PASS_EQUAL([field completionForText:[base stringByAppendingPathComponent:@"zqa"]], nil,
             "a file is never suggested");
  PASS_EQUAL([field completionForText:[home stringByAppendingPathComponent:@"zq"]],
             [home stringByAppendingString:@"/zqFolder/"],
             "a path completes to the first folder by name");
  PASS_EQUAL([field completionForText:[home stringByAppendingPathComponent:@"zqa"]], nil,
             "a path never completes to a file");
  PASS_EQUAL([field completionForText:[home stringByAppendingPathComponent:@"zqb"]],
             [home stringByAppendingString:@"/zqbFolder/"],
             "a folder after a file of the same prefix is found");

  [field setCompletionKind:CompletionFieldNothing];
  PASS_EQUAL([field completionForText:@"sftp://zq"], nil, "a server address is not completed");
  PASS_EQUAL([field completionForText:base], nil, "nor anything else");

  [fm removeItemAtPath:home error:NULL];
  [arp release];
  return 0;
}
