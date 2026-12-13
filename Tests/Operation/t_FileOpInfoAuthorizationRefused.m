/* t_FileOpInfoAuthorizationRefused.m - an operation that needs an
 * administrator's password goes no further when the user cancels the
 * request for it: cancelling used to run it as the user, who then got one
 * permission error per item.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import "FileOpInfo.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>

/* Answers the password question without an alert and records which way
 * the operation went. */
@interface AnsweredFileOpInfo : FileOpInfo {
@public
  FileOpAuthorization answer;
  BOOL ranAsUser;
  BOOL ranAsAdministrator;
  BOOL ended;
}
@end

@implementation AnsweredFileOpInfo
- (FileOpAuthorization)askForAuthorization
{
  return answer;
}
- (void)detachOperationThread
{
  ranAsUser = YES;
}
- (void)launchPrivilegedExecutor
{
  ranAsAdministrator = YES;
}
- (void)endOperation
{
  ended = YES;
}
@end

static AnsweredFileOpInfo *startWithAnswer(FileOpAuthorization answer)
{
  NSString *tmp = NSTemporaryDirectory();
  AnsweredFileOpInfo *op = [AnsweredFileOpInfo operationOfType:NSWorkspaceCopyOperation
                                                           ref:1
                                                        source:tmp
                                                   destination:tmp
                                                         files:@[ @{ @"name" : @"a" } ]
                                                  confirmation:NO
                                                     usewindow:NO
                                                    controller:nil];

  op->answer = answer;
  [op startOperation];
  return op;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  AnsweredFileOpInfo *op;

  op = startWithAnswer(FileOpAuthorizationRefused);
  PASS(op->ended && op->ranAsUser == NO && op->ranAsAdministrator == NO,
       "a cancelled password request ends the operation without running it");

  op = startWithAnswer(FileOpAuthorizationGranted);
  PASS(op->ranAsAdministrator && op->ranAsUser == NO && op->ended == NO,
       "a given password runs the operation as the administrator");

  op = startWithAnswer(FileOpAuthorizationNotNeeded);
  PASS(op->ranAsUser && op->ranAsAdministrator == NO && op->ended == NO,
       "an operation the user may do runs as the user");

  [arp release];
  return 0;
}
