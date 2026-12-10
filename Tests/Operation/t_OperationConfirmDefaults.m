/* t_OperationConfirmDefaults.m - only operations the Trash cannot undo
 * ask before they start, unless the user has chosen otherwise.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import "FSNAlias.h"
#import "Operation.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static BOOL asks(NSString *operation)
{
  return ![[NSUserDefaults standardUserDefaults]
      boolForKey:[operation stringByAppendingString:@"Confirm"]];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

  [Operation class];

  PASS(!asks(NSWorkspaceCopyOperation), "a copy does not ask");
  PASS(!asks(NSWorkspaceMoveOperation), "a move does not ask");
  PASS(!asks(NSWorkspaceDuplicateOperation), "a duplicate does not ask");
  PASS(!asks(FSNWorkspaceCreateAliasOperation), "making an alias does not ask");
  PASS(!asks(NSWorkspaceRecycleOperation), "moving to the Trash does not ask");
  PASS(asks(NSWorkspaceDestroyOperation), "deleting immediately asks");

  /* A volatile domain ahead of the registered defaults stands in for the
   * user's choice without writing to the user's defaults. */
  [defaults
      setVolatileDomain:[NSDictionary dictionaryWithObject:[NSNumber numberWithBool:NO]
                                                    forKey:[NSWorkspaceCopyOperation
                                                               stringByAppendingString:@"Confirm"]]
                forName:@"UserChoice"];
  [defaults setSearchList:[[NSArray arrayWithObject:@"UserChoice"]
                              arrayByAddingObjectsFromArray:[defaults searchList]]];
  PASS(asks(NSWorkspaceCopyOperation), "a user who wants copies confirmed is asked");

  [pool release];
  return 0;
}
