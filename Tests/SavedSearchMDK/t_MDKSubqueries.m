/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Every way of appending a subquery hangs it under its parent the same
 * way: with its compound operator, its parent and the parent's folders;
 * a query already appended is not appended twice, and a closed query takes
 * none. */

#import <Foundation/Foundation.h>
#import "MDKQuery.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSArray *folders = @[ @"/a", @"/b" ];
  MDKQuery *root = [MDKQuery query];
  MDKQuery *group;
  MDKQuery *leaf;
  MDKQuery *moved = [MDKQuery query];
  BOOL raised = NO;

  [root setSearchPaths: folders];

  group = [root appendSubqueryWithCompoundOperator: GMDOrCompoundOperator];
  PASS([group parentQuery] == root && [group compoundOperator] == GMDOrCompoundOperator
       && [[group searchPaths] isEqual: folders],
       "a new group hangs under its parent with its operator and folders");

  [root appendSubqueryWithCompoundOperator: GMDAndCompoundOperator
                                 attribute: @"GSMDItemFSName"
                               searchValue: @"x"
                              operatorType: MDKEqualToOperatorType
                             caseSensitive: YES];
  leaf = [[root subqueries] lastObject];
  PASS([[root subqueries] count] == 2 && [leaf parentQuery] == root
       && [leaf compoundOperator] == GMDAndCompoundOperator
       && [[leaf searchPaths] isEqual: folders],
       "an attribute query hangs under its parent the same way");

  [root appendSubquery: moved compoundOperator: GMDAndCompoundOperator];
  [root appendSubquery: moved compoundOperator: GMDOrCompoundOperator];
  PASS([[root subqueries] count] == 3 && [moved compoundOperator] == GMDAndCompoundOperator,
       "a query already appended is not appended again");

  NS_DURING
    {
      [root appendSubqueryWithCompoundOperator: GMDAndCompoundOperator
                                     attribute: @"GSMDItemFSName"
                                   searchValue: nil
                                  operatorType: MDKEqualToOperatorType
                                 caseSensitive: YES];
    }
  NS_HANDLER
    {
      raised = [[localException name] isEqual: NSInvalidArgumentException];
    }
  NS_ENDHANDLER
  PASS(raised, "an attribute query that cannot be made is refused");

  [root closeSubqueries];
  raised = NO;
  NS_DURING
    {
      [root appendSubqueryWithCompoundOperator: GMDAndCompoundOperator];
    }
  NS_HANDLER
    {
      raised = [[localException name] isEqual: NSInternalInconsistencyException];
    }
  NS_ENDHANDLER
  PASS(raised && [[root subqueries] count] == 3, "a closed query takes no more");

  [arp release];
  return 0;
}
